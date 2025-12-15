import NumenCore
import Testing
@testable import NumenSimulation

@Test func integratesVelocityUsingFixedStep() async throws {
    let inputParameters = InputApplication.Parameters(movementAcceleration: 0, maxSpeed: 1, velocityDamping: 0)
    var world = WorldState(parameters: .init(fixedTimeStep: SimTime.seconds(1), input: inputParameters))

    let entityID: EntityID = 1
    let entity = spawnDynamicEntity(
        id: entityID,
        position: .zero,
        velocity: .zero,
        acceleration: SimVec3(x: 5, y: 0, z: 0)
    )
    world.upsert(entity: entity)

    var system = MovementSystem()
    system.step(world: &world)

    let updated = try #require(world.entity(withID: entityID)?.entityState)
    #expect(abs(updated.kinematics.linearVelocity.x - 1) < tolerance)
    #expect(abs(updated.transform.position.x - 1) < tolerance)
    #expect(updated.kinematics.linearAcceleration == .zero)
}

@Test func headOnCollisionResolvesSymmetrically() async throws {
    var worldA = makeHeadOnScenario()
    var worldB = worldA

    var systemA = MovementSystem()
    var systemB = MovementSystem()
    systemA.step(world: &worldA)
    systemB.step(world: &worldB)

    let left = try #require(worldA.entity(withID: 1)?.entityState)
    let right = try #require(worldA.entity(withID: 2)?.entityState)

    #expect(abs(left.transform.position.x + 0.5) < tolerance)
    #expect(abs(right.transform.position.x - 0.5) < tolerance)
    #expect(abs(left.kinematics.linearVelocity.x) < tolerance)
    #expect(abs(right.kinematics.linearVelocity.x) < tolerance)
    #expect(worldA == worldB)
}

@Test func coincidentCentersResolveDeterministically() async throws {
    var world = WorldState(parameters: .init(fixedTimeStep: SimTime.seconds(1)))
    world.upsert(entity: spawnDynamicEntity(id: 1, position: .zero, velocity: .zero))
    world.upsert(entity: spawnDynamicEntity(id: 2, position: .zero, velocity: .zero))

    var system = MovementSystem()
    system.step(world: &world)

    let first = try #require(world.entity(withID: 1)?.entityState)
    let second = try #require(world.entity(withID: 2)?.entityState)

    #expect(first.transform.position.x < 0)
    #expect(second.transform.position.x > 0)
    #expect(abs(first.transform.position.z) < tolerance)
    #expect(abs(second.transform.position.z) < tolerance)
    #expect(abs(first.transform.position.x + second.transform.position.x) < tolerance)
}

@Test func diagonalOverlapsResolveAlongSmallestAxis() async throws {
    var world = WorldState(parameters: .init(fixedTimeStep: SimTime.seconds(1)))
    world.upsert(entity: spawnDynamicEntity(id: 1, position: .zero, velocity: .zero))
    world.upsert(entity: spawnDynamicEntity(id: 2, position: SimVec3(x: 0.05, y: 0, z: 0.45), velocity: .zero))

    var system = MovementSystem()
    system.step(world: &world)

    let first = try #require(world.entity(withID: 1)?.entityState)
    let second = try #require(world.entity(withID: 2)?.entityState)

    let deltaX = abs((second.transform.position.x - first.transform.position.x) - 0.05)
    #expect(deltaX < 0.15)
    #expect(first.transform.position.z < 0)
    #expect(second.transform.position.z > 0)
    let zSeparation = abs(second.transform.position.z - first.transform.position.z)
    #expect(zSeparation > abs(second.transform.position.x - first.transform.position.x))
}

@Test func offsetCollisionShapesRespectOffsets() async throws {
    var world = WorldState(parameters: .init(fixedTimeStep: SimTime.seconds(1)))
    let offsetCollision = EntityState.Collision(offset: SimVec3(x: 0, y: 0, z: 0.5), halfExtents: SimVec3(x: 0.4, y: 0.4, z: 0.4))
    world.upsert(entity: spawnDynamicEntity(id: 1, position: .zero, velocity: .zero, collision: offsetCollision))
    world.upsert(entity: spawnDynamicEntity(id: 2, position: SimVec3(x: 0, y: 0, z: 0.7), velocity: .zero))

    var system = MovementSystem()
    system.step(world: &world)

    let first = try #require(world.entity(withID: 1)?.entityState)
    let second = try #require(world.entity(withID: 2)?.entityState)

    #expect(first.transform.position.z < 0)
    #expect(second.transform.position.z > 0.7)
    let separation = second.transform.position.z - first.transform.position.z
    #expect(separation > 1)
}

@Test func chainedEntitiesResolveTransitively() async throws {
    var world = WorldState(parameters: .init(fixedTimeStep: SimTime.seconds(1), gravity: .zero))
    world.upsert(entity: spawnDynamicEntity(id: 1, position: SimVec3(x: -0.75, y: 0, z: 0), velocity: SimVec3(x: 1, y: 0, z: 0)))
    world.upsert(entity: spawnDynamicEntity(id: 2, position: .zero, velocity: .zero))
    world.upsert(entity: spawnDynamicEntity(id: 3, position: SimVec3(x: 0.75, y: 0, z: 0), velocity: SimVec3(x: -1, y: 0, z: 0)))

    var system = MovementSystem(maxCollisionResolutionPasses: 8)
    system.step(world: &world)

    let entities = [1, 2, 3].compactMap { world.entity(withID: EntityID(rawValue: UInt64($0)))?.entityState }
    #expect(entities.count == 3)

    let sortedPositions = entities.map { $0.transform.position.x }.sorted()
    #expect((sortedPositions[1] - sortedPositions[0]) > 0.9)
    #expect((sortedPositions[2] - sortedPositions[1]) > 0.9)
    for entity in entities {
        #expect(entity.kinematics.linearVelocity.length < tolerance)
    }
}

@Test func stackedEntitiesResolveVertically() async throws {
    var worldA = makeStackedScenario()
    var worldB = worldA

    var systemA = MovementSystem()
    var systemB = MovementSystem()
    systemA.step(world: &worldA)
    systemB.step(world: &worldB)

    let bottom = try #require(worldA.entity(withID: 1)?.entityState)
    let top = try #require(worldA.entity(withID: 2)?.entityState)

    let separation = top.transform.position.y - bottom.transform.position.y
    #expect(abs(separation - 1.0) < tolerance)
    #expect(abs(top.kinematics.linearVelocity.y) < tolerance)
    #expect(abs(bottom.kinematics.linearVelocity.y) < tolerance)
    #expect(worldA == worldB)
}

@Test func entitiesRespectWorldBounds() async throws {
    var world = WorldState(parameters: .init(fixedTimeStep: SimTime.seconds(1), gravity: .zero))
    world.collisionSpace.worldBounds = AxisAlignedBounds(center: .zero, halfExtents: SimVec3(x: 2, y: 2, z: 2))

    let entityID: EntityID = 9
    world.upsert(
        entity: spawnDynamicEntity(
            id: entityID,
            position: SimVec3(x: 1.5, y: 0, z: 0),
            velocity: SimVec3(x: 2, y: 0, z: 0)
        )
    )

    var system = MovementSystem()
    system.step(world: &world)

    let updated = try #require(world.entity(withID: entityID)?.entityState)
    #expect(abs(updated.transform.position.x - 1.5) < tolerance)
    #expect(abs(updated.kinematics.linearVelocity.x) < tolerance)
}

@Test func worldBoundsClampNegativeEdge() async throws {
    var world = WorldState(parameters: .init(fixedTimeStep: SimTime.seconds(1), gravity: .zero))
    world.collisionSpace.worldBounds = AxisAlignedBounds(center: .zero, halfExtents: SimVec3(x: 2, y: 2, z: 2))

    let entityID: EntityID = 10
    world.upsert(
        entity: spawnDynamicEntity(
            id: entityID,
            position: SimVec3(x: -1.5, y: 0, z: 0),
            velocity: SimVec3(x: -3, y: 0, z: 0)
        )
    )

    var system = MovementSystem()
    system.step(world: &world)

    let updated = try #require(world.entity(withID: entityID)?.entityState)
    #expect(abs(updated.transform.position.x + 1.5) < tolerance)
    #expect(abs(updated.kinematics.linearVelocity.x) < tolerance)
}

@Test func worldBoundsAllowExactEdgeResting() async throws {
    var world = WorldState(parameters: .init(fixedTimeStep: SimTime.seconds(1), gravity: .zero))
    world.collisionSpace.worldBounds = AxisAlignedBounds(center: .zero, halfExtents: SimVec3(x: 2, y: 2, z: 2))

    let entityID: EntityID = 12
    world.upsert(
        entity: spawnDynamicEntity(
            id: entityID,
            position: SimVec3(x: -1.5, y: 0, z: 0),
            velocity: .zero
        )
    )

    var system = MovementSystem()
    system.step(world: &world)

    let updated = try #require(world.entity(withID: entityID)?.entityState)
    #expect(abs(updated.transform.position.x + 1.5) < tolerance)
}

@Test func worldBoundsClampCorners() async throws {
    var world = WorldState(parameters: .init(fixedTimeStep: SimTime.seconds(1), gravity: .zero))
    world.collisionSpace.worldBounds = AxisAlignedBounds(center: .zero, halfExtents: SimVec3(x: 2, y: 2, z: 2))

    let entityID: EntityID = 14
    world.upsert(
        entity: spawnDynamicEntity(
            id: entityID,
            position: SimVec3(x: 2.5, y: 0, z: -2.5),
            velocity: SimVec3(x: 1, y: 0, z: -1)
        )
    )

    var system = MovementSystem()
    system.step(world: &world)

    let updated = try #require(world.entity(withID: entityID)?.entityState)
    #expect(abs(updated.transform.position.x - 1.5) < tolerance)
    #expect(abs(updated.transform.position.z + 1.5) < tolerance)
    #expect(abs(updated.kinematics.linearVelocity.x) < tolerance)
    #expect(abs(updated.kinematics.linearVelocity.z) < tolerance)
}

@Test func staticSolidsResolveOverlaps() async throws {
    var world = WorldState(parameters: .init(fixedTimeStep: SimTime.seconds(1), gravity: .zero))
    world.collisionSpace.addStaticSolid(AxisAlignedBounds(center: .zero, halfExtents: SimVec3(x: 0.5, y: 0.5, z: 0.5)))

    let entityID: EntityID = 11
    world.upsert(
        entity: spawnDynamicEntity(
            id: entityID,
            position: SimVec3(x: -1, y: 0, z: 0),
            velocity: SimVec3(x: 1.3, y: 0, z: 0)
        )
    )

    var system = MovementSystem()
    system.step(world: &world)

    let updated = try #require(world.entity(withID: entityID)?.entityState)
    #expect(abs(updated.transform.position.x - 1.0) < tolerance)
    #expect(abs(updated.kinematics.linearVelocity.x) < tolerance)
}

@Test func staticSolidsResolveSequentialOverlaps() async throws {
    var world = WorldState(parameters: .init(fixedTimeStep: SimTime.seconds(1), gravity: .zero))
    world.collisionSpace.addStaticSolid(AxisAlignedBounds(center: SimVec3(x: 0, y: 0, z: 0), halfExtents: SimVec3(x: 0.3, y: 0.5, z: 0.5)))
    world.collisionSpace.addStaticSolid(AxisAlignedBounds(center: SimVec3(x: 0.5, y: 0, z: 0), halfExtents: SimVec3(x: 0.3, y: 0.5, z: 0.5)))

    let entityID: EntityID = 15
    world.upsert(
        entity: spawnDynamicEntity(
            id: entityID,
            position: SimVec3(x: 0, y: 0, z: 0),
            velocity: .zero,
            halfExtents: SimVec3(x: 0.2, y: 0.5, z: 0.5)
        )
    )

    var system = MovementSystem()
    system.step(world: &world)

    let updated = try #require(world.entity(withID: entityID)?.entityState)
    #expect(updated.transform.position.x > 0.6)
    #expect(abs(updated.kinematics.linearVelocity.x) < tolerance)
}

@Test func tallStackResolvesAllOverlaps() async throws {
    var world = WorldState(parameters: .init(fixedTimeStep: SimTime.seconds(1)))
    for index in 0..<5 {
        let position = SimVec3(x: 0, y: Float(index) * 0.8, z: 0)
        let velocity = index == 0 ? SimVec3.zero : SimVec3(x: 0, y: -0.5, z: 0)
        world.upsert(entity: spawnDynamicEntity(id: EntityID(rawValue: UInt64(index + 20)), position: position, velocity: velocity))
    }

    var system = MovementSystem(maxCollisionResolutionPasses: 10)
    system.step(world: &world)

    let positions = world.orderedEntities.sorted { $0.entityState.transform.position.y < $1.entityState.transform.position.y }
        .map { $0.entityState.transform.position.y }

    for (lower, upper) in zip(positions, positions.dropFirst()) {
        #expect((upper - lower) >= 0.99)
    }

    for entity in world.orderedEntities {
        #expect(entity.entityState.kinematics.linearVelocity.length < tolerance)
    }
}

@Test func repeatedCommandsAccumulateDeterministically() async throws {
    let inputParameters = InputApplication.Parameters(movementAcceleration: 1, maxSpeed: 999, velocityDamping: 0, lookSensitivity: 0)
    var world = WorldState(parameters: .init(fixedTimeStep: SimTime.seconds(1), input: inputParameters))
    let entityID: EntityID = 42
    var entity = spawnDynamicEntity(id: entityID, position: .zero, velocity: .zero)
    entity.entityState.controllingPlayer = 7
    world.upsert(entity: entity)

    var system = MovementSystem()
    for _ in 0..<8 {
        let command = PlayerCommand(playerID: 7, tick: world.tick, issuedAt: .zero, movement: .init(x: 0, y: 1))
        InputApplication.apply(command, to: &world)
        system.step(world: &world)
        world.advanceTick()
    }

    let updated = try #require(world.entity(withID: entityID)?.entityState)
    let expectedPosition: Float = Float(8 * 9) / 2 // n(n+1)/2 with n = 8
    #expect(abs(updated.transform.position.z - expectedPosition) < tolerance)
    #expect(abs(updated.kinematics.linearVelocity.z - 8) < tolerance)
}

@Test func perEntityMaxSpeedOverridesAreRespected() async throws {
    var world = WorldState(parameters: .init(fixedTimeStep: SimTime.seconds(1), input: .init(movementAcceleration: 10, maxSpeed: 10, velocityDamping: 0, lookSensitivity: 0)))
    var entity = spawnDynamicEntity(id: 77, position: .zero, velocity: .zero)
    entity.entityState.kinematics.linearAcceleration = SimVec3(x: 0, y: 0, z: 10)
    entity.entityState.kinematics.maxSpeedOverride = 1.5
    world.upsert(entity: entity)

    var system = MovementSystem()
    system.step(world: &world)

    let updated = try #require(world.entity(withID: 77)?.entityState)
    #expect(abs(updated.kinematics.linearVelocity.z - 1.5) < tolerance)
    #expect(abs(updated.transform.position.z - 1.5) < tolerance)
}

// MARK: - Gravity Tests

@Test func gravityAppliesDownwardVelocity() async throws {
    let gravity = SimVec3(x: 0, y: -10, z: 0)
    var world = WorldState(parameters: .init(fixedTimeStep: SimTime.seconds(1), gravity: gravity))

    let entityID: EntityID = 100
    world.upsert(entity: spawnDynamicEntity(id: entityID, position: SimVec3(x: 0, y: 10, z: 0), velocity: .zero))

    var system = MovementSystem()
    system.step(world: &world)

    let updated = try #require(world.entity(withID: entityID)?.entityState)
    // After 1 second at -10 m/s^2 gravity: velocity = -10, position change = -10
    #expect(abs(updated.kinematics.linearVelocity.y - (-10)) < tolerance)
    #expect(abs(updated.transform.position.y - 0) < tolerance) // 10 - 10 = 0
}

@Test func gravityScaleZeroFloatsEntity() async throws {
    let gravity = SimVec3(x: 0, y: -10, z: 0)
    var world = WorldState(parameters: .init(fixedTimeStep: SimTime.seconds(1), gravity: gravity))

    let entityID: EntityID = 101
    var entity = spawnDynamicEntity(id: entityID, position: SimVec3(x: 0, y: 5, z: 0), velocity: .zero)
    // Set gravityScale to 0 via attribute
    entity.entityState.attributes.upsertValue(
        EntityState.AttributeValue(current: 0, minimum: -100, maximum: 100),
        for: EntityState.AttributeKey(rawValue: "physics.gravityScale")
    )
    world.upsert(entity: entity)

    var system = MovementSystem()
    system.step(world: &world)

    let updated = try #require(world.entity(withID: entityID)?.entityState)
    // With gravityScale 0, entity should stay at its position
    #expect(abs(updated.kinematics.linearVelocity.y) < tolerance)
    #expect(abs(updated.transform.position.y - 5) < tolerance)
}

@Test func negativeGravityScaleCausesAntiGravity() async throws {
    let gravity = SimVec3(x: 0, y: -10, z: 0)
    var world = WorldState(parameters: .init(fixedTimeStep: SimTime.seconds(1), gravity: gravity))

    let entityID: EntityID = 102
    var entity = spawnDynamicEntity(id: entityID, position: SimVec3(x: 0, y: 0, z: 0), velocity: .zero)
    // Set gravityScale to -1 via attribute (anti-gravity)
    entity.entityState.attributes.upsertValue(
        EntityState.AttributeValue(current: -1, minimum: -100, maximum: 100),
        for: EntityState.AttributeKey(rawValue: "physics.gravityScale")
    )
    world.upsert(entity: entity)

    var system = MovementSystem()
    system.step(world: &world)

    let updated = try #require(world.entity(withID: entityID)?.entityState)
    // With gravityScale -1, entity should move upward (opposite of gravity)
    #expect(abs(updated.kinematics.linearVelocity.y - 10) < tolerance)
    #expect(abs(updated.transform.position.y - 10) < tolerance)
}

@Test func gravityScaleHalfReducesGravity() async throws {
    let gravity = SimVec3(x: 0, y: -10, z: 0)
    var world = WorldState(parameters: .init(fixedTimeStep: SimTime.seconds(1), gravity: gravity))

    let entityID: EntityID = 103
    var entity = spawnDynamicEntity(id: entityID, position: SimVec3(x: 0, y: 10, z: 0), velocity: .zero)
    // Set gravityScale to 0.5 via attribute
    entity.entityState.attributes.upsertValue(
        EntityState.AttributeValue(current: 0.5, minimum: -100, maximum: 100),
        for: EntityState.AttributeKey(rawValue: "physics.gravityScale")
    )
    world.upsert(entity: entity)

    var system = MovementSystem()
    system.step(world: &world)

    let updated = try #require(world.entity(withID: entityID)?.entityState)
    // With gravityScale 0.5, effective gravity is -5 m/s^2
    #expect(abs(updated.kinematics.linearVelocity.y - (-5)) < tolerance)
    #expect(abs(updated.transform.position.y - 5) < tolerance) // 10 - 5 = 5
}

@Test func customGravityDirectionWorks() async throws {
    // Horizontal gravity (like a strong wind or rotating station)
    let gravity = SimVec3(x: 5, y: 0, z: 0)
    var world = WorldState(parameters: .init(fixedTimeStep: SimTime.seconds(1), gravity: gravity))

    let entityID: EntityID = 104
    world.upsert(entity: spawnDynamicEntity(id: entityID, position: .zero, velocity: .zero))

    var system = MovementSystem()
    system.step(world: &world)

    let updated = try #require(world.entity(withID: entityID)?.entityState)
    // Entity should accelerate in the +X direction
    #expect(abs(updated.kinematics.linearVelocity.x - 5) < tolerance)
    #expect(abs(updated.transform.position.x - 5) < tolerance)
    // Y and Z should be unaffected
    #expect(abs(updated.kinematics.linearVelocity.y) < tolerance)
    #expect(abs(updated.kinematics.linearVelocity.z) < tolerance)
}

@Test func zeroGravityEnvironmentNoFalling() async throws {
    var world = WorldState(parameters: .init(fixedTimeStep: SimTime.seconds(1), gravity: .zero))

    let entityID: EntityID = 105
    world.upsert(entity: spawnDynamicEntity(id: entityID, position: SimVec3(x: 0, y: 5, z: 0), velocity: .zero))

    var system = MovementSystem()
    system.step(world: &world)

    let updated = try #require(world.entity(withID: entityID)?.entityState)
    // With zero gravity, entity should stay in place
    #expect(abs(updated.kinematics.linearVelocity.y) < tolerance)
    #expect(abs(updated.transform.position.y - 5) < tolerance)
}

@Test func gravityIsDeterministicAcrossRuns() async throws {
    let gravity = SimVec3(x: 0, y: -9.81, z: 0)

    var worldA = WorldState(parameters: .init(fixedTimeStep: SimTime.seconds(0.016), gravity: gravity))
    var worldB = WorldState(parameters: .init(fixedTimeStep: SimTime.seconds(0.016), gravity: gravity))

    let entityID: EntityID = 106
    worldA.upsert(entity: spawnDynamicEntity(id: entityID, position: SimVec3(x: 0, y: 10, z: 0), velocity: .zero))
    worldB.upsert(entity: spawnDynamicEntity(id: entityID, position: SimVec3(x: 0, y: 10, z: 0), velocity: .zero))

    var systemA = MovementSystem()
    var systemB = MovementSystem()

    // Run multiple ticks
    for _ in 0..<60 {
        systemA.step(world: &worldA)
        systemB.step(world: &worldB)
        worldA.advanceTick()
        worldB.advanceTick()
    }

    let updatedA = try #require(worldA.entity(withID: entityID)?.entityState)
    let updatedB = try #require(worldB.entity(withID: entityID)?.entityState)

    #expect(updatedA == updatedB)
}

// MARK: - Restitution Tests

@Test func zeroRestitutionStopsOnImpact() async throws {
    var world = WorldState(parameters: .init(fixedTimeStep: SimTime.seconds(0.1), gravity: .zero))
    // Set world bounds with default restitution (0.5)
    world.collisionSpace.setWorldBounds(
        AxisAlignedBounds(center: .zero, halfExtents: SimVec3(x: 10, y: 10, z: 10)),
        restitution: 0.5
    )

    let entityID: EntityID = 200
    // Entity with zero restitution moving toward wall
    var entity = spawnDynamicEntity(
        id: entityID,
        position: SimVec3(x: 9, y: 0, z: 0),
        velocity: SimVec3(x: 20, y: 0, z: 0)
    )
    entity.entityState.attributes.upsertValue(
        EntityState.AttributeValue(current: 0, minimum: 0, maximum: 10),
        for: EntityState.AttributeKey(rawValue: "physics.restitution")
    )
    world.upsert(entity: entity)

    var system = MovementSystem()
    system.step(world: &world)

    let updated = try #require(world.entity(withID: entityID)?.entityState)
    // Combined restitution = sqrt(0 * 0.5) = 0, so velocity should be 0
    #expect(abs(updated.kinematics.linearVelocity.x) < tolerance)
}

@Test func perfectRestitutionPreservesSpeed() async throws {
    // Use input parameters with high maxSpeed to avoid velocity clamping
    let inputParams = InputApplication.Parameters(movementAcceleration: 0, maxSpeed: 100, velocityDamping: 0)
    var world = WorldState(parameters: .init(fixedTimeStep: SimTime.seconds(0.1), input: inputParams, gravity: .zero))
    world.collisionSpace.setWorldBounds(
        AxisAlignedBounds(center: .zero, halfExtents: SimVec3(x: 10, y: 10, z: 10)),
        restitution: 1.0
    )

    let entityID: EntityID = 201
    let initialVelocity = SimVec3(x: 20, y: 0, z: 0)
    var entity = spawnDynamicEntity(
        id: entityID,
        position: SimVec3(x: 9, y: 0, z: 0),
        velocity: initialVelocity
    )
    entity.entityState.attributes.upsertValue(
        EntityState.AttributeValue(current: 1.0, minimum: 0, maximum: 10),
        for: EntityState.AttributeKey(rawValue: "physics.restitution")
    )
    world.upsert(entity: entity)

    var system = MovementSystem()
    system.step(world: &world)

    let updated = try #require(world.entity(withID: entityID)?.entityState)
    // Combined restitution = sqrt(1 * 1) = 1, velocity should reverse with same magnitude
    // After hitting wall, velocity should be reflected
    #expect(updated.kinematics.linearVelocity.x < 0)
    #expect(abs(abs(updated.kinematics.linearVelocity.x) - abs(initialVelocity.x)) < tolerance)
}

@Test func combinedRestitutionUsesGeometricMean() async throws {
    var world = WorldState(parameters: .init(fixedTimeStep: SimTime.seconds(0.1), gravity: .zero))
    // Static solid with restitution 0.5 - solid left edge at 4.5
    world.collisionSpace.addStaticSolid(
        AxisAlignedBounds(center: SimVec3(x: 5, y: 0, z: 0), halfExtents: SimVec3(x: 0.5, y: 2, z: 2)),
        restitution: 0.5
    )

    let entityID: EntityID = 202
    let initialSpeed: Float = 10.0
    // Entity with restitution 0.5, starting closer to ensure penetration
    // Entity at x=4, after 0.1s with v=10 -> x=5 (center overlaps solid)
    var entity = spawnDynamicEntity(
        id: entityID,
        position: SimVec3(x: 4, y: 0, z: 0),
        velocity: SimVec3(x: initialSpeed, y: 0, z: 0)
    )
    entity.entityState.attributes.upsertValue(
        EntityState.AttributeValue(current: 0.5, minimum: 0, maximum: 10),
        for: EntityState.AttributeKey(rawValue: "physics.restitution")
    )
    world.upsert(entity: entity)

    var system = MovementSystem()
    system.step(world: &world)

    let updated = try #require(world.entity(withID: entityID)?.entityState)
    // Combined restitution = sqrt(0.5 * 0.5) = 0.5
    // Reflected velocity = -initial * combined = -10 * 0.5 = -5
    #expect(updated.kinematics.linearVelocity.x < 0)
    #expect(abs(abs(updated.kinematics.linearVelocity.x) - initialSpeed * 0.5) < tolerance)
}

@Test func superBouncyRestitutionAddsEnergy() async throws {
    var world = WorldState(parameters: .init(fixedTimeStep: SimTime.seconds(0.1), gravity: .zero))
    world.collisionSpace.setWorldBounds(
        AxisAlignedBounds(center: .zero, halfExtents: SimVec3(x: 10, y: 10, z: 10)),
        restitution: 1.5  // Super bouncy wall
    )

    let entityID: EntityID = 203
    let initialSpeed: Float = 10.0
    var entity = spawnDynamicEntity(
        id: entityID,
        position: SimVec3(x: 9, y: 0, z: 0),
        velocity: SimVec3(x: initialSpeed, y: 0, z: 0)
    )
    entity.entityState.attributes.upsertValue(
        EntityState.AttributeValue(current: 1.5, minimum: 0, maximum: 10),
        for: EntityState.AttributeKey(rawValue: "physics.restitution")
    )
    world.upsert(entity: entity)

    var system = MovementSystem()
    system.step(world: &world)

    let updated = try #require(world.entity(withID: entityID)?.entityState)
    // Combined restitution = sqrt(1.5 * 1.5) = 1.5, so velocity > initial
    #expect(abs(updated.kinematics.linearVelocity.x) > initialSpeed)
}

@Test func dynamicEntityCollisionUsesRestitution() async throws {
    var world = WorldState(parameters: .init(fixedTimeStep: SimTime.seconds(0.1), gravity: .zero))

    // Two entities with different restitution values colliding
    var entity1 = spawnDynamicEntity(
        id: 204,
        position: SimVec3(x: -1, y: 0, z: 0),
        velocity: SimVec3(x: 10, y: 0, z: 0)
    )
    entity1.entityState.attributes.upsertValue(
        EntityState.AttributeValue(current: 0.8, minimum: 0, maximum: 10),
        for: EntityState.AttributeKey(rawValue: "physics.restitution")
    )
    world.upsert(entity: entity1)

    var entity2 = spawnDynamicEntity(
        id: 205,
        position: SimVec3(x: 1, y: 0, z: 0),
        velocity: SimVec3(x: -10, y: 0, z: 0)
    )
    entity2.entityState.attributes.upsertValue(
        EntityState.AttributeValue(current: 0.8, minimum: 0, maximum: 10),
        for: EntityState.AttributeKey(rawValue: "physics.restitution")
    )
    world.upsert(entity: entity2)

    var system = MovementSystem()
    system.step(world: &world)

    let updated1 = try #require(world.entity(withID: 204)?.entityState)
    let updated2 = try #require(world.entity(withID: 205)?.entityState)

    // After collision, entities should bounce apart
    // Combined restitution = sqrt(0.8 * 0.8) = 0.8
    #expect(updated1.kinematics.linearVelocity.x < 0)  // Bounced back
    #expect(updated2.kinematics.linearVelocity.x > 0)  // Bounced back
}

@Test func restitutionBouncesAreDeterministic() async throws {
    func runSimulation() -> EntityState {
        var world = WorldState(parameters: .init(fixedTimeStep: SimTime.seconds(0.016), gravity: SimVec3(x: 0, y: -10, z: 0)))
        world.collisionSpace.setWorldBounds(
            AxisAlignedBounds(center: .zero, halfExtents: SimVec3(x: 10, y: 10, z: 10)),
            restitution: 0.8
        )

        var entity = spawnDynamicEntity(
            id: 206,
            position: SimVec3(x: 0, y: 5, z: 0),
            velocity: .zero
        )
        entity.entityState.attributes.upsertValue(
            EntityState.AttributeValue(current: 0.9, minimum: 0, maximum: 10),
            for: EntityState.AttributeKey(rawValue: "physics.restitution")
        )
        world.upsert(entity: entity)

        var system = MovementSystem()
        // Simulate 5 seconds (many bounces)
        for _ in 0..<(5 * 60) {
            system.step(world: &world)
            world.advanceTick()
        }

        return world.entity(withID: 206)!.entityState
    }

    let result1 = runSimulation()
    let result2 = runSimulation()

    #expect(result1 == result2)
}

@Test func wallBouncePreservesTangentialVelocity() async throws {
    var world = WorldState(parameters: .init(fixedTimeStep: SimTime.seconds(0.1), gravity: .zero))
    world.collisionSpace.setWorldBounds(
        AxisAlignedBounds(center: .zero, halfExtents: SimVec3(x: 10, y: 10, z: 10)),
        restitution: 1.0,
        friction: 0.0  // No friction to preserve tangential velocity
    )

    let entityID: EntityID = 207
    // Entity moving diagonally toward wall
    var entity = spawnDynamicEntity(
        id: entityID,
        position: SimVec3(x: 9, y: 0, z: 0),
        velocity: SimVec3(x: 20, y: 5, z: 0)  // Moving right and up
    )
    entity.entityState.attributes.upsertValue(
        EntityState.AttributeValue(current: 1.0, minimum: 0, maximum: 10),
        for: EntityState.AttributeKey(rawValue: "physics.restitution")
    )
    entity.entityState.attributes.upsertValue(
        EntityState.AttributeValue(current: 0.0, minimum: 0, maximum: 1),
        for: EntityState.AttributeKey(rawValue: "physics.friction")
    )
    world.upsert(entity: entity)

    var system = MovementSystem()
    system.step(world: &world)

    let updated = try #require(world.entity(withID: entityID)?.entityState)
    // X velocity should be reversed (wall is perpendicular to X)
    #expect(updated.kinematics.linearVelocity.x < 0)
    // Y velocity should be preserved (tangential to collision)
    #expect(abs(updated.kinematics.linearVelocity.y - 5) < tolerance)
}

// MARK: - Friction Tests

@Test func zeroFrictionPreservesTangentialVelocity() async throws {
    var world = WorldState(parameters: .init(fixedTimeStep: SimTime.seconds(0.1), gravity: .zero))
    world.collisionSpace.addStaticSolid(
        AxisAlignedBounds(center: SimVec3(x: 0, y: -1, z: 0), halfExtents: SimVec3(x: 5, y: 0.5, z: 5)),
        restitution: 0.0,
        friction: 0.0  // Ice surface
    )

    let entityID: EntityID = 300
    // Entity sliding on floor with horizontal velocity (starts close to solid)
    var entity = spawnDynamicEntity(
        id: entityID,
        position: SimVec3(x: 0, y: 0, z: 0),  // Bottom at -0.5, on top of solid
        velocity: SimVec3(x: 10, y: -5, z: 0)  // Moving right and falling
    )
    entity.entityState.attributes.upsertValue(
        EntityState.AttributeValue(current: 0.0, minimum: 0, maximum: 1),
        for: EntityState.AttributeKey(rawValue: "physics.friction")
    )
    world.upsert(entity: entity)

    var system = MovementSystem()
    system.step(world: &world)

    let updated = try #require(world.entity(withID: entityID)?.entityState)
    // Y velocity zeroed (normal component, zero restitution)
    #expect(abs(updated.kinematics.linearVelocity.y) < tolerance)
    // X velocity preserved (tangential, zero friction)
    #expect(abs(updated.kinematics.linearVelocity.x - 10) < tolerance)
}

@Test func fullFrictionStopsTangentialVelocity() async throws {
    var world = WorldState(parameters: .init(fixedTimeStep: SimTime.seconds(0.1), gravity: .zero))
    world.collisionSpace.addStaticSolid(
        AxisAlignedBounds(center: SimVec3(x: 0, y: -1, z: 0), halfExtents: SimVec3(x: 5, y: 0.5, z: 5)),
        restitution: 0.0,
        friction: 1.0  // Maximum friction
    )

    let entityID: EntityID = 301
    // Entity sliding on floor with horizontal velocity (starts close to solid)
    var entity = spawnDynamicEntity(
        id: entityID,
        position: SimVec3(x: 0, y: 0, z: 0),  // Bottom at -0.5, on top of solid
        velocity: SimVec3(x: 10, y: -5, z: 0)
    )
    entity.entityState.attributes.upsertValue(
        EntityState.AttributeValue(current: 1.0, minimum: 0, maximum: 1),
        for: EntityState.AttributeKey(rawValue: "physics.friction")
    )
    world.upsert(entity: entity)

    var system = MovementSystem()
    system.step(world: &world)

    let updated = try #require(world.entity(withID: entityID)?.entityState)
    // Both components should be stopped
    #expect(abs(updated.kinematics.linearVelocity.y) < tolerance)
    #expect(abs(updated.kinematics.linearVelocity.x) < tolerance)
}

@Test func combinedFrictionUsesGeometricMean() async throws {
    var world = WorldState(parameters: .init(fixedTimeStep: SimTime.seconds(0.1), gravity: .zero))
    // Floor with friction 0.5
    world.collisionSpace.addStaticSolid(
        AxisAlignedBounds(center: SimVec3(x: 0, y: -1, z: 0), halfExtents: SimVec3(x: 5, y: 0.5, z: 5)),
        restitution: 0.0,
        friction: 0.5
    )

    let entityID: EntityID = 302
    // Entity with friction 0.5 → combined = sqrt(0.5 * 0.5) = 0.5
    var entity = spawnDynamicEntity(
        id: entityID,
        position: SimVec3(x: 0, y: 0, z: 0),  // Bottom at -0.5, on top of solid
        velocity: SimVec3(x: 10, y: -5, z: 0)
    )
    entity.entityState.attributes.upsertValue(
        EntityState.AttributeValue(current: 0.5, minimum: 0, maximum: 1),
        for: EntityState.AttributeKey(rawValue: "physics.friction")
    )
    world.upsert(entity: entity)

    var system = MovementSystem()
    system.step(world: &world)

    let updated = try #require(world.entity(withID: entityID)?.entityState)
    // v_tangent_new = v_tangent * (1 - friction) = 10 * 0.5 = 5
    #expect(abs(updated.kinematics.linearVelocity.x - 5) < tolerance)
}

@Test func frictionAndRestitutionWorkTogether() async throws {
    var world = WorldState(parameters: .init(fixedTimeStep: SimTime.seconds(0.1), gravity: .zero))
    // Floor with restitution 1.0 and friction 0.5
    world.collisionSpace.addStaticSolid(
        AxisAlignedBounds(center: SimVec3(x: 0, y: -1, z: 0), halfExtents: SimVec3(x: 5, y: 0.5, z: 5)),
        restitution: 1.0,  // Perfect bounce
        friction: 0.5
    )

    let entityID: EntityID = 303
    // Entity at y=0.1 so it penetrates floor after moving down
    var entity = spawnDynamicEntity(
        id: entityID,
        position: SimVec3(x: 0, y: 0.1, z: 0),
        velocity: SimVec3(x: 10, y: -10, z: 0)  // Moving right and down
    )
    entity.entityState.attributes.upsertValue(
        EntityState.AttributeValue(current: 1.0, minimum: 0, maximum: 10),
        for: EntityState.AttributeKey(rawValue: "physics.restitution")
    )
    entity.entityState.attributes.upsertValue(
        EntityState.AttributeValue(current: 0.5, minimum: 0, maximum: 1),
        for: EntityState.AttributeKey(rawValue: "physics.friction")
    )
    world.upsert(entity: entity)

    var system = MovementSystem()
    system.step(world: &world)

    let updated = try #require(world.entity(withID: entityID)?.entityState)
    // Y velocity should bounce back (restitution 1.0)
    #expect(updated.kinematics.linearVelocity.y > 0)
    // X velocity should be halved by friction (combined friction = 0.5)
    #expect(abs(updated.kinematics.linearVelocity.x - 5) < tolerance)
}

@Test func wallFrictionSlowsVerticalSlide() async throws {
    var world = WorldState(parameters: .init(fixedTimeStep: SimTime.seconds(0.1), gravity: .zero))
    world.collisionSpace.setWorldBounds(
        AxisAlignedBounds(center: .zero, halfExtents: SimVec3(x: 10, y: 10, z: 10)),
        restitution: 0.0,
        friction: 0.5  // Wall friction
    )

    let entityID: EntityID = 304
    var entity = spawnDynamicEntity(
        id: entityID,
        position: SimVec3(x: 9, y: 0, z: 0),
        velocity: SimVec3(x: 20, y: 10, z: 0)  // Moving into wall + sliding up
    )
    entity.entityState.attributes.upsertValue(
        EntityState.AttributeValue(current: 0.5, minimum: 0, maximum: 1),
        for: EntityState.AttributeKey(rawValue: "physics.friction")
    )
    world.upsert(entity: entity)

    var system = MovementSystem()
    system.step(world: &world)

    let updated = try #require(world.entity(withID: entityID)?.entityState)
    // X velocity should be stopped (zero restitution)
    #expect(abs(updated.kinematics.linearVelocity.x) < tolerance)
    // Y velocity should be halved (friction 0.5): 10 * 0.5 = 5
    #expect(abs(updated.kinematics.linearVelocity.y - 5) < tolerance)
}

@Test func dynamicEntityCollisionUsesFriction() async throws {
    var world = WorldState(parameters: .init(fixedTimeStep: SimTime.seconds(0.1), gravity: .zero))

    let entity1ID: EntityID = 305
    let entity2ID: EntityID = 306

    // Two entities colliding head-on with tangential velocity
    // Positioned close together so they overlap after integration
    var entity1 = spawnDynamicEntity(
        id: entity1ID,
        position: SimVec3(x: 0.3, y: 0, z: 0),
        velocity: SimVec3(x: -5, y: 5, z: 0)  // Moving left + up (tangential Y)
    )
    entity1.entityState.attributes.upsertValue(
        EntityState.AttributeValue(current: 1.0, minimum: 0, maximum: 1),
        for: EntityState.AttributeKey(rawValue: "physics.friction")
    )
    world.upsert(entity: entity1)

    var entity2 = spawnDynamicEntity(
        id: entity2ID,
        position: SimVec3(x: -0.3, y: 0, z: 0),
        velocity: SimVec3(x: 5, y: 5, z: 0)  // Moving right + up (same Y tangential)
    )
    entity2.entityState.attributes.upsertValue(
        EntityState.AttributeValue(current: 1.0, minimum: 0, maximum: 1),
        for: EntityState.AttributeKey(rawValue: "physics.friction")
    )
    world.upsert(entity: entity2)

    var system = MovementSystem()
    system.step(world: &world)

    let updated1 = try #require(world.entity(withID: entity1ID)?.entityState)
    let updated2 = try #require(world.entity(withID: entity2ID)?.entityState)

    // With full friction, tangential Y components should be zeroed
    #expect(abs(updated1.kinematics.linearVelocity.y) < tolerance)
    #expect(abs(updated2.kinematics.linearVelocity.y) < tolerance)
}

// MARK: - Helpers

private let tolerance: Float = 1e-4

private func spawnDynamicEntity(
    id: EntityID,
    position: SimVec3,
    velocity: SimVec3,
    acceleration: SimVec3 = .zero,
    halfExtents: SimVec3 = SimVec3(x: 0.5, y: 0.5, z: 0.5),
    collision: EntityState.Collision? = nil
) -> WorldState.Entity {
    var state = EntityState(
        id: id,
        transform: SimTransform(position: position),
        kinematics: .init(linearVelocity: velocity, linearAcceleration: acceleration),
        flags: [.isDynamic]
    )
    if let collision {
        state.collision = collision
    } else {
        state.collision = .init(offset: .zero, halfExtents: halfExtents)
    }
    return WorldState.Entity(state: state)
}

private func makeHeadOnScenario() -> WorldState {
    var world = WorldState(parameters: .init(fixedTimeStep: SimTime.seconds(1)))
    world.upsert(entity: spawnDynamicEntity(id: 1, position: SimVec3(x: -1, y: 0, z: 0), velocity: SimVec3(x: 1, y: 0, z: 0)))
    world.upsert(entity: spawnDynamicEntity(id: 2, position: SimVec3(x: 1, y: 0, z: 0), velocity: SimVec3(x: -1, y: 0, z: 0)))
    return world
}

private func makeStackedScenario() -> WorldState {
    var world = WorldState(parameters: .init(fixedTimeStep: SimTime.seconds(1)))
    world.upsert(entity: spawnDynamicEntity(id: 1, position: SimVec3(x: 0, y: 0, z: 0), velocity: .zero))
    world.upsert(entity: spawnDynamicEntity(id: 2, position: SimVec3(x: 0, y: 1.2, z: 0), velocity: SimVec3(x: 0, y: -1, z: 0)))
    return world
}

// MARK: - Collision Event Tests

@Test func triggerDetectsOverlapWithoutPhysicsResponse() async throws {
    // Use high maxSpeed to avoid velocity clamping affecting the test
    let inputParams = InputApplication.Parameters(movementAcceleration: 0, maxSpeed: 100, velocityDamping: 0)
    var world = WorldState(parameters: .init(fixedTimeStep: SimTime.seconds(0.1), input: inputParams, gravity: .zero))

    // Entity 1: normal collider moving fast toward entity 2
    world.upsert(entity: spawnDynamicEntity(
        id: 1,
        position: SimVec3(x: -0.5, y: 0, z: 0),
        velocity: SimVec3(x: 20, y: 0, z: 0)  // Moves 2 units in 0.1s, will pass through trigger
    ))

    // Entity 2: trigger collider
    world.upsert(entity: spawnTriggerEntity(
        id: 2,
        position: SimVec3(x: 0.5, y: 0, z: 0)
    ))

    var system = MovementSystem()
    system.step(world: &world)

    let entity1 = try #require(world.entity(withID: 1)?.entityState)
    let entity2 = try #require(world.entity(withID: 2)?.entityState)

    // Trigger should not affect the moving entity's position or velocity
    // Entity 1 should move through entity 2 without being pushed back
    // Starting at x=-0.5, moving at 20 units/s for 0.1s = 2 units = ends at x=1.5
    #expect(entity1.transform.position.x > 1.0)  // Passed through the trigger
    #expect(entity1.kinematics.linearVelocity.x > 0)  // Velocity unchanged (positive)
    #expect(entity2.transform.position.x == 0.5)  // Trigger didn't move
}

@Test func collisionEnterEventFiresOnFirstContact() async throws {
    var world = WorldState(parameters: .init(fixedTimeStep: SimTime.seconds(0.1), gravity: .zero))

    // Two entities that will collide
    world.upsert(entity: spawnDynamicEntity(
        id: 1,
        position: SimVec3(x: -0.5, y: 0, z: 0),
        velocity: SimVec3(x: 10, y: 0, z: 0)
    ))
    world.upsert(entity: spawnDynamicEntity(
        id: 2,
        position: SimVec3(x: 0.5, y: 0, z: 0),
        velocity: .zero
    ))

    var system = MovementSystem()
    system.step(world: &world)

    let events = world.drainPendingEvents()
    let collisionEvents = events.compactMap { event -> WorldState.CollisionEvent? in
        if case .collision(let collision) = event.kind { return collision }
        return nil
    }

    // Should have collision enter event
    let enterEvents = collisionEvents.filter { $0.phase == .enter }
    #expect(enterEvents.count == 1)

    let enterEvent = try #require(enterEvents.first)
    #expect(enterEvent.entityA == 1 || enterEvent.entityB == 1)
    #expect(enterEvent.entityA == 2 || enterEvent.entityB == 2)
}

@Test func collisionExitEventFiresWhenEntitiesSeparate() async throws {
    var world = WorldState(parameters: .init(fixedTimeStep: SimTime.seconds(0.1), gravity: .zero))

    // Two overlapping trigger entities (use triggers to avoid physics pushing them together)
    // Start them overlapping, then they move apart
    world.upsert(entity: spawnTriggerEntity(
        id: 1,
        position: SimVec3(x: 0, y: 0, z: 0)
    ))
    world.upsert(entity: spawnTriggerEntity(
        id: 2,
        position: SimVec3(x: 0.5, y: 0, z: 0)
    ))

    var system = MovementSystem()

    // First step: entities are overlapping, get enter event
    system.step(world: &world)
    let enterEvents = world.drainPendingEvents()
    let enterCollisions = enterEvents.compactMap { event -> WorldState.CollisionEvent? in
        if case .collision(let collision) = event.kind { return collision }
        return nil
    }.filter { $0.phase == .enter }
    #expect(enterCollisions.count == 1)

    // Now move them apart by modifying their positions
    world.modifyEntity(withID: 1) { entity in
        var state = entity.entityState
        state.transform.position = SimVec3(x: -5, y: 0, z: 0)
        entity.entityState = state
    }
    world.modifyEntity(withID: 2) { entity in
        var state = entity.entityState
        state.transform.position = SimVec3(x: 5, y: 0, z: 0)
        entity.entityState = state
    }

    // Second step: entities should no longer overlap, get exit event
    system.step(world: &world)

    let events = world.drainPendingEvents()
    let collisionEvents = events.compactMap { event -> WorldState.CollisionEvent? in
        if case .collision(let collision) = event.kind { return collision }
        return nil
    }

    // Should have collision exit event
    let exitEvents = collisionEvents.filter { $0.phase == .exit }
    #expect(exitEvents.count == 1)
}

@Test func collisionStayEventFiresWhileOverlapping() async throws {
    var world = WorldState(parameters: .init(fixedTimeStep: SimTime.seconds(0.1), gravity: .zero))

    // Two stationary overlapping entities
    world.upsert(entity: spawnDynamicEntity(
        id: 1,
        position: SimVec3(x: -0.2, y: 0, z: 0),
        velocity: .zero
    ))
    world.upsert(entity: spawnDynamicEntity(
        id: 2,
        position: SimVec3(x: 0.2, y: 0, z: 0),
        velocity: .zero
    ))

    var system = MovementSystem()

    // First step: enter event
    system.step(world: &world)
    _ = world.drainPendingEvents()

    // Second step: stay event
    system.step(world: &world)

    let events = world.drainPendingEvents()
    let collisionEvents = events.compactMap { event -> WorldState.CollisionEvent? in
        if case .collision(let collision) = event.kind { return collision }
        return nil
    }

    // Should have collision stay event
    let stayEvents = collisionEvents.filter { $0.phase == .stay }
    #expect(stayEvents.count == 1)
}

@Test func triggerCollisionEventsMarkIsTrigger() async throws {
    var world = WorldState(parameters: .init(fixedTimeStep: SimTime.seconds(0.1), gravity: .zero))

    // Normal entity moving toward trigger
    world.upsert(entity: spawnDynamicEntity(
        id: 1,
        position: SimVec3(x: -0.5, y: 0, z: 0),
        velocity: SimVec3(x: 10, y: 0, z: 0)
    ))

    // Trigger entity
    world.upsert(entity: spawnTriggerEntity(
        id: 2,
        position: SimVec3(x: 0.5, y: 0, z: 0)
    ))

    var system = MovementSystem()
    system.step(world: &world)

    let events = world.drainPendingEvents()
    let collisionEvents = events.compactMap { event -> WorldState.CollisionEvent? in
        if case .collision(let collision) = event.kind { return collision }
        return nil
    }

    let enterEvents = collisionEvents.filter { $0.phase == .enter }
    #expect(enterEvents.count == 1)

    let enterEvent = try #require(enterEvents.first)
    #expect(enterEvent.isTrigger == true)
}

@Test func collisionEventOrderIsDeterministic() async throws {
    // Run the same scenario twice and verify event order matches
    func runScenario() -> [WorldState.CollisionEvent] {
        var world = WorldState(parameters: .init(fixedTimeStep: SimTime.seconds(0.1), gravity: .zero))

        // Multiple entities that will all collide
        world.upsert(entity: spawnDynamicEntity(
            id: 1,
            position: SimVec3(x: 0, y: 0, z: 0),
            velocity: .zero
        ))
        world.upsert(entity: spawnDynamicEntity(
            id: 2,
            position: SimVec3(x: 0.5, y: 0, z: 0),
            velocity: .zero
        ))
        world.upsert(entity: spawnDynamicEntity(
            id: 3,
            position: SimVec3(x: 0.25, y: 0.5, z: 0),
            velocity: .zero
        ))

        var system = MovementSystem()
        system.step(world: &world)

        let events = world.drainPendingEvents()
        return events.compactMap { event -> WorldState.CollisionEvent? in
            if case .collision(let collision) = event.kind { return collision }
            return nil
        }
    }

    let run1 = runScenario()
    let run2 = runScenario()

    #expect(run1.count == run2.count)
    for (event1, event2) in zip(run1, run2) {
        #expect(event1.entityA == event2.entityA)
        #expect(event1.entityB == event2.entityB)
        #expect(event1.phase == event2.phase)
    }
}

private func spawnTriggerEntity(
    id: EntityID,
    position: SimVec3,
    halfExtents: SimVec3 = SimVec3(x: 0.5, y: 0.5, z: 0.5)
) -> WorldState.Entity {
    var state = EntityState(
        id: id,
        transform: SimTransform(position: position),
        kinematics: .init(linearVelocity: .zero),
        flags: [.isDynamic]
    )
    state.collision = EntityState.Collision(offset: .zero, halfExtents: halfExtents, isTrigger: true)
    return WorldState.Entity(state: state)
}

// MARK: - Ground Detection Tests

@Test func entityIsGroundedWhenStandingOnFloor() async throws {
    var world = WorldState(parameters: .init(fixedTimeStep: SimTime.seconds(0.1), gravity: SimVec3(x: 0, y: -10, z: 0)))
    // Floor at y=0 (top surface at y=0.5)
    world.collisionSpace.addStaticSolid(
        AxisAlignedBounds(center: SimVec3(x: 0, y: 0, z: 0), halfExtents: SimVec3(x: 5, y: 0.5, z: 5)),
        restitution: 0.0,
        friction: 0.5
    )

    let entityID: EntityID = 400
    // Entity positioned just above floor, falling slightly
    world.upsert(entity: spawnDynamicEntity(
        id: entityID,
        position: SimVec3(x: 0, y: 1.1, z: 0),  // Bottom at y=0.6, will fall to floor (top at y=0.5)
        velocity: SimVec3(x: 0, y: -2, z: 0)
    ))

    var system = MovementSystem()
    system.step(world: &world)

    let updated = try #require(world.entity(withID: entityID)?.entityState)
    #expect(updated.kinematics.isGrounded == true)
    #expect(updated.kinematics.groundNormal != nil)
    #expect(updated.kinematics.groundNormal!.y > 0.9)  // Normal pointing up
}

@Test func entityIsNotGroundedWhileFalling() async throws {
    var world = WorldState(parameters: .init(fixedTimeStep: SimTime.seconds(0.1), gravity: SimVec3(x: 0, y: -10, z: 0)))

    let entityID: EntityID = 401
    // Entity falling through empty space
    world.upsert(entity: spawnDynamicEntity(
        id: entityID,
        position: SimVec3(x: 0, y: 10, z: 0),
        velocity: SimVec3(x: 0, y: -5, z: 0)
    ))

    var system = MovementSystem()
    system.step(world: &world)

    let updated = try #require(world.entity(withID: entityID)?.entityState)
    #expect(updated.kinematics.isGrounded == false)
    #expect(updated.kinematics.groundNormal == nil)
}

@Test func entityIsNotGroundedAfterJumping() async throws {
    var world = WorldState(parameters: .init(fixedTimeStep: SimTime.seconds(0.1), gravity: SimVec3(x: 0, y: -10, z: 0)))
    world.collisionSpace.addStaticSolid(
        AxisAlignedBounds(center: SimVec3(x: 0, y: 0, z: 0), halfExtents: SimVec3(x: 5, y: 0.5, z: 5)),
        restitution: 0.0
    )

    let entityID: EntityID = 402
    // Entity on ground with upward velocity (jumping)
    world.upsert(entity: spawnDynamicEntity(
        id: entityID,
        position: SimVec3(x: 0, y: 1.0, z: 0),  // On the floor
        velocity: SimVec3(x: 0, y: 10, z: 0)   // Jumping upward
    ))

    var system = MovementSystem()
    system.step(world: &world)

    let updated = try #require(world.entity(withID: entityID)?.entityState)
    // After jump, entity is airborne
    #expect(updated.kinematics.isGrounded == false)
}

@Test func groundedEventFiresOnLanding() async throws {
    var world = WorldState(parameters: .init(fixedTimeStep: SimTime.seconds(0.1), gravity: SimVec3(x: 0, y: -10, z: 0)))
    world.collisionSpace.addStaticSolid(
        AxisAlignedBounds(center: SimVec3(x: 0, y: 0, z: 0), halfExtents: SimVec3(x: 5, y: 0.5, z: 5)),
        restitution: 0.0
    )

    let entityID: EntityID = 403
    // Entity falling toward floor
    world.upsert(entity: spawnDynamicEntity(
        id: entityID,
        position: SimVec3(x: 0, y: 1.1, z: 0),
        velocity: SimVec3(x: 0, y: -5, z: 0)
    ))

    var system = MovementSystem()
    system.step(world: &world)

    let events = world.drainPendingEvents()
    let groundedEvents = events.compactMap { event -> WorldState.GroundedEvent? in
        if case .grounded(let grounded) = event.kind { return grounded }
        return nil
    }

    #expect(groundedEvents.count == 1)
    let groundedEvent = try #require(groundedEvents.first)
    #expect(groundedEvent.entity == entityID)
    #expect(groundedEvent.groundNormal.y > 0.9)
}

@Test func airborneEventFiresWhenLeavingGround() async throws {
    var world = WorldState(parameters: .init(fixedTimeStep: SimTime.seconds(0.1), gravity: SimVec3(x: 0, y: -10, z: 0)))
    world.collisionSpace.addStaticSolid(
        AxisAlignedBounds(center: SimVec3(x: 0, y: 0, z: 0), halfExtents: SimVec3(x: 5, y: 0.5, z: 5)),
        restitution: 0.0
    )

    let entityID: EntityID = 404
    // Start entity grounded, then make it jump
    var entity = spawnDynamicEntity(
        id: entityID,
        position: SimVec3(x: 0, y: 1.0, z: 0),
        velocity: .zero
    )
    // Pre-set as grounded
    entity.entityState.kinematics.isGrounded = true
    entity.entityState.kinematics.groundNormal = SimVec3(x: 0, y: 1, z: 0)
    world.upsert(entity: entity)

    var system = MovementSystem()

    // First step to stabilize (should stay grounded)
    system.step(world: &world)
    _ = world.drainPendingEvents()

    // Now apply jump velocity
    world.modifyEntity(withID: entityID) { entity in
        var state = entity.entityState
        state.kinematics.linearVelocity = SimVec3(x: 0, y: 10, z: 0)
        entity.entityState = state
    }

    system.step(world: &world)

    let events = world.drainPendingEvents()
    let airborneEvents = events.compactMap { event -> WorldState.AirborneEvent? in
        if case .airborne(let airborne) = event.kind { return airborne }
        return nil
    }

    #expect(airborneEvents.count == 1)
    let airborneEvent = try #require(airborneEvents.first)
    #expect(airborneEvent.entity == entityID)
}

@Test func entityIsGroundedOnShallowSlope() async throws {
    // Default threshold is cos(45°) ≈ 0.707
    // A 30° slope has normal.y = cos(30°) ≈ 0.866, which is > 0.707, so grounded
    var world = WorldState(parameters: .init(fixedTimeStep: SimTime.seconds(0.1), gravity: SimVec3(x: 0, y: -10, z: 0)))

    // Simulate landing on a surface that pushes up and slightly to the side
    // This is tricky with AABB - use world bounds floor instead
    world.collisionSpace.worldBounds = AxisAlignedBounds(center: .zero, halfExtents: SimVec3(x: 10, y: 10, z: 10))

    let entityID: EntityID = 405
    // Entity falling toward floor (world bounds bottom)
    world.upsert(entity: spawnDynamicEntity(
        id: entityID,
        position: SimVec3(x: 0, y: -9.4, z: 0),  // Near bottom of world bounds
        velocity: SimVec3(x: 0, y: -5, z: 0)
    ))

    var system = MovementSystem()
    system.step(world: &world)

    let updated = try #require(world.entity(withID: entityID)?.entityState)
    #expect(updated.kinematics.isGrounded == true)
    #expect(updated.kinematics.groundNormal != nil)
}

@Test func entityIsGroundedOnDynamicPlatform() async throws {
    var world = WorldState(parameters: .init(fixedTimeStep: SimTime.seconds(0.1), gravity: SimVec3(x: 0, y: -10, z: 0)))

    // Platform entity (bottom entity)
    let platformID: EntityID = 406
    world.upsert(entity: spawnDynamicEntity(
        id: platformID,
        position: SimVec3(x: 0, y: 0, z: 0),
        velocity: .zero
    ))

    // Player entity (top entity)
    let playerID: EntityID = 407
    world.upsert(entity: spawnDynamicEntity(
        id: playerID,
        position: SimVec3(x: 0, y: 1.1, z: 0),  // Just above platform
        velocity: SimVec3(x: 0, y: -2, z: 0)   // Falling onto platform
    ))

    var system = MovementSystem()
    system.step(world: &world)

    let player = try #require(world.entity(withID: playerID)?.entityState)
    #expect(player.kinematics.isGrounded == true)
    #expect(player.kinematics.groundEntityID == platformID)
}

@Test func groundStateIsDeterministicAcrossRuns() async throws {
    func runSimulation() -> [Bool] {
        var world = WorldState(parameters: .init(fixedTimeStep: SimTime.seconds(0.016), gravity: SimVec3(x: 0, y: -10, z: 0)))
        world.collisionSpace.worldBounds = AxisAlignedBounds(center: .zero, halfExtents: SimVec3(x: 10, y: 10, z: 10))

        let entityID: EntityID = 408
        world.upsert(entity: spawnDynamicEntity(
            id: entityID,
            position: SimVec3(x: 0, y: 5, z: 0),
            velocity: .zero
        ))

        var system = MovementSystem()
        var groundedStates: [Bool] = []

        for _ in 0..<120 {  // 2 seconds at 60 fps
            system.step(world: &world)
            world.advanceTick()
            if let entity = world.entity(withID: entityID) {
                groundedStates.append(entity.entityState.kinematics.isGrounded)
            }
        }

        return groundedStates
    }

    let run1 = runSimulation()
    let run2 = runSimulation()

    #expect(run1 == run2)
}

// MARK: - Attribute Regeneration Tests

@Test func attributeRegenerationIncreasesValue() async throws {
    var world = WorldState(parameters: .init(fixedTimeStep: SimTime.seconds(1), gravity: .zero))

    let entityID: EntityID = 500
    var entity = spawnDynamicEntity(id: entityID, position: .zero, velocity: .zero)
    // Health at 50/100, regen 10 per second
    entity.entityState.attributes.upsertValue(
        EntityState.AttributeValue(current: 50, minimum: 0, maximum: 100, regenPerSecond: 10),
        for: EntityState.AttributeKey(rawValue: "health")
    )
    world.upsert(entity: entity)

    var system = MovementSystem()
    system.step(world: &world)

    let updated = try #require(world.entity(withID: entityID)?.entityState)
    let health = try #require(updated.attributes.value(for: EntityState.AttributeKey(rawValue: "health")))
    // After 1 second with regen 10/sec: 50 + 10 = 60
    #expect(abs(health.current - 60) < tolerance)
}

@Test func attributeRegenerationClampsToMaximum() async throws {
    var world = WorldState(parameters: .init(fixedTimeStep: SimTime.seconds(1), gravity: .zero))

    let entityID: EntityID = 501
    var entity = spawnDynamicEntity(id: entityID, position: .zero, velocity: .zero)
    // Health at 95/100, regen 10 per second (would go to 105, should clamp to 100)
    entity.entityState.attributes.upsertValue(
        EntityState.AttributeValue(current: 95, minimum: 0, maximum: 100, regenPerSecond: 10),
        for: EntityState.AttributeKey(rawValue: "health")
    )
    world.upsert(entity: entity)

    var system = MovementSystem()
    system.step(world: &world)

    let updated = try #require(world.entity(withID: entityID)?.entityState)
    let health = try #require(updated.attributes.value(for: EntityState.AttributeKey(rawValue: "health")))
    // Should be clamped to max of 100
    #expect(health.current == 100)
}

@Test func negativeRegenerationDecreasesValue() async throws {
    var world = WorldState(parameters: .init(fixedTimeStep: SimTime.seconds(1), gravity: .zero))

    let entityID: EntityID = 502
    var entity = spawnDynamicEntity(id: entityID, position: .zero, velocity: .zero)
    // Poison effect: health drains at 5 per second
    entity.entityState.attributes.upsertValue(
        EntityState.AttributeValue(current: 80, minimum: 0, maximum: 100, regenPerSecond: -5),
        for: EntityState.AttributeKey(rawValue: "health")
    )
    world.upsert(entity: entity)

    var system = MovementSystem()
    system.step(world: &world)

    let updated = try #require(world.entity(withID: entityID)?.entityState)
    let health = try #require(updated.attributes.value(for: EntityState.AttributeKey(rawValue: "health")))
    // After 1 second with regen -5/sec: 80 - 5 = 75
    #expect(abs(health.current - 75) < tolerance)
}

@Test func negativeRegenerationClampsToMinimum() async throws {
    var world = WorldState(parameters: .init(fixedTimeStep: SimTime.seconds(1), gravity: .zero))

    let entityID: EntityID = 503
    var entity = spawnDynamicEntity(id: entityID, position: .zero, velocity: .zero)
    // Health at 3, drain at 10/sec (would go to -7, should clamp to 0)
    entity.entityState.attributes.upsertValue(
        EntityState.AttributeValue(current: 3, minimum: 0, maximum: 100, regenPerSecond: -10),
        for: EntityState.AttributeKey(rawValue: "health")
    )
    world.upsert(entity: entity)

    var system = MovementSystem()
    system.step(world: &world)

    let updated = try #require(world.entity(withID: entityID)?.entityState)
    let health = try #require(updated.attributes.value(for: EntityState.AttributeKey(rawValue: "health")))
    // Should be clamped to min of 0
    #expect(health.current == 0)
}

@Test func zeroRegenerationDoesNotChangeValue() async throws {
    var world = WorldState(parameters: .init(fixedTimeStep: SimTime.seconds(1), gravity: .zero))

    let entityID: EntityID = 504
    var entity = spawnDynamicEntity(id: entityID, position: .zero, velocity: .zero)
    // No regen
    entity.entityState.attributes.upsertValue(
        EntityState.AttributeValue(current: 50, minimum: 0, maximum: 100, regenPerSecond: 0),
        for: EntityState.AttributeKey(rawValue: "mana")
    )
    world.upsert(entity: entity)

    var system = MovementSystem()
    system.step(world: &world)

    let updated = try #require(world.entity(withID: entityID)?.entityState)
    let mana = try #require(updated.attributes.value(for: EntityState.AttributeKey(rawValue: "mana")))
    // Should remain at 50
    #expect(mana.current == 50)
}

@Test func multipleAttributesRegenerateIndependently() async throws {
    var world = WorldState(parameters: .init(fixedTimeStep: SimTime.seconds(1), gravity: .zero))

    let entityID: EntityID = 505
    var entity = spawnDynamicEntity(id: entityID, position: .zero, velocity: .zero)
    // Health regens at 5/sec, mana at 10/sec, stamina at 20/sec
    entity.entityState.attributes.upsertValue(
        EntityState.AttributeValue(current: 50, minimum: 0, maximum: 100, regenPerSecond: 5),
        for: EntityState.AttributeKey(rawValue: "health")
    )
    entity.entityState.attributes.upsertValue(
        EntityState.AttributeValue(current: 30, minimum: 0, maximum: 100, regenPerSecond: 10),
        for: EntityState.AttributeKey(rawValue: "mana")
    )
    entity.entityState.attributes.upsertValue(
        EntityState.AttributeValue(current: 0, minimum: 0, maximum: 100, regenPerSecond: 20),
        for: EntityState.AttributeKey(rawValue: "stamina")
    )
    world.upsert(entity: entity)

    var system = MovementSystem()
    system.step(world: &world)

    let updated = try #require(world.entity(withID: entityID)?.entityState)
    let health = try #require(updated.attributes.value(for: EntityState.AttributeKey(rawValue: "health")))
    let mana = try #require(updated.attributes.value(for: EntityState.AttributeKey(rawValue: "mana")))
    let stamina = try #require(updated.attributes.value(for: EntityState.AttributeKey(rawValue: "stamina")))

    #expect(abs(health.current - 55) < tolerance)  // 50 + 5
    #expect(abs(mana.current - 40) < tolerance)    // 30 + 10
    #expect(abs(stamina.current - 20) < tolerance) // 0 + 20
}

@Test func attributeRegenerationIsDeterministic() async throws {
    func runSimulation() -> Float {
        var world = WorldState(parameters: .init(fixedTimeStep: SimTime.seconds(0.1), gravity: .zero))

        let entityID: EntityID = 506
        var entity = spawnDynamicEntity(id: entityID, position: .zero, velocity: .zero)
        entity.entityState.attributes.upsertValue(
            EntityState.AttributeValue(current: 0, minimum: 0, maximum: 100, regenPerSecond: 10),
            for: EntityState.AttributeKey(rawValue: "health")
        )
        world.upsert(entity: entity)

        var system = MovementSystem()

        // Run for 5 seconds (50 ticks at 10fps)
        for _ in 0..<50 {
            system.step(world: &world)
            world.advanceTick()
        }

        return world.entity(withID: entityID)?.entityState.attributes
            .value(for: EntityState.AttributeKey(rawValue: "health"))?.current ?? -1
    }

    let result1 = runSimulation()
    let result2 = runSimulation()

    #expect(result1 == result2)
    // After 5 seconds at 10/sec = 50
    #expect(abs(result1 - 50) < 0.1)
}

@Test func attributeRegenerationScalesWithDeltaTime() async throws {
    // Test that regen works correctly with different tick rates
    var world1 = WorldState(parameters: .init(fixedTimeStep: SimTime.seconds(0.1), gravity: .zero))  // 10 fps
    var world2 = WorldState(parameters: .init(fixedTimeStep: SimTime.seconds(0.01), gravity: .zero)) // 100 fps

    let entityID: EntityID = 507

    // Setup world1
    var entity1 = spawnDynamicEntity(id: entityID, position: .zero, velocity: .zero)
    entity1.entityState.attributes.upsertValue(
        EntityState.AttributeValue(current: 0, minimum: 0, maximum: 100, regenPerSecond: 10),
        for: EntityState.AttributeKey(rawValue: "health")
    )
    world1.upsert(entity: entity1)

    // Setup world2
    var entity2 = spawnDynamicEntity(id: entityID, position: .zero, velocity: .zero)
    entity2.entityState.attributes.upsertValue(
        EntityState.AttributeValue(current: 0, minimum: 0, maximum: 100, regenPerSecond: 10),
        for: EntityState.AttributeKey(rawValue: "health")
    )
    world2.upsert(entity: entity2)

    var system1 = MovementSystem()
    var system2 = MovementSystem()

    // Run both for 1 second of simulation time
    // world1: 10 ticks (0.1s each)
    // world2: 100 ticks (0.01s each)
    for _ in 0..<10 {
        system1.step(world: &world1)
        world1.advanceTick()
    }
    for _ in 0..<100 {
        system2.step(world: &world2)
        world2.advanceTick()
    }

    let health1 = world1.entity(withID: entityID)?.entityState.attributes
        .value(for: EntityState.AttributeKey(rawValue: "health"))?.current ?? -1
    let health2 = world2.entity(withID: entityID)?.entityState.attributes
        .value(for: EntityState.AttributeKey(rawValue: "health"))?.current ?? -1

    // Both should be approximately 10 (1 second at 10/sec)
    #expect(abs(health1 - 10) < 0.1)
    #expect(abs(health2 - 10) < 0.1)
}

// MARK: - Performance regression tests

@Test func sweepAndPruneDetectsAllCollisions() async throws {
    // Test that the sweep-and-prune optimization correctly detects collision pairs
    // by verifying that entities start to separate (collision detection is working)
    var world = WorldState(parameters: .init(fixedTimeStep: SimTime.seconds(1), gravity: .zero))

    // Create two overlapping entities to verify sweep-and-prune detects them
    let entity1 = spawnDynamicEntity(
        id: EntityID(rawValue: 1),
        position: SimVec3(x: 0, y: 0, z: 0),
        velocity: .zero,
        halfExtents: SimVec3(x: 0.5, y: 0.5, z: 0.5)
    )
    let entity2 = spawnDynamicEntity(
        id: EntityID(rawValue: 2),
        position: SimVec3(x: 0.5, y: 0, z: 0),  // Overlapping
        velocity: .zero,
        halfExtents: SimVec3(x: 0.5, y: 0.5, z: 0.5)
    )

    world.upsert(entity: entity1)
    world.upsert(entity: entity2)

    let initialDelta = entity1.entityState.transform.position.x - entity2.entityState.transform.position.x
    let initialSeparation = abs(initialDelta)
    #expect(initialSeparation < 1.0, "Entities should start overlapping")

    var system = MovementSystem()
    system.step(world: &world)

    // After collision resolution, entities should have moved apart
    let e1 = try #require(world.entity(withID: 1)?.entityState)
    let e2 = try #require(world.entity(withID: 2)?.entityState)
    let finalDelta = e1.transform.position - e2.transform.position
    let finalSeparation = finalDelta.length

    // The entities should have separated (collision was detected by sweep-and-prune)
    #expect(finalSeparation >= 0.99, "Entities should be separated after collision resolution")
}

@Test func sweepAndPruneDeterministicWithManyEntities() async throws {
    // Test determinism of sweep-and-prune with many entities
    func runSimulation() -> [SimVec3] {
        var world = WorldState(parameters: .init(fixedTimeStep: SimTime.seconds(1), gravity: .zero))

        // Create entities in a clustered pattern that forces collision detection
        // Use a simple formula that creates overlapping entities
        for i in 0..<20 {
            let row = i / 4
            let col = i % 4
            let position = SimVec3(
                x: Float(col) * 0.5,  // Spacing less than entity size causes overlaps
                y: 0,
                z: Float(row) * 0.5
            )
            world.upsert(entity: spawnDynamicEntity(
                id: EntityID(rawValue: UInt64(i + 1)),
                position: position,
                velocity: .zero,
                halfExtents: SimVec3(x: 0.3, y: 0.3, z: 0.3)
            ))
        }

        var system = MovementSystem()
        system.step(world: &world)

        return world.orderedEntities.sorted { $0.id < $1.id }.map { $0.entityState.transform.position }
    }

    let positions1 = runSimulation()
    let positions2 = runSimulation()

    #expect(positions1.count == 20)
    #expect(positions1 == positions2, "Sweep-and-prune should produce deterministic results")
}
