import NumenCore
import Testing
@testable import NumenSimulation

@Test func movementCommandMovesControlledEntity() async throws {
    var world = makeWorld()
    let entityID: EntityID = 1
    world.upsert(entity: makePlayerEntity(entityID: entityID, playerID: 1, position: SimVec3(x: 0, y: 0, z: 0)))

    let command = PlayerCommand(
        playerID: 1,
        tick: world.tick,
        issuedAt: .zero,
        movement: .init(x: 0, y: 1)
    )

    InputApplication.apply(command, to: &world)
    var mover = MovementSystem()
    mover.step(world: &world)

    let updated = world.entity(withID: entityID)?.entityState
    #expect(updated?.transform.position.z ?? 0 > 0)
    #expect(updated?.kinematics.linearVelocity.z ?? 0 > 0)
    #expect(updated?.kinematics.linearAcceleration == .zero)
}

@Test func applyingCommandsIgnoresUnknownPlayers() async throws {
    var world = makeWorld()
    world.upsert(entity: makePlayerEntity(entityID: 1, playerID: 1, position: .zero))
    let baseline = world

    let command = PlayerCommand(playerID: 99, tick: world.tick, issuedAt: .zero, movement: .init(x: 1, y: 0))
    InputApplication.apply(command, to: &world)

    #expect(world == baseline)
}

@Test func batchingCommandsProducesStableResults() async throws {
    var worldA = makeWorld()
    worldA.upsert(entity: makePlayerEntity(entityID: 1, playerID: 1, position: .zero))
    worldA.upsert(entity: makePlayerEntity(entityID: 2, playerID: 2, position: SimVec3(x: 2, y: 0, z: 0)))
    var worldB = worldA

    let baseTick = worldA.tick
    let commands: [PlayerCommand] = [
        PlayerCommand(playerID: 2, tick: baseTick, issuedAt: SimTime(rawValue: 2), movement: .init(x: -1, y: 0)),
        PlayerCommand(playerID: 1, tick: baseTick, issuedAt: SimTime(rawValue: 1), movement: .init(x: 0, y: 1)),
        PlayerCommand(playerID: 1, tick: baseTick, issuedAt: SimTime(rawValue: 1), look: .init(x: 0.25, y: 0))
    ]

    InputApplication.apply(commands, to: &worldA)
    InputApplication.apply(commands.reversed(), to: &worldB)

    #expect(worldA == worldB)
}

@Test func futureTickCommandsAreDeferred() async throws {
    var world = makeWorld()
    world.upsert(entity: makePlayerEntity(entityID: 1, playerID: 1, position: .zero))
    let baseline = world

    let futureCommand = PlayerCommand(playerID: 1, tick: baseline.tick.advanced(by: 5), issuedAt: .zero, movement: .init(x: 1, y: 0))
    InputApplication.apply([futureCommand], to: &world)

    #expect(world == baseline)
}

@Test func maxSpeedOverridesPersistPerCommand() async throws {
    var world = makeWorld()
    world.upsert(entity: makePlayerEntity(entityID: 1, playerID: 1, position: .zero))
    let command = PlayerCommand(playerID: 1, tick: world.tick, issuedAt: .zero, movement: .init(x: 0, y: 1))

    let overrideParameters = InputApplication.Parameters(movementAcceleration: 1, maxSpeed: 3, velocityDamping: 0.1, lookSensitivity: 0)
    InputApplication.apply(command, to: &world, parameters: overrideParameters)
    var updated = try #require(world.entity(withID: 1)?.entityState)
    #expect(updated.kinematics.maxSpeedOverride == overrideParameters.maxSpeed)

    InputApplication.apply(command, to: &world)
    updated = try #require(world.entity(withID: 1)?.entityState)
    #expect(updated.kinematics.maxSpeedOverride == nil)
}

// MARK: - Helpers

private func makeWorld() -> WorldState {
    WorldState()
}

private func makePlayerEntity(
    entityID: EntityID,
    playerID: PlayerID,
    position: SimVec3,
    collision: EntityState.Collision? = .unitCube
) -> WorldState.Entity {
    var state = EntityState(
        id: entityID,
        transform: SimTransform(position: position),
        kinematics: .stationary,
        flags: [.isDynamic, .isPlayerControlled],
        controllingPlayer: playerID
    )
    state.attributes = .init()
    state.collision = collision
    return WorldState.Entity(state: state)
}
