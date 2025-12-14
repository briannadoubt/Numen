import NumenCore
import Testing
@testable import NumenSimulation

private struct HealthComponent: SimulationComponent {
    static let identifier = ComponentIdentifier(rawValue: "test.health")

    var current: Int
    var max: Int

    mutating func willInsert(into entity: EntityID, world: inout WorldState) {
        current = min(current, max)
    }
}

private struct MarkerComponent: SimulationComponent {
    static let identifier = ComponentIdentifier(rawValue: "test.marker")

    var value: Int

    func didRemove(from entity: EntityID, world: inout WorldState) {
        world.enqueueEvent(.marker(Self.identifier, WorldSnapshot.ComponentPayload(bytes: [UInt8(value)])))
    }
}

@Test func upsertingComponentSerializesIntoSnapshot() async throws {
    var world = WorldState()
    world.upsert(entity: WorldState.Entity(id: EntityID(rawValue: 1)))

    world.upsertComponent(HealthComponent(current: 75, max: 100), for: EntityID(rawValue: 1))

    let snapshot = world.makeSnapshot()
    #expect(snapshot.entities.count == 1)
    let components = snapshot.entities[0].components
    #expect(components.contains { $0.identifier == HealthComponent.identifier })

    let hydrated = world.component(of: HealthComponent.self, for: EntityID(rawValue: 1))
    #expect(hydrated?.current == 75)
}

@Test func deltaIncludesCustomComponentChanges() async throws {
    var baseline = WorldState()
    let entityID = EntityID(rawValue: 2)
    baseline.upsert(entity: WorldState.Entity(id: entityID))
    baseline.upsertComponent(HealthComponent(current: 20, max: 40), for: entityID)

    var next = baseline
    next.advanceTick()
    next.upsertComponent(HealthComponent(current: 30, max: 40), for: entityID)

    let delta = next.delta(since: baseline)
    #expect(delta.entityChanges.count == 1)
    guard let change = delta.entityChanges.first else {
        Issue.record("Expected a delta entry for modified health")
        return
    }

    #expect(change.components.contains { $0.identifier == HealthComponent.identifier })
    #expect(change.removedComponentMask.isEmpty)
}

@Test func removingEntityInvokesCleanupHook() async throws {
    var world = WorldState()
    let entityID = EntityID(rawValue: 9)
    world.upsert(entity: WorldState.Entity(id: entityID))
    world.upsertComponent(MarkerComponent(value: 1), for: entityID)

    _ = world.removeEntity(withID: entityID)

    let drained = world.drainPendingEvents()
    #expect(drained.count == 1)
    guard case let .marker(identifier, payload) = drained.first?.kind else {
        Issue.record("Expected marker cleanup event")
        return
    }
    #expect(identifier == MarkerComponent.identifier)
    #expect(payload.bytes == [1])
    #expect(world.entityCount == 0)
}

@Test func removingAllEntitiesInvokesCleanupHooks() async throws {
    var world = WorldState()
    let first = EntityID(rawValue: 1)
    let second = EntityID(rawValue: 2)
    world.upsert(entity: WorldState.Entity(id: first))
    world.upsert(entity: WorldState.Entity(id: second))
    world.upsertComponent(MarkerComponent(value: 7), for: first)
    world.upsertComponent(MarkerComponent(value: 9), for: second)

    world.removeAllEntities()

    let drained = world.drainPendingEvents()
    #expect(drained.count == 2)
    let payloads = drained.compactMap { event -> UInt8? in
        guard case let .marker(_, payload) = event.kind else { return nil }
        return payload.bytes.first
    }
    #expect(payloads.sorted() == [7, 9])
    #expect(world.entityCount == 0)
}

// MARK: - Stability regression tests

@Test func componentRegistryHandlesCorruptedPayloadGracefully() async throws {
    var world = WorldState()
    let entityID = EntityID(rawValue: 42)
    world.upsert(entity: WorldState.Entity(id: entityID))

    // First register a valid component so it's in the registry
    world.upsertComponent(HealthComponent(current: 50, max: 100), for: entityID)

    // Create corrupted component state that will fail decoding
    let corruptedPayload = WorldSnapshot.ComponentPayload(bytes: [0xFF, 0x00, 0xAB])
    let corruptedComponent = WorldSnapshot.ComponentState(
        identifier: HealthComponent.identifier,
        payload: corruptedPayload
    )

    // This should NOT crash - registry should handle decode failure gracefully
    world.componentRegistry.notifyRemoval(
        of: [corruptedComponent],
        entity: entityID,
        world: &world
    )

    // World should remain stable after handling corrupted component removal
    #expect(world.entityCount == 1)
}

@Test func componentDecodingReturnsNilForInvalidData() async throws {
    var world = WorldState()
    let entityID = EntityID(rawValue: 1)
    world.upsert(entity: WorldState.Entity(id: entityID))
    world.upsertComponent(HealthComponent(current: 75, max: 100), for: entityID)

    // Create a corrupted component state with invalid JSON
    let corruptedState = WorldSnapshot.ComponentState(
        identifier: HealthComponent.identifier,
        payload: WorldSnapshot.ComponentPayload(bytes: [0x00, 0x01, 0x02])
    )

    // Decode should return nil instead of crashing
    let decoded: HealthComponent? = world.componentRegistry.decode(corruptedState)
    #expect(decoded == nil)
}
