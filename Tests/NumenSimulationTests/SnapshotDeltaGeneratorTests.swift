import NumenCore
import Testing
@testable import NumenSimulation

@Test func snapshotGeneratorEmitsDeltasAfterInterval() async throws {
    var world = seededWorld(entityID: 1)
    var generator = SnapshotDeltaGenerator(configuration: .init(interval: .everyTicks(2)))

    guard let initialEmission = generator.update(world: world) else {
        Issue.record("Expected initial snapshot emission")
        return
    }
    #expect(initialEmission.delta == nil)
    #expect(initialEmission.reason == .bootstrapping)

    world.advanceTick()
    world.modifyEntity(withID: 1) { entity in
        var state = entity.entityState
        state.transform.position = SimVec3(x: 5, y: 0, z: 0)
        state.attributes.upsertValue(
            EntityState.AttributeValue(current: 50, minimum: 0, maximum: 100, regenPerSecond: 5),
            for: "health"
        )
        entity.entityState = state
    }

    #expect(generator.update(world: world) == nil)

    world.advanceTick()
    guard let intervalEmission = generator.update(world: world) else {
        Issue.record("Expected interval-based emission")
        return
    }
    if case let .interval(amount) = intervalEmission.reason {
        #expect(amount == 2)
    } else {
        Issue.record("Expected interval-based emission")
    }

    guard let delta = intervalEmission.delta else {
        Issue.record("Expected delta payload once a baseline exists")
        return
    }
    var reconstructed = initialEmission.snapshot
    reconstructed.apply(delta)
    #expect(reconstructed == intervalEmission.snapshot)

    #expect(intervalEmission.metrics.entityCount == 1)
    if let entity = intervalEmission.snapshot.entities.first {
        #expect(intervalEmission.metrics.componentCount == entity.components.count)
    } else {
        Issue.record("Expected at least one entity in snapshot")
    }
    #expect(intervalEmission.metrics.payloadBytes > 0)

    guard let deltaMetrics = intervalEmission.deltaMetrics else {
        Issue.record("Expected delta metrics to accompany the delta payload")
        return
    }
    #expect(deltaMetrics.upserts >= 1)
    #expect(deltaMetrics.removals == 0)
    #expect(deltaMetrics.payloadBytes > 0)
    #expect(deltaMetrics.estimatedUncompressedBytes >= deltaMetrics.payloadBytes)
    #expect(deltaMetrics.compressionSavingsBytes == deltaMetrics.estimatedUncompressedBytes - deltaMetrics.payloadBytes)
    #expect(deltaMetrics.compressionRatio <= 1.0)
}

@Test func manualSnapshotsBypassDisabledIntervals() async throws {
    var world = seededWorld(entityID: 7)
    var generator = SnapshotDeltaGenerator(
        configuration: .init(interval: .disabled, emitsInitialSnapshot: false)
    )

    #expect(generator.update(world: world) == nil)

    generator.requestSnapshotNow(label: "debug inspector")
    guard let manualEmission = generator.update(world: world) else {
        Issue.record("Expected manual snapshot emission")
        return
    }
    if case let .manual(label) = manualEmission.reason {
        #expect(label == "debug inspector")
    } else {
        Issue.record("Expected manual emission reason")
    }
    #expect(manualEmission.delta == nil)

    world.advanceTick()
    world.modifyEntity(withID: 7) { entity in
        var state = entity.entityState
        state.transform.position = SimVec3(x: 10, y: 0, z: 1)
        state.flags.insert(.isInvulnerable)
        entity.entityState = state
    }

    guard let forcedEmission = generator.update(world: world, forceFullSnapshot: true) else {
        Issue.record("Expected forced snapshot emission")
        return
    }
    #expect(forcedEmission.delta != nil)
    #expect(forcedEmission.metrics.entityCount == 1)
    if case .forced = forcedEmission.reason {
        // expected
    } else {
        Issue.record("Expected forced emission")
    }

    var replay = manualEmission.snapshot
    if let delta = forcedEmission.delta {
        replay.apply(delta)
    }
    #expect(replay == forcedEmission.snapshot)

    guard let deltaEmission = generator.lastDeltaEmission else {
        Issue.record("Expected delta emission record")
        return
    }
    #expect(deltaEmission.baselineTick == manualEmission.snapshot.tick)
}

private func seededWorld(entityID: EntityID) -> WorldState {
    var world = WorldState()
    world.upsert(entity: seededEntity(entityID: entityID))
    return world
}

private func seededEntity(entityID: EntityID) -> WorldState.Entity {
    var state = EntityState(id: entityID)
    state.transform.position = SimVec3(x: Float(entityID.rawValue), y: 0, z: 0)
    state.flags = [.isDynamic, .isVisible, .isAuthoritative]
    state.controllingPlayer = PlayerID(rawValue: UInt32(entityID.rawValue))
    state.collision = .init(offset: .zero, halfExtents: SimVec3(x: 0.5, y: 0.5, z: 0.5))
    state.attributes.upsertValue(
        EntityState.AttributeValue(current: 90, minimum: 0, maximum: 100, regenPerSecond: 2),
        for: "health"
    )
    return WorldState.Entity(state: state)
}
