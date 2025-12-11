import Foundation
import Testing
@testable import NumenSimulation
import NumenCore

@Suite("WorldStateHistory")
struct WorldStateHistoryTests {

    // MARK: - Initialization

    @Test("Initializes with specified capacity")
    func initializesWithCapacity() {
        let history = WorldStateHistory(maxTicks: 20)
        #expect(history.capacity == 20)
        #expect(history.isEmpty)
        #expect(history.count == 0)
        #expect(history.tickRange == nil)
    }

    @Test("Default capacity is 12 ticks")
    func defaultCapacity() {
        let history = WorldStateHistory()
        #expect(history.capacity == 12)
    }

    // MARK: - Recording

    @Test("Records and retrieves single state")
    func recordsAndRetrievesSingleState() {
        var history = WorldStateHistory(maxTicks: 10)
        let state = makeWorldState(tick: 5)

        history.record(state)

        #expect(history.count == 1)
        #expect(!history.isEmpty)

        let retrieved = history.worldState(at: Tick(rawValue: 5))
        #expect(retrieved != nil)
        #expect(retrieved?.tick.rawValue == 5)
    }

    @Test("Records multiple states")
    func recordsMultipleStates() {
        var history = WorldStateHistory(maxTicks: 10)

        for i: UInt64 in 1...5 {
            history.record(makeWorldState(tick: i))
        }

        #expect(history.count == 5)
        #expect(history.tickRange == Tick(rawValue: 1)...Tick(rawValue: 5))

        for i: UInt64 in 1...5 {
            let state = history.worldState(at: Tick(rawValue: i))
            #expect(state != nil)
            #expect(state?.tick.rawValue == i)
        }
    }

    @Test("Prunes old states when capacity exceeded")
    func prunesOldStates() {
        var history = WorldStateHistory(maxTicks: 5)

        // Record ticks 1-10
        for i: UInt64 in 1...10 {
            history.record(makeWorldState(tick: i))
        }

        // Should only have ticks 6-10
        #expect(history.count == 5)
        #expect(history.tickRange == Tick(rawValue: 6)...Tick(rawValue: 10))

        // Old ticks should return nil
        for i: UInt64 in 1...5 {
            #expect(history.worldState(at: Tick(rawValue: i)) == nil)
        }

        // Recent ticks should be available
        for i: UInt64 in 6...10 {
            let state = history.worldState(at: Tick(rawValue: i))
            #expect(state != nil)
            #expect(state?.tick.rawValue == i)
        }
    }

    // MARK: - Querying

    @Test("Returns nil for tick not yet recorded")
    func returnsNilForFutureTick() {
        var history = WorldStateHistory(maxTicks: 10)
        history.record(makeWorldState(tick: 5))

        #expect(history.worldState(at: Tick(rawValue: 10)) == nil)
    }

    @Test("Returns nil for tick outside range")
    func returnsNilForOutsideRange() {
        var history = WorldStateHistory(maxTicks: 5)

        for i: UInt64 in 10...15 {
            history.record(makeWorldState(tick: i))
        }

        // Too old
        #expect(history.worldState(at: Tick(rawValue: 5)) == nil)
        // Too new (not recorded)
        #expect(history.worldState(at: Tick(rawValue: 20)) == nil)
    }

    @Test("Queries specific entity at tick")
    func queriesEntityAtTick() {
        var history = WorldStateHistory(maxTicks: 10)

        let entityID = EntityID(rawValue: 42)
        var state = makeWorldState(tick: 5)
        var entity = EntityState(id: entityID)
        entity.transform.position = SimVec3(x: 10, y: 20, z: 30)
        state.upsert(entity: WorldState.Entity(state: entity))

        history.record(state)

        let retrieved = history.entity(entityID, at: Tick(rawValue: 5))
        #expect(retrieved != nil)
        #expect(retrieved?.id == entityID)
        #expect(retrieved?.transform.position.x == 10)
        #expect(retrieved?.transform.position.y == 20)
        #expect(retrieved?.transform.position.z == 30)
    }

    @Test("Returns nil for missing entity")
    func returnsNilForMissingEntity() {
        var history = WorldStateHistory(maxTicks: 10)
        history.record(makeWorldState(tick: 5))

        let missingID = EntityID(rawValue: 999)
        #expect(history.entity(missingID, at: Tick(rawValue: 5)) == nil)
    }

    @Test("Queries transform at tick")
    func queriesTransformAtTick() {
        var history = WorldStateHistory(maxTicks: 10)

        let entityID = EntityID(rawValue: 42)
        var state = makeWorldState(tick: 5)
        var entity = EntityState(id: entityID)
        entity.transform.position = SimVec3(x: 1, y: 2, z: 3)
        state.upsert(entity: WorldState.Entity(state: entity))

        history.record(state)

        let transform = history.transform(for: entityID, at: Tick(rawValue: 5))
        #expect(transform != nil)
        #expect(transform?.position.x == 1)
        #expect(transform?.position.y == 2)
        #expect(transform?.position.z == 3)
    }

    // MARK: - Contains

    @Test("Contains reports correct state")
    func containsReportsCorrectState() {
        var history = WorldStateHistory(maxTicks: 5)

        for i: UInt64 in 1...5 {
            history.record(makeWorldState(tick: i))
        }

        #expect(history.contains(tick: Tick(rawValue: 3)))
        #expect(!history.contains(tick: Tick(rawValue: 10)))
    }

    // MARK: - Clear

    @Test("Clear removes all history")
    func clearRemovesAllHistory() {
        var history = WorldStateHistory(maxTicks: 10)

        for i: UInt64 in 1...5 {
            history.record(makeWorldState(tick: i))
        }

        #expect(!history.isEmpty)

        history.clear()

        #expect(history.isEmpty)
        #expect(history.count == 0)
        #expect(history.tickRange == nil)
        #expect(history.worldState(at: Tick(rawValue: 3)) == nil)
    }

    // MARK: - Debug State

    @Test("Debug state reports correct values")
    func debugStateReportsCorrectValues() {
        var history = WorldStateHistory(maxTicks: 10)

        for i: UInt64 in 5...8 {
            history.record(makeWorldState(tick: i))
        }

        let debug = history.debugState

        #expect(debug.capacity == 10)
        #expect(debug.count == 4)
        #expect(debug.oldestTick == Tick(rawValue: 5))
        #expect(debug.newestTick == Tick(rawValue: 8))
        #expect(debug.fillPercentage == 0.4)
    }

    // MARK: - Edge Cases

    @Test("Handles tick 0")
    func handlesTickZero() {
        var history = WorldStateHistory(maxTicks: 5)
        history.record(makeWorldState(tick: 0))

        #expect(history.worldState(at: Tick(rawValue: 0)) != nil)
        #expect(history.count == 1)
    }

    @Test("Handles very large tick numbers")
    func handlesLargeTicks() {
        var history = WorldStateHistory(maxTicks: 5)
        let largeTick: UInt64 = 1_000_000_000

        for i: UInt64 in 0..<5 {
            history.record(makeWorldState(tick: largeTick + i))
        }

        #expect(history.count == 5)
        #expect(history.worldState(at: Tick(rawValue: largeTick)) != nil)
        #expect(history.worldState(at: Tick(rawValue: largeTick + 4)) != nil)
    }

    @Test("Ring buffer wraps correctly")
    func ringBufferWrapsCorrectly() {
        var history = WorldStateHistory(maxTicks: 3)

        // Record ticks 1, 2, 3
        for i: UInt64 in 1...3 {
            history.record(makeWorldState(tick: i))
        }

        #expect(history.tickRange == Tick(rawValue: 1)...Tick(rawValue: 3))

        // Record tick 4, should evict tick 1
        history.record(makeWorldState(tick: 4))

        #expect(history.tickRange == Tick(rawValue: 2)...Tick(rawValue: 4))
        #expect(history.worldState(at: Tick(rawValue: 1)) == nil)
        #expect(history.worldState(at: Tick(rawValue: 4)) != nil)

        // Record tick 5, should evict tick 2
        history.record(makeWorldState(tick: 5))

        #expect(history.tickRange == Tick(rawValue: 3)...Tick(rawValue: 5))
        #expect(history.worldState(at: Tick(rawValue: 2)) == nil)
        #expect(history.worldState(at: Tick(rawValue: 5)) != nil)
    }

    // MARK: - Helpers

    private func makeWorldState(tick: UInt64) -> WorldState {
        let parameters = WorldState.Parameters(simulation: SimulationConfiguration())
        var state = WorldState(parameters: parameters)
        state.synchronizeClock(tick: Tick(rawValue: tick), timestamp: SimTime(rawValue: tick * 16667))
        return state
    }
}
