import Foundation
import Testing
@testable import NumenSimulation
import NumenCore

@Suite("LagCompensatedQuery")
struct LagCompensatedQueryTests {

    // MARK: - Raycast Tests

    @Test("Raycast hits entity at historical position")
    func raycastHitsEntityAtHistoricalPosition() {
        var history = WorldStateHistory(maxTicks: 10)

        let targetID = EntityID(rawValue: 42)

        // Entity is at position (10, 0, 0)
        var state = makeWorldState(tick: 5)
        var entity = EntityState(id: targetID)
        entity.transform.position = SimVec3(x: 10, y: 0, z: 0)
        state.upsert(entity: WorldState.Entity(state: entity))
        history.record(state)

        let query = LagCompensatedQuery(history: history)

        // Ray from origin toward entity
        let hit = query.raycast(
            from: SimVec3.zero,
            direction: SimVec3(x: 1, y: 0, z: 0),
            maxDistance: 100,
            at: Tick(rawValue: 5)
        )

        #expect(hit != nil)
        #expect(hit?.entityID == targetID)
        #expect(hit?.historicalTick == Tick(rawValue: 5))
        #expect(hit?.distance ?? 0 > 9)  // Should be close to 10
        #expect(hit?.distance ?? 100 < 11)
    }

    @Test("Raycast misses entity that moved")
    func raycastMissesEntityThatMoved() {
        var history = WorldStateHistory(maxTicks: 10)

        let targetID = EntityID(rawValue: 42)

        // At tick 5, entity is at (10, 0, 0)
        var state5 = makeWorldState(tick: 5)
        var entity5 = EntityState(id: targetID)
        entity5.transform.position = SimVec3(x: 10, y: 0, z: 0)
        state5.upsert(entity: WorldState.Entity(state: entity5))
        history.record(state5)

        // At tick 6, entity moved to (10, 10, 0)
        var state6 = makeWorldState(tick: 6)
        var entity6 = EntityState(id: targetID)
        entity6.transform.position = SimVec3(x: 10, y: 10, z: 0)
        state6.upsert(entity: WorldState.Entity(state: entity6))
        history.record(state6)

        let query = LagCompensatedQuery(history: history)

        // Query against tick 5 - entity was at y=0
        let hit5 = query.raycast(
            from: SimVec3.zero,
            direction: SimVec3(x: 1, y: 0, z: 0),
            maxDistance: 100,
            at: Tick(rawValue: 5)
        )
        #expect(hit5 != nil)

        // Query against tick 6 - entity moved to y=10, ray misses
        let hit6 = query.raycast(
            from: SimVec3.zero,
            direction: SimVec3(x: 1, y: 0, z: 0),
            maxDistance: 100,
            at: Tick(rawValue: 6)
        )
        #expect(hit6 == nil)
    }

    @Test("Raycast returns closest hit")
    func raycastReturnsClosestHit() {
        var history = WorldStateHistory(maxTicks: 10)

        let id1 = EntityID(rawValue: 1)
        let id2 = EntityID(rawValue: 2)

        var state = makeWorldState(tick: 5)

        // Entity 1 at distance 5
        var entity1 = EntityState(id: id1)
        entity1.transform.position = SimVec3(x: 5, y: 0, z: 0)
        state.upsert(entity: WorldState.Entity(state: entity1))

        // Entity 2 at distance 10
        var entity2 = EntityState(id: id2)
        entity2.transform.position = SimVec3(x: 10, y: 0, z: 0)
        state.upsert(entity: WorldState.Entity(state: entity2))

        history.record(state)

        let query = LagCompensatedQuery(history: history)

        let hit = query.raycast(
            from: SimVec3.zero,
            direction: SimVec3(x: 1, y: 0, z: 0),
            maxDistance: 100,
            at: Tick(rawValue: 5)
        )

        #expect(hit?.entityID == id1)  // Should hit closer entity
    }

    @Test("Raycast respects max distance")
    func raycastRespectsMaxDistance() {
        var history = WorldStateHistory(maxTicks: 10)

        let targetID = EntityID(rawValue: 42)

        var state = makeWorldState(tick: 5)
        var entity = EntityState(id: targetID)
        entity.transform.position = SimVec3(x: 10, y: 0, z: 0)
        state.upsert(entity: WorldState.Entity(state: entity))
        history.record(state)

        let query = LagCompensatedQuery(history: history)

        // Max distance too short
        let hit = query.raycast(
            from: SimVec3.zero,
            direction: SimVec3(x: 1, y: 0, z: 0),
            maxDistance: 5,
            at: Tick(rawValue: 5)
        )

        #expect(hit == nil)
    }

    @Test("Raycast returns nil for unavailable tick")
    func raycastReturnsNilForUnavailableTick() {
        let history = WorldStateHistory(maxTicks: 5)
        let query = LagCompensatedQuery(history: history)

        let hit = query.raycast(
            from: SimVec3.zero,
            direction: SimVec3(x: 1, y: 0, z: 0),
            maxDistance: 100,
            at: Tick(rawValue: 5)
        )

        #expect(hit == nil)
    }

    // MARK: - Filter Tests

    @Test("Raycast respects exclude filter")
    func raycastRespectsExcludeFilter() {
        var history = WorldStateHistory(maxTicks: 10)

        let id1 = EntityID(rawValue: 1)
        let id2 = EntityID(rawValue: 2)

        var state = makeWorldState(tick: 5)

        // Entity 1 at distance 5 (closer)
        var entity1 = EntityState(id: id1)
        entity1.transform.position = SimVec3(x: 5, y: 0, z: 0)
        state.upsert(entity: WorldState.Entity(state: entity1))

        // Entity 2 at distance 10
        var entity2 = EntityState(id: id2)
        entity2.transform.position = SimVec3(x: 10, y: 0, z: 0)
        state.upsert(entity: WorldState.Entity(state: entity2))

        history.record(state)

        let query = LagCompensatedQuery(history: history)

        // Exclude entity 1 (shooter)
        let filter = CollisionFilter.excluding([id1])
        let hit = query.raycast(
            from: SimVec3.zero,
            direction: SimVec3(x: 1, y: 0, z: 0),
            maxDistance: 100,
            at: Tick(rawValue: 5),
            filter: filter
        )

        #expect(hit?.entityID == id2)  // Should hit entity 2 (entity 1 excluded)
    }

    @Test("Raycast respects include filter")
    func raycastRespectsIncludeFilter() {
        var history = WorldStateHistory(maxTicks: 10)

        let id1 = EntityID(rawValue: 1)
        let id2 = EntityID(rawValue: 2)

        var state = makeWorldState(tick: 5)

        var entity1 = EntityState(id: id1)
        entity1.transform.position = SimVec3(x: 5, y: 0, z: 0)
        state.upsert(entity: WorldState.Entity(state: entity1))

        var entity2 = EntityState(id: id2)
        entity2.transform.position = SimVec3(x: 10, y: 0, z: 0)
        state.upsert(entity: WorldState.Entity(state: entity2))

        history.record(state)

        let query = LagCompensatedQuery(history: history)

        // Only include entity 2
        let filter = CollisionFilter.including([id2])
        let hit = query.raycast(
            from: SimVec3.zero,
            direction: SimVec3(x: 1, y: 0, z: 0),
            maxDistance: 100,
            at: Tick(rawValue: 5),
            filter: filter
        )

        #expect(hit?.entityID == id2)
    }

    // MARK: - Overlap Sphere Tests

    @Test("Overlap sphere finds entities in radius")
    func overlapSphereFinsEntitiesInRadius() {
        var history = WorldStateHistory(maxTicks: 10)

        let id1 = EntityID(rawValue: 1)
        let id2 = EntityID(rawValue: 2)
        let id3 = EntityID(rawValue: 3)

        var state = makeWorldState(tick: 5)

        // Entity 1 at distance 1 - in radius
        var entity1 = EntityState(id: id1)
        entity1.transform.position = SimVec3(x: 1, y: 0, z: 0)
        state.upsert(entity: WorldState.Entity(state: entity1))

        // Entity 2 at distance 2 - in radius
        var entity2 = EntityState(id: id2)
        entity2.transform.position = SimVec3(x: 2, y: 0, z: 0)
        state.upsert(entity: WorldState.Entity(state: entity2))

        // Entity 3 at distance 10 - outside radius
        var entity3 = EntityState(id: id3)
        entity3.transform.position = SimVec3(x: 10, y: 0, z: 0)
        state.upsert(entity: WorldState.Entity(state: entity3))

        history.record(state)

        let query = LagCompensatedQuery(history: history)

        let results = query.overlapSphere(
            center: SimVec3.zero,
            radius: 3,
            at: Tick(rawValue: 5)
        )

        #expect(results.count == 2)
        #expect(results.contains(id1))
        #expect(results.contains(id2))
        #expect(!results.contains(id3))
    }

    @Test("Overlap sphere returns empty for unavailable tick")
    func overlapSphereReturnsEmptyForUnavailableTick() {
        let history = WorldStateHistory(maxTicks: 5)
        let query = LagCompensatedQuery(history: history)

        let results = query.overlapSphere(
            center: SimVec3.zero,
            radius: 10,
            at: Tick(rawValue: 5)
        )

        #expect(results.isEmpty)
    }

    // MARK: - Overlap Box Tests

    @Test("Overlap box finds entities in bounds")
    func overlapBoxFindsEntitiesInBounds() {
        var history = WorldStateHistory(maxTicks: 10)

        let id1 = EntityID(rawValue: 1)
        let id2 = EntityID(rawValue: 2)

        var state = makeWorldState(tick: 5)

        // Entity 1 inside box
        var entity1 = EntityState(id: id1)
        entity1.transform.position = SimVec3(x: 1, y: 1, z: 1)
        state.upsert(entity: WorldState.Entity(state: entity1))

        // Entity 2 outside box
        var entity2 = EntityState(id: id2)
        entity2.transform.position = SimVec3(x: 10, y: 10, z: 10)
        state.upsert(entity: WorldState.Entity(state: entity2))

        history.record(state)

        let query = LagCompensatedQuery(history: history)

        let results = query.overlapBox(
            center: SimVec3.zero,
            halfExtents: SimVec3(x: 3, y: 3, z: 3),
            at: Tick(rawValue: 5)
        )

        #expect(results.count == 1)
        #expect(results.contains(id1))
        #expect(!results.contains(id2))
    }

    // MARK: - Availability Tests

    @Test("Reports availability correctly")
    func reportsAvailability() {
        var history = WorldStateHistory(maxTicks: 5)

        for i: UInt64 in 5...10 {
            history.record(makeWorldState(tick: i))
        }

        let query = LagCompensatedQuery(history: history)

        #expect(query.isAvailable(tick: Tick(rawValue: 7)))
        #expect(!query.isAvailable(tick: Tick(rawValue: 4)))
        #expect(!query.isAvailable(tick: Tick(rawValue: 11)))
    }

    @Test("Reports available tick range")
    func reportsAvailableTickRange() {
        var history = WorldStateHistory(maxTicks: 10)

        for i: UInt64 in 5...10 {
            history.record(makeWorldState(tick: i))
        }

        let query = LagCompensatedQuery(history: history)

        let range = query.availableTickRange
        #expect(range != nil)
        #expect(range?.lowerBound == Tick(rawValue: 5))
        #expect(range?.upperBound == Tick(rawValue: 10))
    }

    // MARK: - CollisionFilter Tests

    @Test("CollisionFilter.all allows all entities")
    func allFilterAllowsAll() {
        let filter = CollisionFilter.all
        #expect(filter.allows(EntityID(rawValue: 1)))
        #expect(filter.allows(EntityID(rawValue: 999)))
    }

    @Test("CollisionFilter.excluding blocks specified entities")
    func excludingFilterBlocksSpecified() {
        let filter = CollisionFilter.excluding([EntityID(rawValue: 5)])
        #expect(filter.allows(EntityID(rawValue: 1)))
        #expect(!filter.allows(EntityID(rawValue: 5)))
    }

    @Test("CollisionFilter.including only allows specified entities")
    func includingFilterOnlyAllowsSpecified() {
        let filter = CollisionFilter.including([EntityID(rawValue: 5)])
        #expect(!filter.allows(EntityID(rawValue: 1)))
        #expect(filter.allows(EntityID(rawValue: 5)))
    }

    // MARK: - Helpers

    private func makeWorldState(tick: UInt64) -> WorldState {
        let parameters = WorldState.Parameters(simulation: SimulationConfiguration())
        var state = WorldState(parameters: parameters)
        state.synchronizeClock(tick: Tick(rawValue: tick), timestamp: SimTime(rawValue: tick * 16667))
        return state
    }
}
