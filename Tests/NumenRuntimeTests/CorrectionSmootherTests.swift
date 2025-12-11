import Foundation
import Testing
@testable import NumenRuntime
@testable import NumenSimulation
import NumenCore

// MARK: - Basic Functionality

@Suite("Correction Smoother - Basic")
struct CorrectionSmootherBasicTests {
    @Test("Starts with no active blend")
    func startsWithNoBlend() {
        let smoother = CorrectionSmoother(blendDurationTicks: 4)
        #expect(!smoother.isSmoothing)
    }

    @Test("Zero blend ticks disables smoothing")
    func zeroBlendTicksDisables() {
        var smoother = CorrectionSmoother(blendDurationTicks: 0)

        let predicted = makeSnapshot(tick: 1, entities: [
            makeEntity(id: 1, x: 0, y: 0, z: 0)
        ])
        let authoritative = makeSnapshot(tick: 1, entities: [
            makeEntity(id: 1, x: 1, y: 0, z: 0)  // Large correction
        ])

        smoother.beginBlend(predicted: predicted, authoritative: authoritative, at: Tick(rawValue: 1))

        #expect(!smoother.isSmoothing)
    }

    @Test("Begins blend for significant correction")
    func beginsBlendsForSignificantCorrection() {
        var smoother = CorrectionSmoother(blendDurationTicks: 4, positionThreshold: 0.05)

        let predicted = makeSnapshot(tick: 1, entities: [
            makeEntity(id: 1, x: 0, y: 0, z: 0)
        ])
        let authoritative = makeSnapshot(tick: 1, entities: [
            makeEntity(id: 1, x: 0.5, y: 0, z: 0)  // 0.5 units correction
        ])

        smoother.beginBlend(predicted: predicted, authoritative: authoritative, at: Tick(rawValue: 1))

        #expect(smoother.isSmoothing)
    }

    @Test("Skips blend for small correction")
    func skipsBlendForSmallCorrection() {
        var smoother = CorrectionSmoother(blendDurationTicks: 4, positionThreshold: 0.1)

        let predicted = makeSnapshot(tick: 1, entities: [
            makeEntity(id: 1, x: 0, y: 0, z: 0)
        ])
        let authoritative = makeSnapshot(tick: 1, entities: [
            makeEntity(id: 1, x: 0.05, y: 0, z: 0)  // Below threshold
        ])

        smoother.beginBlend(predicted: predicted, authoritative: authoritative, at: Tick(rawValue: 1))

        #expect(!smoother.isSmoothing)
    }

    @Test("Snaps for large correction (teleport)")
    func snapsForLargeCorrection() {
        var smoother = CorrectionSmoother(
            blendDurationTicks: 4,
            positionThreshold: 0.05,
            largeCorrectionsThreshold: 2.0
        )

        let predicted = makeSnapshot(tick: 1, entities: [
            makeEntity(id: 1, x: 0, y: 0, z: 0)
        ])
        let authoritative = makeSnapshot(tick: 1, entities: [
            makeEntity(id: 1, x: 10, y: 0, z: 0)  // 10 units - teleport
        ])

        smoother.beginBlend(predicted: predicted, authoritative: authoritative, at: Tick(rawValue: 1))

        #expect(!smoother.isSmoothing)
    }

    @Test("Reset clears active blend")
    func resetClearsBlend() {
        var smoother = CorrectionSmoother(blendDurationTicks: 4)

        let predicted = makeSnapshot(tick: 1, entities: [
            makeEntity(id: 1, x: 0, y: 0, z: 0)
        ])
        let authoritative = makeSnapshot(tick: 1, entities: [
            makeEntity(id: 1, x: 1, y: 0, z: 0)
        ])

        smoother.beginBlend(predicted: predicted, authoritative: authoritative, at: Tick(rawValue: 1))
        #expect(smoother.isSmoothing)

        smoother.reset()
        #expect(!smoother.isSmoothing)
    }
}

// MARK: - Blend Progress

@Suite("Correction Smoother - Blend Progress")
struct CorrectionSmootherBlendTests {
    @Test("Blended snapshot progresses over ticks using WorldState")
    func blendedSnapshotProgresses() async {
        var smoother = CorrectionSmoother(blendDurationTicks: 4, positionThreshold: 0.01)

        // Use WorldState to create proper snapshots (matches how PredictionReconciler works)
        let parameters = WorldState.Parameters(simulation: SimulationConfiguration())

        var predictedWorld = WorldState(parameters: parameters)
        var predictedEntity = EntityState(id: EntityID(rawValue: 1))
        predictedEntity.transform.position = SimVec3(x: 0, y: 0, z: 0)
        predictedWorld.upsert(entity: WorldState.Entity(state: predictedEntity))
        predictedWorld.synchronizeClock(tick: Tick(rawValue: 10), timestamp: SimTime(rawValue: 10000))

        var authoritativeWorld = WorldState(parameters: parameters)
        var authoritativeEntity = EntityState(id: EntityID(rawValue: 1))
        // Use 0.5 unit correction - between threshold (0.01) and large threshold (2.0)
        authoritativeEntity.transform.position = SimVec3(x: 0.5, y: 0, z: 0)
        authoritativeWorld.upsert(entity: WorldState.Entity(state: authoritativeEntity))
        authoritativeWorld.synchronizeClock(tick: Tick(rawValue: 10), timestamp: SimTime(rawValue: 10000))

        let predictedSnapshot = predictedWorld.makeSnapshot()
        let authoritativeSnapshot = authoritativeWorld.makeSnapshot()

        // Verify snapshots have entities and positions decode correctly
        #expect(predictedSnapshot.entities.count == 1)
        #expect(authoritativeSnapshot.entities.count == 1)

        let decodedPredicted = EntityState(snapshotEntity: predictedSnapshot.entities[0])
        let decodedAuthoritative = EntityState(snapshotEntity: authoritativeSnapshot.entities[0])

        #expect(decodedPredicted.transform.position.x == 0)
        #expect(decodedAuthoritative.transform.position.x == 0.5)

        let delta = (decodedPredicted.transform.position - decodedAuthoritative.transform.position).length
        #expect(delta == 0.5)
        #expect(delta > smoother.positionThreshold)
        #expect(delta <= smoother.largeCorrectionsThreshold)

        smoother.beginBlend(
            predicted: predictedSnapshot,
            authoritative: authoritativeSnapshot,
            at: Tick(rawValue: 10)
        )
        #expect(smoother.isSmoothing)

        // Tick 11: 25% through blend (1/4)
        var frame1World = WorldState(parameters: parameters)
        var frame1Entity = EntityState(id: EntityID(rawValue: 1))
        frame1Entity.transform.position = SimVec3(x: 0.5, y: 0, z: 0)
        frame1World.upsert(entity: WorldState.Entity(state: frame1Entity))
        frame1World.synchronizeClock(tick: Tick(rawValue: 11), timestamp: SimTime(rawValue: 11000))

        let blended1 = smoother.blendedSnapshot(for: frame1World.makeSnapshot())
        #expect(blended1 != nil)

        // After blend duration (tick 14+), no more blending
        var frame5World = WorldState(parameters: parameters)
        var frame5Entity = EntityState(id: EntityID(rawValue: 1))
        frame5Entity.transform.position = SimVec3(x: 0.5, y: 0, z: 0)
        frame5World.upsert(entity: WorldState.Entity(state: frame5Entity))
        frame5World.synchronizeClock(tick: Tick(rawValue: 15), timestamp: SimTime(rawValue: 15000))

        let blended5 = smoother.blendedSnapshot(for: frame5World.makeSnapshot())
        #expect(blended5 == nil)
        #expect(!smoother.isSmoothing)
    }

    @Test("Returns nil when not blending")
    func returnsNilWhenNotBlending() {
        var smoother = CorrectionSmoother(blendDurationTicks: 4)

        let frame = makeSnapshot(tick: 1, entities: [
            makeEntity(id: 1, x: 0, y: 0, z: 0)
        ])

        let blended = smoother.blendedSnapshot(for: frame)
        #expect(blended == nil)
    }
}

// MARK: - Single Entity API

@Suite("Correction Smoother - Single Entity")
struct CorrectionSmootherSingleEntityTests {
    @Test("Record correction for single entity")
    func recordCorrectionSingleEntity() {
        var smoother = CorrectionSmoother(blendDurationTicks: 4, positionThreshold: 0.05)

        let predicted = SimTransform(position: SimVec3(x: 0, y: 0, z: 0))
        let authoritative = SimTransform(position: SimVec3(x: 1, y: 0, z: 0))

        smoother.recordCorrection(
            predicted: predicted,
            authoritative: authoritative,
            entityID: EntityID(rawValue: 1),
            at: Tick(rawValue: 10)
        )

        #expect(smoother.isSmoothing)
    }

    // Note: smoothedTransform is a convenience method that uses the blend's from snapshot.
    // For comprehensive blending tests, see the WorldState-based test above and
    // PredictionReconciliationTests which validates the full correction flow.
}

// MARK: - Debug State

@Suite("Correction Smoother - Debug State")
struct CorrectionSmootherDebugTests {
    @Test("Debug state reports configuration")
    func debugStateReportsConfig() {
        let smoother = CorrectionSmoother(
            blendDurationTicks: 4,
            positionThreshold: 0.1,
            largeCorrectionsThreshold: 3.0
        )

        let state = smoother.debugState

        #expect(state.blendDurationTicks == 4)
        #expect(state.positionThreshold == 0.1)
        #expect(state.largeCorrectionsThreshold == 3.0)
        #expect(!state.isSmoothing)
        #expect(state.blendProgress == nil)
    }

    @Test("Debug state reports blend status")
    func debugStateReportsBlendStatus() {
        var smoother = CorrectionSmoother(blendDurationTicks: 4, positionThreshold: 0.01)

        let predicted = makeSnapshot(tick: 1, entities: [
            makeEntity(id: 1, x: 0, y: 0, z: 0)
        ])
        let authoritative = makeSnapshot(tick: 1, entities: [
            makeEntity(id: 1, x: 1, y: 0, z: 0)
        ])

        smoother.beginBlend(predicted: predicted, authoritative: authoritative, at: Tick(rawValue: 1))

        let state = smoother.debugState
        #expect(state.isSmoothing)
    }
}

// MARK: - Helpers

private func makeSnapshot(
    tick: UInt64,
    entities: [WorldSnapshot.EntityState]
) -> WorldSnapshot {
    WorldSnapshot(
        tick: Tick(rawValue: tick),
        timestamp: SimTime(rawValue: tick * 16667),
        entities: entities
    )
}

private func makeEntity(
    id: UInt64,
    x: Float,
    y: Float,
    z: Float
) -> WorldSnapshot.EntityState {
    let entity = EntityState(
        id: EntityID(rawValue: id),
        transform: SimTransform(position: SimVec3(x: x, y: y, z: z))
    )
    return WorldSnapshot.EntityState(
        entity: entity.id,
        components: entity.makeSnapshotComponents()
    )
}
