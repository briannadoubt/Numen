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

    func states() -> [NetworkConnectionState] {
        events.compactMap { event in
            if case let .stateChanged(state) = event {
                return state
            }
            return nil
        }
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

    guard let packetContext = await clientRecorder.firstPacketEvent() else {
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
