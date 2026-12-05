import Foundation
import Testing
@testable import Numen

@Test func engineAcceptsFluentConfiguration() async throws {
    let configuration = NumenEngine.Configuration.client
        .transport(.commands, endpoint: NetworkEndpoint(host: "127.0.0.1", port: 9_100, transport: .udp))

    let engine = NumenEngine(configuration: configuration)
    let descriptor = await engine.descriptor()

    #expect(descriptor.authorityMode == .hostAuthority)
    #expect(descriptor.rendererEnabled)
    #expect(descriptor.networkEndpoints.contains { $0.contains("commands") && $0.contains("127.0.0.1:9100") })
}

@Test func facadeExportsSnapshotDeltaGenerator() async throws {
    var world = WorldState()
    world.upsert(entity: integrationEntity(id: 1, position: 0))
    world.upsert(entity: integrationEntity(id: 2, position: 2))

    let snapshotCounter = SendableCounter()
    let deltaCounter = SendableCounter()
    var generator = SnapshotDeltaGenerator(
        configuration: .init(interval: .everyTicks(1)),
        hooks: .init(
            onSnapshot: { _ in snapshotCounter.increment() },
            onDelta: { _ in deltaCounter.increment() }
        )
    )

    guard let baseline = generator.update(world: world) else {
        Issue.record("Expected initial snapshot emission")
        return
    }
    #expect(snapshotCounter.value == 1)
    #expect(deltaCounter.value == 0)

    world.advanceTick()
    world.removeEntity(withID: 2)
    world.modifyEntity(withID: 1) { entity in
        var state = entity.entityState
        state.transform.position = SimVec3(x: 4, y: 0, z: -1)
        entity.entityState = state
    }

    guard let forced = generator.update(world: world, forceFullSnapshot: true) else {
        Issue.record("Expected forced snapshot emission")
        return
    }
    #expect(snapshotCounter.value == 2)
    #expect(deltaCounter.value == 1)

    var replay = baseline.snapshot
    if let delta = forced.delta {
        replay.apply(delta)
    }
    #expect(replay == forced.snapshot)
}

@Test func customComponentsRoundTripThroughSnapshots() async throws {
    struct BonusComponent: SimulationComponent {
        static let identifier = ComponentIdentifier(rawValue: "integration.bonus")
        var value: Int
    }

    let entityID = EntityID(rawValue: 77)
    var world = WorldState()
    world.upsert(entity: integrationEntity(id: entityID.rawValue, position: 0))
    world.upsertComponent(BonusComponent(value: 5), for: entityID)

    let snapshot = world.makeSnapshot()
    let hydrated = WorldState.hydrate(from: snapshot)

    let decoded: BonusComponent? = hydrated.component(of: BonusComponent.self, for: entityID)
    #expect(decoded?.value == 5)
    #expect(hydrated.makeSnapshot() == snapshot)
}

@Test func networkingCodecRoundTripsViaFacade() throws {
    let tick = Tick(rawValue: 1_024)
    let packet = SnapshotPacket(
        snapshot: integrationSnapshot(tick: tick),
        sequenceNumber: 99,
        authoritativePeer: PlayerID(rawValue: 5),
        acknowledgedCommandTick: Tick(rawValue: tick.rawValue - 1)
    )

    let encoded = try PacketBinaryCodec.encode(packet)
    let payload = try PacketBinaryCodec.decode(encoded)
    guard case let .snapshots(decoded) = payload else {
        Issue.record("Expected snapshot payload from codec")
        return
    }

    #expect(decoded.snapshot == packet.snapshot)
    #expect(decoded.header == packet.header)
    #expect(decoded.authoritativePeer == packet.authoritativePeer)
}

@Test func mockTransportRoundTripsPacketsInFacade() async throws {
    let behavior = InProcessNetworkTransport.Behavior(
        baseLatency: .milliseconds(5),
        jitter: .milliseconds(2),
        dropRate: 0,
        ordering: .allowReordering,
        randomSeed: 123
    )

    let (host, client) = await InProcessNetworkTransport.makePair(
        hostConfiguration: .init(role: .host, localPeer: NetworkPeer(label: "integration-host")),
        clientConfiguration: .init(role: .client, localPeer: NetworkPeer(label: "integration-client")),
        hostBehavior: behavior,
        clientBehavior: behavior
    )

    let hostRecorder = TransportEventRecorder()
    let clientRecorder = TransportEventRecorder()

    await host.setEventHandler { event in await hostRecorder.append(event) }
    await client.setEventHandler { event in await clientRecorder.append(event) }

    await host.connect()
    await client.connect()

    let commandPacket = integrationCommandPacket(tick: Tick(rawValue: 90))
    let snapshotPacket = SnapshotPacket(
        snapshot: integrationSnapshot(tick: Tick(rawValue: 180)),
        sequenceNumber: 44,
        authoritativePeer: PlayerID(rawValue: 8),
        acknowledgedCommandTick: Tick(rawValue: 179)
    )

    try await host.send(NetworkPacket(.commands(commandPacket)))
    try await client.send(NetworkPacket(.snapshots(snapshotPacket)))

    guard let receivedCommand = await clientRecorder.waitForPacket(channel: .commands, timeout: .seconds(1)) else {
        Issue.record("Expected client to receive command packet")
        return
    }

    guard let receivedSnapshot = await hostRecorder.waitForPacket(channel: .snapshots, timeout: .seconds(1)) else {
        Issue.record("Expected host to receive snapshot packet")
        return
    }

    let commandPayload = try receivedCommand.packet.decode()
    guard case let .commands(decodedCommand) = commandPayload else {
        Issue.record("Decoded payload should be a command packet")
        return
    }
    #expect(decodedCommand.commands == commandPacket.commands)

    let snapshotPayload = try receivedSnapshot.packet.decode()
    guard case let .snapshots(decodedSnapshot) = snapshotPayload else {
        Issue.record("Decoded payload should be a snapshot packet")
        return
    }
    #expect(decodedSnapshot.snapshot == snapshotPacket.snapshot)
}

@Test func hostAndClientRuntimesStayInSync() async throws {
    var hostConfig = NumenEngine.Config.defaultDesktop
    hostConfig.networking.autoConnect = false
    hostConfig.renderer.isRendererEnabled = false

    var clientConfig = hostConfig
    clientConfig.renderer.isRendererEnabled = false

    let hostEngine = NumenEngine(config: hostConfig)
    let clientEngine = NumenEngine(config: clientConfig)

    let (hostCommands, clientCommands) = await InProcessNetworkTransport.makePair(
        hostConfiguration: .init(role: .host, localPeer: NetworkPeer(label: "integration-host-commands")),
        clientConfiguration: .init(role: .client, localPeer: NetworkPeer(label: "integration-client-commands"))
    )

    let (hostSnapshots, clientSnapshots) = await InProcessNetworkTransport.makePair(
        hostConfiguration: .init(role: .host, localPeer: NetworkPeer(label: "integration-host-snapshots")),
        clientConfiguration: .init(role: .client, localPeer: NetworkPeer(label: "integration-client-snapshots"))
    )

    await hostEngine.attachTransport(hostCommands, role: .commands, connectIfNeeded: true)
    await clientEngine.attachTransport(clientCommands, role: .commands, connectIfNeeded: true)
    await hostEngine.attachTransport(hostSnapshots, role: .snapshots, connectIfNeeded: true)
    await clientEngine.attachTransport(clientSnapshots, role: .snapshots, connectIfNeeded: true)

    await hostCommands.connect()
    await clientCommands.connect()
    await hostSnapshots.connect()
    await clientSnapshots.connect()

    let playerID = UUID(uuidString: "00000000-0000-0000-0000-0000000000AA")!
    await clientEngine.enqueueInputs([
        .button(playerID: playerID, key: .w, pressed: true),
        .button(playerID: playerID, key: .space, pressed: true)
    ])

    for _ in 0..<4 {
        _ = await hostEngine.runTestFrames(1)
        try await Task.sleep(for: .milliseconds(5))
        _ = await clientEngine.runTestFrames(1)
        try await Task.sleep(for: .milliseconds(5))
    }

    let hostStatus = await hostEngine.subsystemStatus()
    let clientStatus = await clientEngine.subsystemStatus()

    #expect(clientStatus.networking.connections.contains(where: { $0.state.isConnected }))
    #expect(hostStatus.simulation.currentTick == clientStatus.simulation.currentTick)
    #expect(hostStatus.simulation.currentTick.rawValue > 0)
}

@Test func singlePlayerModeEmitsSnapshotsWithoutNetworking() async throws {
    let rendererRecorder = RendererFrameRecorder()
    let hooks = NumenEngine.Hooks(
        renderer: .init(onFrame: { frame in Task { await rendererRecorder.append(frame) } })
    )

    let engine = NumenEngine(config: .singlePlayer, hooks: hooks)
    let playerID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!

    await engine.enqueueInputs([
        .button(playerID: playerID, key: .w, pressed: true),
        .button(playerID: playerID, key: .space, pressed: true)
    ])

    let samples = await engine.runTestFrames(4)
    let status = await engine.subsystemStatus()

    #expect(status.networking.authorityMode == .singlePlayer)
    #expect(status.networking.autoConnect == false)
    #expect(status.networking.endpoints.allSatisfy { $0.endpoint == nil })
    #expect(samples.count == 4)
    #expect(samples.allSatisfy { $0.processedTicks == 1 })

    await engine.requestRendererSnapshot(label: "single-player-manual")
    _ = await engine.runTestFrames(1) // flush manual snapshot through renderer path
    let latestStatus = await engine.subsystemStatus()

    let snapshotTicks = await rendererRecorder.waitForSnapshotTicks(minimum: 1, timeout: .milliseconds(2500))
    let maxTick = snapshotTicks.max() ?? 0
    #expect(!snapshotTicks.isEmpty)
    // In single-player we only emit renderer snapshots on demand; ensure progress occurred and never exceeds current tick.
    #expect(maxTick <= latestStatus.simulation.currentTick.rawValue)
}

@Test func debugDashboardTracksRuntimeProgress() async throws {
    let recorder = DebugDashboardRecorder(isEnabled: true)
    let hooks = await recorder.mergedHooks()

    let engine = NumenEngine(config: .singlePlayer, hooks: hooks)
    _ = await engine.runTestFrames(3)

    await engine.requestRendererSnapshot(label: "dashboard")
    _ = await engine.runTestFrames(1)

    // Snapshots and timeline entries arrive via separate detached callbacks; wait for both.
    let state = await recorder.waitForState { !$0.snapshots.isEmpty && !$0.timeline.isEmpty }

    guard let state else {
        Issue.record("Dashboard never received snapshot")
        return
    }

    #expect(state.snapshots.last?.tick.rawValue ?? 0 > 0)
    #expect(state.timeline.isEmpty == false)
}

private func integrationEntity(id: EntityID.RawValue, position: Float) -> WorldState.Entity {
    var state = EntityState(id: EntityID(rawValue: id))
    state.transform.position = SimVec3(x: position, y: 0, z: 0)
    state.flags = [.isDynamic, .isVisible]
    return WorldState.Entity(state: state)
}

private func integrationSnapshot(tick: Tick) -> WorldSnapshot {
    let entity = WorldSnapshot.EntityState(
        entity: EntityID(rawValue: 42),
        components: [
            WorldSnapshot.ComponentState(
                identifier: ComponentIdentifier(rawValue: "transform"),
                payload: .init(bytes: [1, 2, 3])
            ),
            WorldSnapshot.ComponentState(
                identifier: ComponentIdentifier(rawValue: "physics"),
                payload: .init(bytes: [4, 5])
            )
        ]
    )

    return WorldSnapshot(
        tick: tick,
        timestamp: SimTime.seconds(1.25),
        version: WorldSnapshot.initialVersion,
        entities: [entity]
    )
}

private func integrationCommandPacket(tick: Tick) -> CommandPacket {
    let playerID = PlayerID(rawValue: 3)
    let command = PlayerCommand(
        playerID: playerID,
        tick: tick,
        issuedAt: SimTime.seconds(0.1),
        movement: .init(x: 0.5, y: 0.25),
        look: .init(x: 0.1, y: 0.2),
        actions: [.primaryFire, .jump]
    )

    return CommandPacket(
        tick: tick,
        sequenceNumber: 12,
        sender: playerID,
        commands: [command],
        predictionWindow: PredictionWindow(
            lastAuthoritativeTick: tick,
            predictedTick: tick,
            predictionHorizon: 2,
            rollbackAllowance: 1
        )
    )
}

actor RendererFrameRecorder {
    private var frames: [RendererFrame] = []

    func append(_ frame: RendererFrame) {
        frames.append(frame)
    }

    func snapshotTicks() -> [Tick.RawValue] {
        frames.map { $0.tick.rawValue }
    }

    func waitForSnapshotTicks(minimum: Int, timeout: Duration = .milliseconds(2500)) async -> [Tick.RawValue] {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        while clock.now < deadline {
            let ticks = snapshotTicks()
            if ticks.count >= minimum {
                return ticks
            }
            try? await Task.sleep(nanoseconds: 1_000_000)
        }
        return snapshotTicks()
    }
}

private final class SendableCounter: @unchecked Sendable {
    private(set) var value: Int = 0

    func increment() {
        value += 1
    }
}

actor TransportEventRecorder {
    private var events: [NetworkTransportEvent] = []

    func append(_ event: NetworkTransportEvent) {
        events.append(event)
    }

    func waitForPacket(channel: PacketHeader.Channel, timeout: Duration) async -> NetworkPacketContext? {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        while clock.now < deadline {
            if let context = packet(for: channel) {
                return context
            }
            try? await Task.sleep(nanoseconds: 1_000_000)
        }
        return packet(for: channel)
    }

    private func packet(for channel: PacketHeader.Channel) -> NetworkPacketContext? {
        for event in events {
            if case let .packetReceived(context) = event, context.packet.channel == channel {
                return context
            }
        }
        return nil
    }
}
