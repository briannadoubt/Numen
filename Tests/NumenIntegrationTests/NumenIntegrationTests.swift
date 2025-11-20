import Testing
@testable import Numen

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

private final class SendableCounter: @unchecked Sendable {
    private(set) var value: Int = 0

    func increment() {
        value += 1
    }
}
