import Foundation
import Testing
@testable import NumenRuntime
@testable import NumenSimulation
import NumenCore

@Test func interpolationBufferBlendsTransformsAndTracksDiagnostics() throws {
    var buffer = TransformInterpolationBuffer()
    let fixedStep = SimTime(rawValue: 16_666) // ~60 Hz

    let baseline = makeSnapshot(
        tick: Tick(rawValue: 1),
        timestamp: SimTime(rawValue: 16_666),
        positionX: 0
    )
    let advanced = makeSnapshot(
        tick: Tick(rawValue: 3),
        timestamp: SimTime(rawValue: 49_998),
        positionX: 2
    )

    // First ingest should produce interpolation metadata equal to the authoritative baseline.
    let first = buffer.ingest(baseline, fixedTimeStep: fixedStep, delayTicks: 1)
    let firstMeta = try #require(first.interpolationMeta)
    let firstEntities = try #require(first.interpolatedEntities)
    #expect(firstMeta.tick == baseline.tick)
    #expect(firstEntities[EntityID(rawValue: 1)]?.transform.position.x == 0)
    #expect(first.diagnostics.appliedDelayTicks == 1)
    #expect(first.diagnostics.sourceRange == baseline.tick...baseline.tick)
    #expect(first.diagnostics.rewoundAfterTick == nil)

    // Second ingest should interpolate halfway between tick 1 and 3 at tick 2 when delay is 1.
    let result = buffer.ingest(advanced, fixedTimeStep: fixedStep, delayTicks: 1)
    let meta = try #require(result.interpolationMeta)
    let entities = try #require(result.interpolatedEntities)
    #expect(meta.tick == Tick(rawValue: 2))
    #expect(entities[EntityID(rawValue: 1)]?.transform.position.x == 1)
    #expect(result.diagnostics.sourceRange == baseline.tick...advanced.tick)
    #expect(result.diagnostics.rewoundAfterTick == nil)

    // Rewinding with an earlier tick should surface the rewind diagnostic.
    let correction = makeSnapshot(
        tick: Tick(rawValue: 2),
        timestamp: SimTime(rawValue: 33_332),
        positionX: 4
    )
    let correctionResult = buffer.ingest(correction, fixedTimeStep: fixedStep, delayTicks: 1)
    #expect(correctionResult.diagnostics.rewoundAfterTick == correction.tick)
}

private func makeSnapshot(tick: Tick, timestamp: SimTime, positionX: Float) -> WorldSnapshot {
    let entity = EntityState(
        id: 1,
        transform: SimTransform(position: SimVec3(x: positionX, y: 0, z: 0))
    )
    return WorldSnapshot(
        tick: tick,
        timestamp: timestamp,
        entities: [
            WorldSnapshot.EntityState(
                entity: entity.id,
                components: entity.makeSnapshotComponents()
            )
        ]
    )
}

private func positionX(from snapshot: WorldSnapshot) -> Float {
    guard let entity = snapshot.entities.first else { return -1 }
    let state = NumenSimulation.EntityState(snapshotEntity: entity)
    return state.transform.position.x
}
