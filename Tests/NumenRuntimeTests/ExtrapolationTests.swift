import Foundation
import Testing
@testable import NumenRuntime
@testable import NumenSimulation
import NumenCore

// MARK: - InterpolationMode Tests

@Suite("Extrapolation - InterpolationMode")
struct InterpolationModeTests {
    @Test("Interpolating mode is not extrapolating")
    func interpolatingNotExtrapolating() {
        let mode = InterpolationMode.interpolating(alpha: 0.5)
        #expect(!mode.isExtrapolating)
        #expect(!mode.isStale)
    }

    @Test("Extrapolating mode is extrapolating")
    func extrapolatingIsExtrapolating() {
        let mode = InterpolationMode.extrapolating(beyondTicks: 3)
        #expect(mode.isExtrapolating)
        #expect(!mode.isStale)
    }

    @Test("Stale mode is extrapolating and stale")
    func staleIsStale() {
        let mode = InterpolationMode.stale(staleTicks: 5)
        #expect(mode.isExtrapolating)
        #expect(mode.isStale)
    }

    @Test("Modes are equatable")
    func modesEquatable() {
        #expect(InterpolationMode.interpolating(alpha: 0.5) == InterpolationMode.interpolating(alpha: 0.5))
        #expect(InterpolationMode.extrapolating(beyondTicks: 2) == InterpolationMode.extrapolating(beyondTicks: 2))
        #expect(InterpolationMode.stale(staleTicks: 1) == InterpolationMode.stale(staleTicks: 1))
        #expect(InterpolationMode.interpolating(alpha: 0.5) != InterpolationMode.extrapolating(beyondTicks: 1))
    }
}

// MARK: - EntityState Extrapolation Tests

@Suite("Extrapolation - EntityState")
struct EntityStateExtrapolationTests {
    let tickDuration = SimTime.seconds(1.0 / 60.0)  // 60 ticks/sec

    @Test("Extrapolates position with linear velocity")
    func extrapolatesPositionWithVelocity() {
        let entity = makeEntity(
            id: 1,
            position: SimVec3(x: 0, y: 0, z: 0),
            velocity: SimVec3(x: 60, y: 0, z: 0)  // 60 units/sec = 1 unit/tick at 60fps
        )

        let extrapolated = entity.extrapolated(ticks: 3, tickDuration: tickDuration)

        // After 3 ticks at 60 units/sec, should move ~3 units
        // tickDuration is ~16.67ms, so 3 ticks = 50ms = 0.05 sec
        // At 60 units/sec, that's 60 * 0.05 = 3 units
        let actualX = extrapolated.transform.position.x
        #expect(actualX > 2.9 && actualX < 3.1, "Expected ~3.0, got \(actualX)")
        #expect(extrapolated.transform.position.y == 0)
        #expect(extrapolated.transform.position.z == 0)
    }

    @Test("Extrapolates rotation with angular velocity")
    func extrapolatesRotationWithAngularVelocity() {
        let entity = makeEntity(
            id: 1,
            position: .zero,
            velocity: .zero,
            angularVelocity: SimAngle(radians: Float.pi)  // pi radians/sec
        )

        // At 60fps, each tick is 1/60 sec, so 60 ticks = 1 sec = pi radians
        let extrapolated = entity.extrapolated(ticks: 60, tickDuration: tickDuration)

        // Should have rotated by approximately pi radians
        let actualRotation = extrapolated.transform.rotation.radians
        #expect(actualRotation > 3.0 && actualRotation < 3.3, "Expected ~pi (3.14), got \(actualRotation)")
    }

    @Test("Returns self when ticks is zero")
    func returnsSelfWhenZeroTicks() {
        let entity = makeEntity(id: 1, position: SimVec3(x: 5, y: 5, z: 5))

        let extrapolated = entity.extrapolated(ticks: 0, tickDuration: tickDuration)

        #expect(extrapolated.transform.position == entity.transform.position)
    }

    @Test("Preserves entity ID and kinematics")
    func preservesEntityIDAndKinematics() {
        let entity = makeEntity(
            id: 42,
            position: .zero,
            velocity: SimVec3(x: 10, y: 20, z: 30)
        )

        let extrapolated = entity.extrapolated(ticks: 5, tickDuration: tickDuration)

        #expect(extrapolated.id.rawValue == 42)
        // Kinematics should be preserved (velocity doesn't change during extrapolation)
        #expect(extrapolated.kinematics.linearVelocity == entity.kinematics.linearVelocity)
    }
}

// MARK: - InterpolationPair Extrapolation Tests

@Suite("Extrapolation - InterpolationPair")
struct InterpolationPairExtrapolationTests {
    let tickDuration = SimTime.seconds(1.0 / 60.0)

    @Test("Returns interpolating mode when within snapshot range")
    func returnsInterpolatingWithinRange() {
        let from = makeSnapshot(tick: 1, timestamp: 1000, entities: [
            makeSnapshotEntity(id: 1, x: 0, y: 0, z: 0)
        ])
        let to = makeSnapshot(tick: 2, timestamp: 2000, entities: [
            makeSnapshotEntity(id: 1, x: 10, y: 0, z: 0)
        ])

        let pair = InterpolationPair(from: from, to: to, alpha: 0.5)
        let result = pair.entityState(
            for: EntityID(rawValue: 1),
            renderTime: SimTime(rawValue: 1500),
            tickDuration: tickDuration
        )

        #expect(result != nil)
        if case .interpolating = result!.mode {
            // Expected
        } else {
            Issue.record("Expected interpolating mode, got \(result!.mode)")
        }
    }

    @Test("Returns extrapolating mode when beyond snapshot")
    func returnsExtrapolatingBeyondSnapshot() {
        let from = makeSnapshot(tick: 1, timestamp: 1000, entities: [
            makeSnapshotEntity(id: 1, x: 0, y: 0, z: 0)
        ])
        let to = makeSnapshot(tick: 2, timestamp: 2000, entities: [
            makeSnapshotEntity(id: 1, x: 10, y: 0, z: 0)
        ])

        let pair = InterpolationPair(from: from, to: to, alpha: 1.0)

        // Render time is 3 ticks beyond 'to' timestamp
        let beyondTime = SimTime(rawValue: 2000 + 3 * tickDuration.rawValue)
        let result = pair.entityState(
            for: EntityID(rawValue: 1),
            renderTime: beyondTime,
            tickDuration: tickDuration,
            maxExtrapolationTicks: 6
        )

        #expect(result != nil)
        if case .extrapolating(let beyondTicks) = result!.mode {
            #expect(beyondTicks == 3)
        } else {
            Issue.record("Expected extrapolating mode, got \(result!.mode)")
        }
    }

    @Test("Returns stale mode when beyond extrapolation limit")
    func returnsStaleWhenBeyondLimit() {
        let from = makeSnapshot(tick: 1, timestamp: 1000, entities: [
            makeSnapshotEntity(id: 1, x: 0, y: 0, z: 0)
        ])
        let to = makeSnapshot(tick: 2, timestamp: 2000, entities: [
            makeSnapshotEntity(id: 1, x: 10, y: 0, z: 0)
        ])

        let pair = InterpolationPair(from: from, to: to, alpha: 1.0)

        // Render time is 10 ticks beyond 'to', max extrapolation is 6
        let staleBeyondTime = SimTime(rawValue: 2000 + 10 * tickDuration.rawValue)
        let result = pair.entityState(
            for: EntityID(rawValue: 1),
            renderTime: staleBeyondTime,
            tickDuration: tickDuration,
            maxExtrapolationTicks: 6
        )

        #expect(result != nil)
        if case .stale(let staleTicks) = result!.mode {
            #expect(staleTicks == 4)  // 10 - 6 = 4 ticks past limit
        } else {
            Issue.record("Expected stale mode, got \(result!.mode)")
        }
    }

    @Test("Returns nil for non-existent entity")
    func returnsNilForNonExistent() {
        let from = makeSnapshot(tick: 1, timestamp: 1000, entities: [
            makeSnapshotEntity(id: 1, x: 0, y: 0, z: 0)
        ])
        let to = makeSnapshot(tick: 2, timestamp: 2000, entities: [
            makeSnapshotEntity(id: 1, x: 10, y: 0, z: 0)
        ])

        let pair = InterpolationPair(from: from, to: to, alpha: 0.5)
        let result = pair.entityState(
            for: EntityID(rawValue: 999),
            renderTime: SimTime(rawValue: 1500),
            tickDuration: tickDuration
        )

        #expect(result == nil)
    }

    @Test("allEntityStates returns correct modes for all entities")
    func allEntityStatesReturnsCorrectModes() {
        let from = makeSnapshot(tick: 1, timestamp: 1000, entities: [
            makeSnapshotEntity(id: 1, x: 0, y: 0, z: 0),
            makeSnapshotEntity(id: 2, x: 100, y: 0, z: 0)
        ])
        let to = makeSnapshot(tick: 2, timestamp: 2000, entities: [
            makeSnapshotEntity(id: 1, x: 10, y: 0, z: 0),
            makeSnapshotEntity(id: 2, x: 110, y: 0, z: 0)
        ])

        let pair = InterpolationPair(from: from, to: to, alpha: 0.5)
        let results = pair.allEntityStates(
            renderTime: SimTime(rawValue: 1500),
            tickDuration: tickDuration
        )

        #expect(results.count == 2)
        for result in results {
            if case .interpolating = result.mode {
                // Expected
            } else {
                Issue.record("Expected interpolating mode")
            }
        }
    }
}

// MARK: - SnapshotBuffer Extrapolation Tests

@Suite("Extrapolation - SnapshotBuffer")
struct SnapshotBufferExtrapolationTests {
    let tickDuration = SimTime.seconds(1.0 / 60.0)

    @Test("interpolationMode returns interpolating within range")
    func interpolationModeWithinRange() async {
        let buffer = SnapshotBuffer(capacity: 3)

        await buffer.push(makeSnapshot(tick: 1, timestamp: 1000, entities: []))
        await buffer.push(makeSnapshot(tick: 2, timestamp: 2000, entities: []))

        let mode = await buffer.interpolationMode(
            for: SimTime(rawValue: 1500),
            tickDuration: tickDuration
        )

        if case .interpolating = mode {
            // Expected
        } else {
            Issue.record("Expected interpolating mode, got \(mode)")
        }
    }

    @Test("interpolationMode returns extrapolating beyond range")
    func interpolationModeBeyondRange() async {
        let buffer = SnapshotBuffer(capacity: 3)

        await buffer.push(makeSnapshot(tick: 1, timestamp: 1000, entities: []))
        await buffer.push(makeSnapshot(tick: 2, timestamp: 2000, entities: []))

        // 3 ticks beyond last snapshot
        let beyondTime = SimTime(rawValue: 2000 + 3 * tickDuration.rawValue)
        let mode = await buffer.interpolationMode(
            for: beyondTime,
            tickDuration: tickDuration,
            maxExtrapolationTicks: 6
        )

        if case .extrapolating(let beyond) = mode {
            #expect(beyond == 3)
        } else {
            Issue.record("Expected extrapolating mode, got \(mode)")
        }
    }

    @Test("interpolationMode returns stale beyond limit")
    func interpolationModeStale() async {
        let buffer = SnapshotBuffer(capacity: 3)

        await buffer.push(makeSnapshot(tick: 1, timestamp: 1000, entities: []))
        await buffer.push(makeSnapshot(tick: 2, timestamp: 2000, entities: []))

        // 10 ticks beyond, max is 6
        let staleTime = SimTime(rawValue: 2000 + 10 * tickDuration.rawValue)
        let mode = await buffer.interpolationMode(
            for: staleTime,
            tickDuration: tickDuration,
            maxExtrapolationTicks: 6
        )

        if case .stale(let staleTicks) = mode {
            #expect(staleTicks == 4)
        } else {
            Issue.record("Expected stale mode, got \(mode)")
        }
    }

    @Test("entityState returns extrapolated state")
    func entityStateReturnsExtrapolated() async {
        let buffer = SnapshotBuffer(capacity: 3)

        // Entity moving at 60 units/sec in X direction
        await buffer.push(makeSnapshot(tick: 1, timestamp: 1000, entities: [
            makeSnapshotEntity(id: 1, x: 0, y: 0, z: 0, vx: 60, vy: 0, vz: 0)
        ]))
        await buffer.push(makeSnapshot(tick: 2, timestamp: 2000, entities: [
            makeSnapshotEntity(id: 1, x: 1, y: 0, z: 0, vx: 60, vy: 0, vz: 0)
        ]))

        // Query 3 ticks beyond
        let beyondTime = SimTime(rawValue: 2000 + 3 * tickDuration.rawValue)
        let result = await buffer.entityState(
            for: EntityID(rawValue: 1),
            at: beyondTime,
            tickDuration: tickDuration,
            maxExtrapolationTicks: 6
        )

        #expect(result != nil)
        if case .extrapolating = result!.mode {
            // Position should be extrapolated forward
            // Was at x=1 at tick 2, extrapolated 3 ticks at 60 u/s = ~3 more units
            #expect(result!.state.transform.position.x > 1.0)
        } else {
            Issue.record("Expected extrapolating mode")
        }
    }
}

// MARK: - ExtrapolationDebugState Tests

@Suite("Extrapolation - DebugState")
struct ExtrapolationDebugStateTests {
    @Test("Debug state reports correct values")
    func debugStateReportsCorrectValues() {
        let state = ExtrapolationDebugState(
            mode: .extrapolating(beyondTicks: 2),
            extrapolatingCount: 5,
            staleCount: 1,
            totalCount: 10
        )

        #expect(state.hasExtrapolation)
        #expect(state.hasStaleEntities)
        #expect(state.extrapolatingCount == 5)
        #expect(state.staleCount == 1)
        #expect(state.totalCount == 10)
    }

    @Test("Debug state reports no extrapolation when interpolating")
    func debugStateNoExtrapolation() {
        let state = ExtrapolationDebugState(
            mode: .interpolating(alpha: 0.5),
            extrapolatingCount: 0,
            staleCount: 0,
            totalCount: 10
        )

        #expect(!state.hasExtrapolation)
        #expect(!state.hasStaleEntities)
    }
}

// MARK: - Helpers

private func makeEntity(
    id: UInt64,
    position: SimVec3,
    velocity: SimVec3 = .zero,
    angularVelocity: SimAngle = .zero
) -> EntityState {
    EntityState(
        id: EntityID(rawValue: id),
        transform: SimTransform(position: position),
        kinematics: EntityState.Kinematics(
            linearVelocity: velocity,
            angularVelocity: angularVelocity
        )
    )
}

private func makeSnapshot(
    tick: UInt64,
    timestamp: UInt64,
    entities: [WorldSnapshot.EntityState]
) -> WorldSnapshot {
    WorldSnapshot(
        tick: Tick(rawValue: tick),
        timestamp: SimTime(rawValue: timestamp),
        entities: entities
    )
}

private func makeSnapshotEntity(
    id: UInt64,
    x: Float,
    y: Float,
    z: Float,
    vx: Float = 0,
    vy: Float = 0,
    vz: Float = 0
) -> WorldSnapshot.EntityState {
    let entity = EntityState(
        id: EntityID(rawValue: id),
        transform: SimTransform(position: SimVec3(x: x, y: y, z: z)),
        kinematics: EntityState.Kinematics(linearVelocity: SimVec3(x: vx, y: vy, z: vz))
    )
    return WorldSnapshot.EntityState(
        entity: entity.id,
        components: entity.makeSnapshotComponents()
    )
}
