import Foundation
import Testing
@testable import NumenSimulation
import NumenCore

@Suite("RewindQuery")
struct RewindQueryTests {

    // MARK: - Availability

    @Test("Reports tick availability correctly")
    func reportsTickAvailability() {
        var history = WorldStateHistory(maxTicks: 10)

        for i: UInt64 in 5...10 {
            history.record(makeWorldState(tick: i))
        }

        let query = RewindQuery(history: history)

        #expect(query.isAvailable(tick: Tick(rawValue: 5)))
        #expect(query.isAvailable(tick: Tick(rawValue: 10)))
        #expect(!query.isAvailable(tick: Tick(rawValue: 4)))
        #expect(!query.isAvailable(tick: Tick(rawValue: 11)))
    }

    @Test("Reports available tick range")
    func reportsAvailableTickRange() {
        var history = WorldStateHistory(maxTicks: 10)

        for i: UInt64 in 5...10 {
            history.record(makeWorldState(tick: i))
        }

        let query = RewindQuery(history: history)

        let range = query.availableTickRange
        #expect(range != nil)
        #expect(range?.lowerBound == Tick(rawValue: 5))
        #expect(range?.upperBound == Tick(rawValue: 10))
    }

    // MARK: - Single Entity Queries

    @Test("Queries entity at historical tick")
    func queriesEntityAtTick() {
        var history = WorldStateHistory(maxTicks: 10)

        let entityID = EntityID(rawValue: 42)
        var state = makeWorldState(tick: 5)
        var entity = EntityState(id: entityID)
        entity.transform.position = SimVec3(x: 10, y: 20, z: 30)
        state.upsert(entity: WorldState.Entity(state: entity))
        history.record(state)

        let query = RewindQuery(history: history)

        let result = query.entity(entityID, at: Tick(rawValue: 5))
        #expect(result != nil)
        #expect(result?.id == entityID)
        #expect(result?.transform.position.x == 10)
    }

    @Test("Queries transform at historical tick")
    func queriesTransformAtTick() {
        var history = WorldStateHistory(maxTicks: 10)

        let entityID = EntityID(rawValue: 42)
        var state = makeWorldState(tick: 5)
        var entity = EntityState(id: entityID)
        entity.transform.position = SimVec3(x: 1, y: 2, z: 3)
        entity.transform.rotation = SimAngle(degrees: 45)
        state.upsert(entity: WorldState.Entity(state: entity))
        history.record(state)

        let query = RewindQuery(history: history)

        let transform = query.transform(entityID, at: Tick(rawValue: 5))
        #expect(transform != nil)
        #expect(transform?.position.x == 1)
        #expect(transform?.position.y == 2)
        #expect(transform?.position.z == 3)
        #expect(transform?.rotation.degrees == 45)
    }

    @Test("Returns nil for missing entity")
    func returnsNilForMissingEntity() {
        var history = WorldStateHistory(maxTicks: 10)
        history.record(makeWorldState(tick: 5))

        let query = RewindQuery(history: history)

        let missingID = EntityID(rawValue: 999)
        #expect(query.entity(missingID, at: Tick(rawValue: 5)) == nil)
        #expect(query.transform(missingID, at: Tick(rawValue: 5)) == nil)
    }

    @Test("Returns nil for unavailable tick")
    func returnsNilForUnavailableTick() {
        var history = WorldStateHistory(maxTicks: 5)

        for i: UInt64 in 10...15 {
            history.record(makeWorldState(tick: i))
        }

        let query = RewindQuery(history: history)

        // Tick 5 was pruned
        #expect(query.entity(EntityID(rawValue: 1), at: Tick(rawValue: 5)) == nil)
        // Tick 20 doesn't exist
        #expect(query.entity(EntityID(rawValue: 1), at: Tick(rawValue: 20)) == nil)
    }

    @Test("Queries full world state at tick")
    func queriesWorldStateAtTick() {
        var history = WorldStateHistory(maxTicks: 10)
        history.record(makeWorldState(tick: 5))

        let query = RewindQuery(history: history)

        let state = query.worldState(at: Tick(rawValue: 5))
        #expect(state != nil)
        #expect(state?.tick.rawValue == 5)
    }

    // MARK: - Batch Queries

    @Test("Batch queries multiple entities")
    func batchQueriesEntities() {
        var history = WorldStateHistory(maxTicks: 10)

        let id1 = EntityID(rawValue: 1)
        let id2 = EntityID(rawValue: 2)
        let id3 = EntityID(rawValue: 3)
        let missingID = EntityID(rawValue: 999)

        var state = makeWorldState(tick: 5)

        var entity1 = EntityState(id: id1)
        entity1.transform.position = SimVec3(x: 10, y: 0, z: 0)
        state.upsert(entity: WorldState.Entity(state: entity1))

        var entity2 = EntityState(id: id2)
        entity2.transform.position = SimVec3(x: 20, y: 0, z: 0)
        state.upsert(entity: WorldState.Entity(state: entity2))

        var entity3 = EntityState(id: id3)
        entity3.transform.position = SimVec3(x: 30, y: 0, z: 0)
        state.upsert(entity: WorldState.Entity(state: entity3))

        history.record(state)

        let query = RewindQuery(history: history)
        let results = query.entities([id1, id2, id3, missingID], at: Tick(rawValue: 5))

        #expect(results.count == 3)
        #expect(results[id1]?.transform.position.x == 10)
        #expect(results[id2]?.transform.position.x == 20)
        #expect(results[id3]?.transform.position.x == 30)
        #expect(results[missingID] == nil)
    }

    @Test("Batch queries transforms")
    func batchQueriesTransforms() {
        var history = WorldStateHistory(maxTicks: 10)

        let id1 = EntityID(rawValue: 1)
        let id2 = EntityID(rawValue: 2)

        var state = makeWorldState(tick: 5)

        var entity1 = EntityState(id: id1)
        entity1.transform.position = SimVec3(x: 100, y: 200, z: 300)
        state.upsert(entity: WorldState.Entity(state: entity1))

        var entity2 = EntityState(id: id2)
        entity2.transform.rotation = SimAngle(degrees: 90)
        state.upsert(entity: WorldState.Entity(state: entity2))

        history.record(state)

        let query = RewindQuery(history: history)
        let results = query.transforms([id1, id2], at: Tick(rawValue: 5))

        #expect(results.count == 2)
        #expect(results[id1]?.position.x == 100)
        #expect(results[id2]?.rotation.degrees == 90)
    }

    @Test("Batch query returns empty for unavailable tick")
    func batchQueryReturnsEmptyForUnavailableTick() {
        var history = WorldStateHistory(maxTicks: 5)
        history.record(makeWorldState(tick: 10))

        let query = RewindQuery(history: history)

        let results = query.entities([EntityID(rawValue: 1)], at: Tick(rawValue: 5))
        #expect(results.isEmpty)
    }

    // MARK: - Interpolated Queries

    @Test("Interpolates transform between ticks")
    func interpolatesTransformBetweenTicks() {
        var history = WorldStateHistory(maxTicks: 10)

        let entityID = EntityID(rawValue: 42)

        var state1 = makeWorldState(tick: 5)
        var entity1 = EntityState(id: entityID)
        entity1.transform.position = SimVec3(x: 0, y: 0, z: 0)
        state1.upsert(entity: WorldState.Entity(state: entity1))
        history.record(state1)

        var state2 = makeWorldState(tick: 6)
        var entity2 = EntityState(id: entityID)
        entity2.transform.position = SimVec3(x: 10, y: 20, z: 30)
        state2.upsert(entity: WorldState.Entity(state: entity2))
        history.record(state2)

        let query = RewindQuery(history: history)

        // Interpolate at 50%
        let transform = query.interpolatedTransform(entityID, at: Tick(rawValue: 5), subTickAlpha: 0.5)
        #expect(transform != nil)
        #expect(transform?.position.x == 5)  // 0 + (10-0)*0.5
        #expect(transform?.position.y == 10) // 0 + (20-0)*0.5
        #expect(transform?.position.z == 15) // 0 + (30-0)*0.5
    }

    @Test("Interpolation returns base tick when alpha is zero")
    func interpolationReturnsBaseTickAtZero() {
        var history = WorldStateHistory(maxTicks: 10)

        let entityID = EntityID(rawValue: 42)

        var state = makeWorldState(tick: 5)
        var entity = EntityState(id: entityID)
        entity.transform.position = SimVec3(x: 100, y: 200, z: 300)
        state.upsert(entity: WorldState.Entity(state: entity))
        history.record(state)

        let query = RewindQuery(history: history)

        let transform = query.interpolatedTransform(entityID, at: Tick(rawValue: 5), subTickAlpha: 0)
        #expect(transform?.position.x == 100)
    }

    @Test("Interpolation returns base tick when next tick unavailable")
    func interpolationReturnsBaseWhenNextUnavailable() {
        var history = WorldStateHistory(maxTicks: 10)

        let entityID = EntityID(rawValue: 42)

        var state = makeWorldState(tick: 5)
        var entity = EntityState(id: entityID)
        entity.transform.position = SimVec3(x: 100, y: 200, z: 300)
        state.upsert(entity: WorldState.Entity(state: entity))
        history.record(state)

        let query = RewindQuery(history: history)

        // Tick 6 not recorded, should fall back to tick 5
        let transform = query.interpolatedTransform(entityID, at: Tick(rawValue: 5), subTickAlpha: 0.5)
        #expect(transform?.position.x == 100)
    }

    @Test("Interpolation returns nil when base tick unavailable")
    func interpolationReturnsNilWhenBaseUnavailable() {
        let history = WorldStateHistory(maxTicks: 10)
        let query = RewindQuery(history: history)

        let transform = query.interpolatedTransform(EntityID(rawValue: 1), at: Tick(rawValue: 5), subTickAlpha: 0.5)
        #expect(transform == nil)
    }

    // MARK: - SimTransform.lerp

    @Test("SimTransform lerp interpolates position")
    func transformLerpInterpolatesPosition() {
        let from = SimTransform(position: SimVec3(x: 0, y: 0, z: 0))
        let to = SimTransform(position: SimVec3(x: 10, y: 20, z: 30))

        let result = SimTransform.lerp(from: from, to: to, alpha: 0.25)

        #expect(result.position.x == 2.5)
        #expect(result.position.y == 5)
        #expect(result.position.z == 7.5)
    }

    @Test("SimTransform lerp clamps alpha")
    func transformLerpClampsAlpha() {
        let from = SimTransform(position: SimVec3(x: 0, y: 0, z: 0))
        let to = SimTransform(position: SimVec3(x: 10, y: 0, z: 0))

        let belowZero = SimTransform.lerp(from: from, to: to, alpha: -0.5)
        #expect(belowZero.position.x == 0)

        let aboveOne = SimTransform.lerp(from: from, to: to, alpha: 1.5)
        #expect(aboveOne.position.x == 10)
    }

    // MARK: - SimAngle.lerp

    @Test("SimAngle lerp takes shortest path")
    func angleLerpTakesShortestPath() {
        // 350° to 10° should go through 0°, not 180°
        let from = SimAngle(degrees: 350)
        let to = SimAngle(degrees: 10)

        let result = SimAngle.lerp(from: from, to: to, alpha: 0.5)

        // At 50%, should be at 0° (or 360°)
        let resultDegrees = result.degrees
        // Allow for floating point error
        #expect(abs(resultDegrees) < 1 || abs(resultDegrees - 360) < 1)
    }

    // MARK: - Debug State

    @Test("Debug state matches history")
    func debugStateMatchesHistory() {
        var history = WorldStateHistory(maxTicks: 10)

        for i: UInt64 in 1...5 {
            history.record(makeWorldState(tick: i))
        }

        let query = RewindQuery(history: history)
        let debug = query.debugState

        #expect(debug.capacity == 10)
        #expect(debug.count == 5)
    }

    // MARK: - Helpers

    private func makeWorldState(tick: UInt64) -> WorldState {
        let parameters = WorldState.Parameters(simulation: SimulationConfiguration())
        var state = WorldState(parameters: parameters)
        state.synchronizeClock(tick: Tick(rawValue: tick), timestamp: SimTime(rawValue: tick * 16667))
        return state
    }
}
