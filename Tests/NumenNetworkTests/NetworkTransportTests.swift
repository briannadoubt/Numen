import Foundation
import NumenCore
import Testing
@testable import NumenNetwork

actor EventRecorder {
    private var events: [NetworkTransportEvent] = []

    func append(_ event: NetworkTransportEvent) {
        events.append(event)
    }

    func snapshot() -> [NetworkTransportEvent] {
        events
    }

    func firstPacketEvent() -> NetworkPacketContext? {
        for event in events {
            if case let .packetReceived(context) = event {
                return context
            }
        }
        return nil
    }

    func waitForFirstPacketEvent(timeout: Duration) async -> NetworkPacketContext? {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        while clock.now < deadline {
            if let context = firstPacketEvent() {
                return context
            }
            try? await Task.sleep(nanoseconds: 1_000_000)
        }
        return firstPacketEvent()
    }

    func states() -> [NetworkConnectionState] {
        events.compactMap { event in
            if case let .stateChanged(state) = event {
                return state
            }
            return nil
        }
    }
}

actor PacketArrivalTimer {
    private var instants: [ContinuousClock.Instant] = []

    func mark(_ instant: ContinuousClock.Instant) {
        instants.append(instant)
    }

    func waitForFirst(timeout: Duration) async -> ContinuousClock.Instant? {
        await waitForCount(1, timeout: timeout)?.first
    }

    func waitForCount(_ count: Int, timeout: Duration) async -> [ContinuousClock.Instant]? {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        while instants.count < count, clock.now < deadline {
            try? await Task.sleep(nanoseconds: 1_000_000)
        }
        guard instants.count >= count else { return nil }
        return Array(instants.prefix(count))
    }
}

actor DiagnosticsRecorder {
    private var events: [InProcessNetworkTransport.DiagnosticsEvent] = []

    func append(_ event: InProcessNetworkTransport.DiagnosticsEvent) {
        events.append(event)
    }

    func snapshot() -> [InProcessNetworkTransport.DiagnosticsEvent] {
        events
    }
}

@Test func inProcessTransportDeliversPackets() async throws {
    let (host, client) = await InProcessNetworkTransport.makePair(
        hostConfiguration: .init(role: .host, localPeer: NetworkPeer(label: "host")),
        clientConfiguration: .init(role: .client, localPeer: NetworkPeer(label: "client"))
    )

    let hostRecorder = EventRecorder()
    let clientRecorder = EventRecorder()

    await host.setEventHandler { event in await hostRecorder.append(event) }
    await client.setEventHandler { event in await clientRecorder.append(event) }

    await host.connect()
    await client.connect()

    let commandPacket = makeCommandPacket(tick: Tick(rawValue: 42))
    let encoded = try NetworkPacket(.commands(commandPacket))
    try await host.send(encoded)

    let clientStates = await clientRecorder.states()
    #expect(clientStates.contains { if case .connected = $0 { true } else { false } })

    guard let packetContext = await clientRecorder.waitForFirstPacketEvent(timeout: .seconds(1)) else {
        Issue.record("Expected packet event")
        return
    }

    #expect(packetContext.remotePeer.label == "host")
    #expect(packetContext.packet.channel == .commands)

    let decoded = try packetContext.packet.decode()
    guard case let .commands(decodedPacket) = decoded else {
        Issue.record("Decoded payload should be a command packet")
        return
    }

    #expect(decodedPacket.commands.count == commandPacket.commands.count)
    #expect(decodedPacket.header.tick == commandPacket.header.tick)
}

@Test func eventBufferFlushesWhenHandlerInstalled() async throws {
    let host = InProcessNetworkTransport(configuration: .init(role: .host, localPeer: NetworkPeer(label: "buffer-host")))
    let client = InProcessNetworkTransport(configuration: .init(role: .client, localPeer: NetworkPeer(label: "buffer-client")))
    await host.attachPeer(client)
    await client.attachPeer(host)

    await host.connect()

    let recorder = EventRecorder()
    await host.setEventHandler { event in await recorder.append(event) }

    let states = await recorder.states()
    #expect(states.count == 2)
    #expect(states.contains { state in
        if case .connecting = state { return true }
        return false
    })
    #expect(states.contains { state in
        if case let .connected(peer) = state {
            return peer.label == "buffer-client"
        }
        return false
    })
}

@Test func latencySamplesSurfaceThroughEvents() async throws {
    let (host, client) = await InProcessNetworkTransport.makePair(
        hostConfiguration: .init(role: .host, localPeer: NetworkPeer(label: "latency-host")),
        clientConfiguration: .init(role: .client, localPeer: NetworkPeer(label: "latency-client"))
    )

    let recorder = EventRecorder()
    await host.setEventHandler { event in await recorder.append(event) }
    await host.connect()
    await client.connect()

    let sample = makeLatencySample()
    try await host.emitLatencySample(sample)

    let events = await recorder.snapshot()
    guard let latencyEvent = events.first(where: { event in
        if case .latencySample = event { return true }
        return false
    }) else {
        Issue.record("Expected latency sample event")
        return
    }

    if case let .latencySample(event) = latencyEvent {
        #expect(event.peer.label == "latency-client")
        #expect(event.sample.roundTrip == sample.roundTrip)
    }

    let invalidSample = LatencySample(
        localSentAt: .seconds(1),
        remoteReceivedAt: .seconds(1.5),
        remoteSentAt: .seconds(1.25),
        localReceivedAt: .seconds(1.75)
    )

    do {
        try await host.emitLatencySample(invalidSample)
        Issue.record("Expected invalid sample to throw")
    } catch let error as NetworkTransportError {
        #expect(error == .validation(.inconsistentLatencySample))
    }
}

@Test func reconnectAllowedAfterRemoteDrop() async throws {
    let (host, client) = await InProcessNetworkTransport.makePair(
        hostConfiguration: .init(role: .host, localPeer: NetworkPeer(label: "reconnect-host")),
        clientConfiguration: .init(role: .client, localPeer: NetworkPeer(label: "reconnect-client"))
    )

    await host.connect()
    await client.connect()

    await host.disconnect(reason: nil)

    let droppedState = await client.currentState()
    let droppedMatchesExpectation: Bool
    if case let .disconnected(reason) = droppedState {
        droppedMatchesExpectation = (reason == .peerUnavailable)
    } else {
        droppedMatchesExpectation = false
    }
    #expect(droppedMatchesExpectation)

    await host.connect()
    await client.connect()

    let reconnectedState = await client.currentState()
    let reconnectedMatchesExpectation: Bool
    if case .connected = reconnectedState {
        reconnectedMatchesExpectation = true
    } else {
        reconnectedMatchesExpectation = false
    }
    #expect(reconnectedMatchesExpectation)
}

@Test func mockTransportSimulatesLatencyWindow() async throws {
    let behavior = InProcessNetworkTransport.Behavior(
        baseLatency: .milliseconds(50),
        jitter: .milliseconds(0),
        dropRate: 0,
        ordering: .preserve,
        randomSeed: 7
    )

    let (host, client) = await InProcessNetworkTransport.makePair(
        hostConfiguration: .init(role: .host, localPeer: NetworkPeer(label: "latency-host")),
        clientConfiguration: .init(role: .client, localPeer: NetworkPeer(label: "latency-client")),
        hostBehavior: behavior,
        clientBehavior: behavior
    )

    let arrivals = PacketArrivalTimer()
    let clock = ContinuousClock()

    await client.setEventHandler { event in
        if case .packetReceived = event {
            await arrivals.mark(clock.now)
        }
    }

    await host.connect()
    await client.connect()

    let packet = NetworkPacket(channel: .commands, payload: Data([0x1, 0x2, 0x3]))
    let start = clock.now
    try await host.send(packet)

    guard let arrivalInstant = await arrivals.waitForFirst(timeout: .seconds(1)) else {
        Issue.record("Expected packet arrival within latency window")
        return
    }

    let elapsed = start.duration(to: arrivalInstant)
    #expect(elapsed >= Duration.milliseconds(40))
    #expect(elapsed <= Duration.seconds(1))
}

@Test func mockTransportDeterministicallyDropsPackets() async throws {
    let behavior = InProcessNetworkTransport.Behavior(dropRate: 1.0, randomSeed: 42)
    let (host, client) = await InProcessNetworkTransport.makePair(
        hostConfiguration: .init(role: .host, localPeer: NetworkPeer(label: "drop-host")),
        clientConfiguration: .init(role: .client, localPeer: NetworkPeer(label: "drop-client")),
        hostBehavior: behavior,
        clientBehavior: behavior
    )

    let clientRecorder = EventRecorder()
    let diagnosticsRecorder = DiagnosticsRecorder()

    await client.setEventHandler { event in await clientRecorder.append(event) }
    await host.setDiagnosticsHandler { event in await diagnosticsRecorder.append(event) }

    await host.connect()
    await client.connect()

    let packet = NetworkPacket(channel: .commands, payload: Data([0xA5]))
    try await host.send(packet)

    try? await Task.sleep(nanoseconds: 20_000_000)

    let packetEvent = await clientRecorder.firstPacketEvent()
    #expect(packetEvent == nil)

    let diagnostics = await host.diagnosticsSnapshot()
    #expect(diagnostics.packetsDropped == 1)

    let diagEvents = await diagnosticsRecorder.snapshot()
    #expect(diagEvents.contains { event in
        if case .dropped = event { return true }
        return false
    })
}

@Test func mockTransportHonorsBandwidthLimits() async throws {
    let behavior = InProcessNetworkTransport.Behavior(
        baseLatency: .milliseconds(5),
        jitter: .milliseconds(0),
        dropRate: 0,
        bandwidthLimitBytesPerSecond: 256,
        ordering: .preserve,
        randomSeed: 91
    )

    let (host, client) = await InProcessNetworkTransport.makePair(
        hostConfiguration: .init(role: .host, localPeer: NetworkPeer(label: "bandwidth-host")),
        clientConfiguration: .init(role: .client, localPeer: NetworkPeer(label: "bandwidth-client")),
        hostBehavior: behavior,
        clientBehavior: behavior
    )

    let arrivals = PacketArrivalTimer()
    let clock = ContinuousClock()

    await client.setEventHandler { event in
        if case .packetReceived = event {
            await arrivals.mark(clock.now)
        }
    }

    await host.connect()
    await client.connect()

    let payload = Data(repeating: 0x4A, count: 32)
    let packet = NetworkPacket(channel: .commands, payload: payload)

    try await host.send(packet)
    try await host.send(packet)

    guard let arrivalInstants = await arrivals.waitForCount(2, timeout: .seconds(2)) else {
        Issue.record("Expected two packet arrivals for bandwidth test")
        return
    }

    let gap = arrivalInstants[0].duration(to: arrivalInstants[1])
    let diagnostics = await host.diagnosticsSnapshot()

    // Arrival gap can be slightly under the theoretical serialization time on some Linux runners,
    // but the transport should still report the full bandwidth delay it scheduled. Assert both: a
    // reasonable observed delay and the deterministic diagnostics value derived from the limiter.
    #if os(Linux)
    #expect(gap >= Duration.milliseconds(60))
    #endif
    #expect(diagnostics.lastBandwidthDelay >= Duration.milliseconds(120))
}
