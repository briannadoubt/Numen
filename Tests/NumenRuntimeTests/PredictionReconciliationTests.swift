import Foundation
import NumenCore
import NumenSimulation
import Testing
@testable import NumenRuntime

@Test func predictionHistoryReplaysCorrections() async throws {
    var config = NumenEngine.Config.defaultDesktop
    config.renderer.interpolationDelayTicks = 1
    config.prediction = PredictionConfiguration(
        isPredictionEnabled: true,
        allowsStateReconciliation: true,
        maxPredictionTicks: 6,
        reconciliationLookbackTicks: 6,
        correctionSmoothingTicks: 2,
        correctionPositionThreshold: 0.01
    )

    let recorder = RendererFrameRecorder()
    let hooks = NumenEngine.Hooks(renderer: .init(onFrame: { frame in
        Task { await recorder.append(frame) }
    }))
    let engine = NumenEngine(config: config, hooks: hooks)

    await engine.updateWorldForTesting { world in
        var entity = EntityState(id: EntityID(1))
        entity.transform.position = SimVec3(x: 0, y: 0, z: 0)
        world.upsert(entity: WorldState.Entity(state: entity))
    }

    await engine.requestRendererSnapshot(label: "predicted-seed")
    _ = await engine.runTestFrames(2, delta: engine.config.simulation.fixedTimeStep)

    var authoritativeWorld = WorldState(parameters: WorldState.Parameters(simulation: config.simulation))
    var authoritativeEntity = EntityState(id: EntityID(1))
    authoritativeEntity.transform.position = SimVec3(x: 1, y: 0, z: 0)
    authoritativeWorld.upsert(entity: WorldState.Entity(state: authoritativeEntity))
    authoritativeWorld.synchronizeClock(
        tick: Tick(rawValue: 1),
        timestamp: SimTime(rawValue: config.simulation.fixedTimeStep.rawValue)
    )

    await engine.injectAuthoritativeSnapshotForTesting(authoritativeWorld.makeSnapshot())
    await engine.requestRendererSnapshot(label: "authoritative-correction")
    _ = await engine.runTestFrames(2, delta: engine.config.simulation.fixedTimeStep)

    let frames = await recorder.waitForFrames(minimum: 2, timeout: .milliseconds(2000))
    #expect(frames.contains(where: { !$0.isAuthoritative }))
    #expect(frames.contains(where: { $0.isAuthoritative }))

    let status = await engine.subsystemStatus()
    #expect(status.simulation.currentTick.rawValue >= 2)
}

@Test func correctionSmootherBlendsTowardAuthority() async throws {
    let parameters = WorldState.Parameters(simulation: SimulationConfiguration())
    var predicted = WorldState(parameters: parameters)
    var predictedEntity = EntityState(id: EntityID(7))
    // Use 1.0 unit delta - between threshold (0.001) and large correction threshold (2.0)
    predictedEntity.transform.position = SimVec3(x: 1, y: 0, z: 0)
    predicted.upsert(entity: WorldState.Entity(state: predictedEntity))
    predicted.synchronizeClock(
        tick: Tick(rawValue: 2),
        timestamp: SimTime(rawValue: parameters.fixedTimeStep.rawValue &* 2)
    )

    var authoritative = predicted
    _ = authoritative.modifyEntity(withID: predictedEntity.id) { entity in
        entity.entityState.transform.position = SimVec3(x: 0, y: 0, z: 0)
    }

    var reconciler = PredictionReconciler(configuration: PredictionConfiguration(
        isPredictionEnabled: true,
        allowsStateReconciliation: true,
        maxPredictionTicks: 3,
        reconciliationLookbackTicks: 3,
        correctionSmoothingTicks: 3,
        correctionPositionThreshold: 0.001
    ))

    reconciler.recordPredictedSnapshot(predicted.makeSnapshot())
    _ = reconciler.reconcile(
        with: authoritative.makeSnapshot(),
        targetTick: Tick(rawValue: 2),
        parameters: parameters
    )

    var blendedWorld = predicted
    blendedWorld.advanceTick()
    guard let blended = reconciler.blendedSnapshot(ifNeededFor: blendedWorld.makeSnapshot()) else {
        Issue.record("Expected smoothing blend after correction")
        return
    }

    let blendedState = EntityState(snapshotEntity: blended.entities.first!)
    #expect(blendedState.transform.position.x < predictedEntity.transform.position.x)
    #expect(blendedState.transform.position.x >= authoritative.entity(withID: predictedEntity.id)?.entityState.transform.position.x ?? 0)
}

@Test func correctionSmootherCarriesForwardFrameProgress() async throws {
    let parameters = WorldState.Parameters(simulation: SimulationConfiguration())
    var predicted = WorldState(parameters: parameters)
    var predictedEntity = EntityState(id: EntityID(11))
    predictedEntity.transform.position = SimVec3(x: 0, y: 0, z: 0)
    predicted.upsert(entity: WorldState.Entity(state: predictedEntity))
    predicted.synchronizeClock(tick: .zero, timestamp: .zero)

    var authoritative = predicted
    _ = authoritative.modifyEntity(withID: predictedEntity.id) { entity in
        entity.entityState.transform.position = SimVec3(x: 1, y: 0, z: 0)
    }

    var reconciler = PredictionReconciler(configuration: PredictionConfiguration(
        isPredictionEnabled: true,
        allowsStateReconciliation: true,
        maxPredictionTicks: 3,
        reconciliationLookbackTicks: 3,
        correctionSmoothingTicks: 3,
        correctionPositionThreshold: 0.001
    ))

    reconciler.recordPredictedSnapshot(predicted.makeSnapshot())
    _ = reconciler.reconcile(
        with: authoritative.makeSnapshot(),
        targetTick: .zero,
        parameters: parameters
    )

    var liveWorld = predicted
    liveWorld.advanceTick()
    _ = liveWorld.modifyEntity(withID: predictedEntity.id) { entity in
        entity.entityState.transform.position = SimVec3(x: 2, y: 0, z: 0)
    }

    guard let blended = reconciler.blendedSnapshot(ifNeededFor: liveWorld.makeSnapshot()) else {
        Issue.record("Expected smoothing blend for frame after correction")
        return
    }

    let framePosition = liveWorld.entity(withID: predictedEntity.id)?.entityState.transform.position.x ?? 0
    let authoritativePosition = authoritative.entity(withID: predictedEntity.id)?.entityState.transform.position.x ?? 0
    let expectedBlend = framePosition + (authoritativePosition - predictedEntity.transform.position.x) / 3
    let blendedState = EntityState(snapshotEntity: blended.entities.first!)

    #expect(abs(blendedState.transform.position.x - expectedBlend) < 0.0001)
    #expect(blendedState.transform.position.x > framePosition)
}

@Test func smoothingPreservesNewEntitiesWithoutCorrections() async throws {
    let parameters = WorldState.Parameters(simulation: SimulationConfiguration())

    var predicted = WorldState(parameters: parameters)
    var predictedEntity = EntityState(id: EntityID(21))
    predictedEntity.transform.position = SimVec3(x: 0, y: 0, z: 0)
    predicted.upsert(entity: WorldState.Entity(state: predictedEntity))
    predicted.synchronizeClock(tick: .zero, timestamp: .zero)

    var authoritative = predicted
    _ = authoritative.modifyEntity(withID: predictedEntity.id) { entity in
        entity.entityState.transform.position = SimVec3(x: 2, y: 0, z: 0)
    }

    var reconciler = PredictionReconciler(configuration: PredictionConfiguration(
        isPredictionEnabled: true,
        allowsStateReconciliation: true,
        maxPredictionTicks: 3,
        reconciliationLookbackTicks: 3,
        correctionSmoothingTicks: 3,
        correctionPositionThreshold: 0.001
    ))

    reconciler.recordPredictedSnapshot(predicted.makeSnapshot())
    _ = reconciler.reconcile(
        with: authoritative.makeSnapshot(),
        targetTick: .zero,
        parameters: parameters
    )

    var liveWorld = predicted
    liveWorld.advanceTick()
    var newEntity = EntityState(id: EntityID(99))
    newEntity.transform.position = SimVec3(x: 5, y: 0, z: 0)
    liveWorld.upsert(entity: WorldState.Entity(state: newEntity))

    guard let blended = reconciler.blendedSnapshot(ifNeededFor: liveWorld.makeSnapshot()) else {
        Issue.record("Expected smoothing blend with pass-through entities")
        return
    }

    let blendedIDs = Set(blended.entities.map { $0.entity })
    #expect(blendedIDs.contains(predictedEntity.id))
    #expect(blendedIDs.contains(newEntity.id))

    if let preserved = blended.entities.first(where: { $0.entity == newEntity.id }) {
        let preservedState = EntityState(snapshotEntity: preserved)
        #expect(preservedState.transform.position == newEntity.transform.position)
    } else {
        Issue.record("Expected new entity to be preserved during smoothing")
    }
}
