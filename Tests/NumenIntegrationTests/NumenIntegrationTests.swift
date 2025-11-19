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

private func integrationEntity(id: EntityID.RawValue, position: Float) -> WorldState.Entity {
    var state = EntityState(id: EntityID(rawValue: id))
    state.transform.position = SimVec3(x: position, y: 0, z: 0)
    state.flags = [.isDynamic, .isVisible]
    return WorldState.Entity(state: state)
}

private final class SendableCounter: @unchecked Sendable {
    private(set) var value: Int = 0

    func increment() {
        value += 1
    }
}
