import NumenCore
import Testing
@testable import NumenSimulation

@Test func worldStateMaintainsDeterministicEntityOrdering() async throws {
    var state = WorldState()
    state.upsert(entity: WorldState.Entity(id: EntityID(rawValue: 5)))
    state.upsert(entity: WorldState.Entity(id: EntityID(rawValue: 1)))
    state.upsert(entity: WorldState.Entity(id: EntityID(rawValue: 3)))

    let identifiers = state.orderedEntities.map(\.id.rawValue)
    #expect(identifiers == [1, 3, 5])
}

@Test func snapshotAndDeltaRoundTripKeepsEntitiesInSync() async throws {
    var baseline = WorldState()
    baseline.upsert(entity: makeEntity(1, components: [makeComponent("transform", bytes: [1, 2, 3])]))

    var next = baseline
    next.advanceTick()
    next.modifyEntity(withID: EntityID(rawValue: 1)) { entity in
        entity.upsertComponent(makeComponent("transform", bytes: [4, 5, 6]))
    }
    next.upsert(entity: makeEntity(9, components: [makeComponent("health", bytes: [42])]))

    let delta = next.delta(since: baseline)
    var snapshot = baseline.makeSnapshot()
    snapshot.apply(delta)

    #expect(snapshot == next.makeSnapshot())
}

@Test func deltaOnlyIncludesChangedComponents() async throws {
    var baseline = WorldState()
    baseline.upsert(entity: makeEntity(1, components: [
        makeComponent("transform", bytes: [1, 2, 3]),
        makeComponent("health", bytes: [100])
    ]))

    var next = baseline
    next.advanceTick()
    next.modifyEntity(withID: EntityID(rawValue: 1)) { entity in
        entity.upsertComponent(makeComponent("health", bytes: [75]))
    }

    let delta = next.delta(since: baseline)
    #expect(delta.entityChanges.count == 1)
    guard let change = delta.entityChanges.first else {
        Issue.record("Expected change for modified entity")
        return
    }
    #expect(change.components.count == 1)
    #expect(change.components.first?.identifier.rawValue == "health")
    #expect(change.removedComponentMask.isEmpty)
}

@Test func deltaCarriesComponentRemovalMask() async throws {
    var baseline = WorldState()
    baseline.upsert(entity: makeEntity(3, components: [
        makeComponent("transform", bytes: [0, 0, 0]),
        makeComponent("inventory", bytes: [9, 9])
    ]))

    var next = baseline
    next.advanceTick()
    next.modifyEntity(withID: EntityID(rawValue: 3)) { entity in
        _ = entity.removeComponent(with: ComponentIdentifier(rawValue: "inventory"))
    }

    let delta = next.delta(since: baseline)
    guard let change = delta.entityChanges.first else {
        Issue.record("Expected delta for entity removal")
        return
    }
    #expect(change.components.isEmpty)
    #expect(!change.removedComponentMask.isEmpty)
    #expect(change.removedComponentMask.setBitCount == 1)
}

@Test func advancingTickUsesConfiguredFixedTimeStep() async throws {
    var state = WorldState(parameters: .init(fixedTimeStep: SimTime.seconds(0.5)))
    state.advanceTick()

    #expect(state.tick == Tick(rawValue: 1))
    #expect(state.timestamp == SimTime.seconds(0.5))

    state.advanceTick(by: 3)
    #expect(state.tick == Tick(rawValue: 4))
    #expect(state.timestamp == SimTime.seconds(2))
}

@Test func pendingEventsRespectScheduledOrdering() async throws {
    var state = WorldState()
    let commandA = PlayerCommand(playerID: 1, tick: 0, issuedAt: .zero)
    let commandB = PlayerCommand(playerID: 2, tick: 0, issuedAt: .zero, movement: .init(x: 1, y: 0))

    state.enqueueEvent(.playerCommand(commandA), scheduledTick: Tick(rawValue: 5))
    state.enqueueEvent(.marker("spawn", WorldSnapshot.ComponentPayload(bytes: [1, 1, 1])), scheduledTick: Tick(rawValue: 3))
    state.enqueueEvent(.playerCommand(commandB), scheduledTick: Tick(rawValue: 5))

    let drained = state.drainPendingEvents()
    #expect(drained.map(\.scheduledTick.rawValue) == [3, 5, 5])
    #expect(state.pendingEventCount == 0)
}

@Test func valueSemanticsPreventSharedMutation() async throws {
    var original = WorldState()
    original.upsert(entity: makeEntity(1))

    var copy = original
    copy.upsert(entity: makeEntity(2))

    #expect(original.entityCount == 1)
    #expect(copy.entityCount == 2)
}

private func makeEntity(_ rawID: EntityID.RawValue, components: [WorldSnapshot.ComponentState] = []) -> WorldState.Entity {
    WorldState.Entity(id: EntityID(rawValue: rawID), components: components)
}

private func makeComponent(_ name: String, bytes: [UInt8]) -> WorldSnapshot.ComponentState {
    WorldSnapshot.ComponentState(identifier: ComponentIdentifier(rawValue: name), payload: .init(bytes: bytes))
}
