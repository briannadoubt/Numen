import NumenCore
import Testing
@testable import NumenSimulation

@Test func integratesVelocityUsingFixedStep() async throws {
    let inputParameters = InputApplication.Parameters(movementAcceleration: 0, maxSpeed: 1, velocityDamping: 0)
    var world = WorldState(parameters: .init(fixedTimeStep: SimTime.seconds(1), input: inputParameters))

    let entityID: EntityID = 1
    var entity = spawnDynamicEntity(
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
    var world = WorldState(parameters: .init(fixedTimeStep: SimTime.seconds(1)))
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

@Test func staticSolidsResolveOverlaps() async throws {
    var world = WorldState(parameters: .init(fixedTimeStep: SimTime.seconds(1)))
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

// MARK: - Helpers

private let tolerance: Float = 1e-4

private func spawnDynamicEntity(
    id: EntityID,
    position: SimVec3,
    velocity: SimVec3,
    acceleration: SimVec3 = .zero,
    halfExtents: SimVec3 = SimVec3(x: 0.5, y: 0.5, z: 0.5)
) -> WorldState.Entity {
    var state = EntityState(
        id: id,
        transform: SimTransform(position: position),
        kinematics: .init(linearVelocity: velocity, linearAcceleration: acceleration),
        flags: [.isDynamic]
    )
    state.collision = .init(offset: .zero, halfExtents: halfExtents)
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
