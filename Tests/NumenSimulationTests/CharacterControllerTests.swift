import NumenCore
import Testing
@testable import NumenSimulation

// MARK: - Character Controller Unit Tests

@Test func characterControllerDefaultParametersAreCorrect() async throws {
    let params = CharacterControllerParameters.default
    #expect(params.walkSpeed == 5.0)
    #expect(params.runSpeed == 10.0)
    #expect(params.acceleration == 50.0)
    #expect(params.deceleration == 50.0)
    #expect(params.airControl == 0.3)
    #expect(params.turnSpeed == 10.0)
    #expect(params.cameraRelativeMovement == true)
}

@Test func characterControllerStateStartsGrounded() async throws {
    let controller = CharacterController()
    #expect(controller.state == .grounded)
    #expect(controller.movementInput == .zero)
    #expect(controller.isSprinting == false)
}

@Test func characterControllerUpdateTargetVelocityWithNoInput() async throws {
    var controller = CharacterController()
    controller.movementInput = .zero
    controller.updateTargetVelocity()
    #expect(controller.targetVelocity == .zero)
}

@Test func characterControllerUpdateTargetVelocityWithForwardInput() async throws {
    var controller = CharacterController()
    controller.movementInput = SimVec2(x: 0, y: 1) // Forward input
    controller.cameraYaw = 0 // Camera facing Z+
    controller.updateTargetVelocity()

    // Forward input with camera at 0 yaw should produce +Z velocity
    #expect(controller.targetVelocity.z > 0)
    #expect(abs(controller.targetVelocity.x) < tolerance)
    #expect(abs(controller.targetVelocity.length - controller.parameters.walkSpeed) < tolerance)
}

@Test func characterControllerUpdateTargetVelocityWithStrafeInput() async throws {
    var controller = CharacterController()
    controller.movementInput = SimVec2(x: 1, y: 0) // Right strafe
    controller.cameraYaw = 0
    controller.updateTargetVelocity()

    // Right strafe should produce +X velocity
    #expect(controller.targetVelocity.x > 0)
    #expect(abs(controller.targetVelocity.z) < tolerance)
}

@Test func characterControllerSprintingUsesRunSpeed() async throws {
    var controller = CharacterController()
    controller.movementInput = SimVec2(x: 0, y: 1)
    controller.isSprinting = true
    controller.updateTargetVelocity()

    #expect(abs(controller.targetVelocity.length - controller.parameters.runSpeed) < tolerance)
}

@Test func characterControllerCameraRelativeMovementRotatesInput() async throws {
    var controller = CharacterController()
    controller.movementInput = SimVec2(x: 0, y: 1) // Forward
    controller.cameraYaw = .pi / 2 // Camera facing X+ (90 degrees)
    controller.updateTargetVelocity()

    // Forward input with camera rotated 90 degrees should now be +X
    #expect(controller.targetVelocity.x > 4.0) // Should be close to walkSpeed
    #expect(abs(controller.targetVelocity.z) < tolerance)
}

@Test func characterControllerUpdateStateTransitionsToAirborne() async throws {
    var controller = CharacterController()
    controller.state = .grounded
    controller.updateState(isGrounded: false, groundNormal: nil)
    #expect(controller.state == .airborne)
}

@Test func characterControllerUpdateStateTransitionsToGrounded() async throws {
    var controller = CharacterController()
    controller.state = .airborne
    controller.updateState(isGrounded: true, groundNormal: SimVec3(x: 0, y: 1, z: 0))
    #expect(controller.state == .grounded)
}

@Test func characterControllerUpdateStateTransitionsToSliding() async throws {
    var controller = CharacterController()
    controller.state = .grounded
    // Steep slope normal (more than 45 degrees)
    let steepNormal = SimVec3(x: 0.8, y: 0.6, z: 0) // ~53 degree slope
    controller.updateState(isGrounded: true, groundNormal: steepNormal)
    #expect(controller.state == .sliding)
}

@Test func characterControllerAirControlMultiplier() async throws {
    var controller = CharacterController(parameters: .init(airControl: 0.3))
    controller.state = .grounded
    #expect(controller.controlMultiplier == 1.0)

    controller.state = .airborne
    #expect(controller.controlMultiplier == 0.3)
}

@Test func characterControllerEffectiveAccelerationScalesWithControl() async throws {
    var controller = CharacterController(parameters: .init(acceleration: 50, airControl: 0.5))
    controller.state = .grounded
    #expect(controller.effectiveAcceleration == 50.0)

    controller.state = .airborne
    #expect(controller.effectiveAcceleration == 25.0) // 50 * 0.5
}

// MARK: - Movement System Integration Tests

@Test func characterControllerAcceleratesToTargetSpeed() async throws {
    var world = WorldState(parameters: .init(fixedTimeStep: SimTime.seconds(0.1), gravity: .zero))

    var entity = spawnDynamicEntity(id: 1, position: .zero, velocity: .zero)
    entity.entityState.characterController = CharacterController(
        parameters: .init(walkSpeed: 5, acceleration: 50)
    )
    entity.entityState.characterController?.movementInput = SimVec2(x: 0, y: 1)
    world.upsert(entity: entity)

    var system = MovementSystem()

    // Run several steps to accelerate
    for _ in 0..<10 {
        // Re-set movement input each tick (simulating held input)
        world.modifyEntity(withID: 1) { entity in
            entity.entityState.characterController?.movementInput = SimVec2(x: 0, y: 1)
        }
        system.step(world: &world)
        world.advanceTick()
    }

    let updated = try #require(world.entity(withID: 1)?.entityState)
    // Should reach walk speed after enough time with high acceleration
    let horizontalSpeed = SimVec3(x: updated.kinematics.linearVelocity.x, y: 0, z: updated.kinematics.linearVelocity.z).length
    #expect(abs(horizontalSpeed - 5.0) < 0.5) // Close to walk speed
}

@Test func characterControllerDeceleratesToStop() async throws {
    var world = WorldState(parameters: .init(fixedTimeStep: SimTime.seconds(0.1), gravity: .zero))

    var entity = spawnDynamicEntity(id: 1, position: .zero, velocity: SimVec3(x: 0, y: 0, z: 5))
    entity.entityState.characterController = CharacterController(
        parameters: .init(deceleration: 50)
    )
    entity.entityState.characterController?.movementInput = .zero // No input
    world.upsert(entity: entity)

    var system = MovementSystem()

    // Run several steps to decelerate
    for _ in 0..<10 {
        system.step(world: &world)
        world.advanceTick()
    }

    let updated = try #require(world.entity(withID: 1)?.entityState)
    // Should have stopped
    let horizontalSpeed = SimVec3(x: updated.kinematics.linearVelocity.x, y: 0, z: updated.kinematics.linearVelocity.z).length
    #expect(horizontalSpeed < 0.1)
}

@Test func characterControllerAppliesGravity() async throws {
    var world = WorldState(parameters: .init(fixedTimeStep: SimTime.seconds(0.1), gravity: SimVec3(x: 0, y: -10, z: 0)))

    var entity = spawnDynamicEntity(id: 1, position: SimVec3(x: 0, y: 10, z: 0), velocity: .zero)
    entity.entityState.characterController = CharacterController()
    world.upsert(entity: entity)

    var system = MovementSystem()
    system.step(world: &world)

    let updated = try #require(world.entity(withID: 1)?.entityState)
    // Should have downward velocity from gravity
    #expect(updated.kinematics.linearVelocity.y < 0)
}

@Test func characterControllerAirControlLimitsMovement() async throws {
    var world = WorldState(parameters: .init(fixedTimeStep: SimTime.seconds(0.1), gravity: .zero))

    // Start airborne with no horizontal velocity
    var entity = spawnDynamicEntity(id: 1, position: .zero, velocity: .zero)
    entity.entityState.characterController = CharacterController(
        parameters: .init(walkSpeed: 10, acceleration: 100, airControl: 0.3),
        state: .airborne
    )
    world.upsert(entity: entity)

    var system = MovementSystem()

    // Apply input while airborne
    world.modifyEntity(withID: 1) { entity in
        entity.entityState.characterController?.movementInput = SimVec2(x: 0, y: 1)
    }
    system.step(world: &world)

    let updated = try #require(world.entity(withID: 1)?.entityState)
    // With airControl 0.3, effective acceleration is 100 * 0.3 = 30
    // In 0.1s that's 3 units/s velocity change
    let horizontalSpeed = SimVec3(x: updated.kinematics.linearVelocity.x, y: 0, z: updated.kinematics.linearVelocity.z).length
    #expect(horizontalSpeed < 5) // Should be limited by air control
}

@Test func characterControllerRotatesTowardMovement() async throws {
    var world = WorldState(parameters: .init(fixedTimeStep: SimTime.seconds(0.1), gravity: .zero))

    var entity = spawnDynamicEntity(id: 1, position: .zero, velocity: .zero)
    entity.entityState.transform.rotation = SimAngle(radians: 0)
    entity.entityState.characterController = CharacterController(
        parameters: .init(turnSpeed: 10)
    )
    entity.entityState.characterController?.movementInput = SimVec2(x: 1, y: 0) // Strafe right
    world.upsert(entity: entity)

    var system = MovementSystem()

    // Run several steps to rotate
    for _ in 0..<5 {
        world.modifyEntity(withID: 1) { entity in
            entity.entityState.characterController?.movementInput = SimVec2(x: 1, y: 0)
        }
        system.step(world: &world)
        world.advanceTick()
    }

    let updated = try #require(world.entity(withID: 1)?.entityState)
    // Should have rotated toward movement direction (positive yaw for +X movement)
    #expect(updated.transform.rotation.radians > 0)
}

@Test func characterControllerStateUpdatesAfterCollision() async throws {
    var world = WorldState(parameters: .init(fixedTimeStep: SimTime.seconds(0.1), gravity: SimVec3(x: 0, y: -10, z: 0)))
    world.collisionSpace.addStaticSolid(
        AxisAlignedBounds(center: SimVec3(x: 0, y: 0, z: 0), halfExtents: SimVec3(x: 5, y: 0.5, z: 5)),
        restitution: 0.0
    )

    var entity = spawnDynamicEntity(id: 1, position: SimVec3(x: 0, y: 1.1, z: 0), velocity: SimVec3(x: 0, y: -5, z: 0))
    entity.entityState.characterController = CharacterController(state: .airborne)
    world.upsert(entity: entity)

    var system = MovementSystem()
    system.step(world: &world)

    let updated = try #require(world.entity(withID: 1)?.entityState)
    // After landing, should transition to grounded
    #expect(updated.characterController?.state == .grounded)
    #expect(updated.kinematics.isGrounded == true)
}

@Test func characterControllerIsDeterministicAcrossRuns() async throws {
    func runSimulation() -> EntityState {
        var world = WorldState(parameters: .init(fixedTimeStep: SimTime.seconds(0.016), gravity: SimVec3(x: 0, y: -10, z: 0)))
        world.collisionSpace.worldBounds = AxisAlignedBounds(center: .zero, halfExtents: SimVec3(x: 10, y: 10, z: 10))

        var entity = spawnDynamicEntity(id: 1, position: SimVec3(x: 0, y: 5, z: 0), velocity: .zero)
        entity.entityState.characterController = CharacterController(
            parameters: .init(walkSpeed: 5, acceleration: 50)
        )
        world.upsert(entity: entity)

        var system = MovementSystem()

        for tick in 0..<120 {
            // Simulate varying input
            world.modifyEntity(withID: 1) { entity in
                if tick < 60 {
                    entity.entityState.characterController?.movementInput = SimVec2(x: 0, y: 1)
                } else {
                    entity.entityState.characterController?.movementInput = SimVec2(x: 1, y: 0)
                }
            }
            system.step(world: &world)
            world.advanceTick()
        }

        return world.entity(withID: 1)!.entityState
    }

    let result1 = runSimulation()
    let result2 = runSimulation()

    #expect(result1 == result2)
}

@Test func characterControllerInterpolatesCorrectly() async throws {
    var controller1 = CharacterController()
    controller1.movementInput = SimVec2(x: 0, y: 1)
    controller1.cameraYaw = 0
    controller1.targetVelocity = SimVec3(x: 0, y: 0, z: 5)

    var controller2 = CharacterController()
    controller2.movementInput = SimVec2(x: 1, y: 0)
    controller2.cameraYaw = Float.pi / 2
    controller2.targetVelocity = SimVec3(x: 5, y: 0, z: 0)

    let interpolated = controller1.interpolated(to: controller2, t: 0.5)

    // Movement input should be interpolated
    #expect(abs(interpolated.movementInput.x - 0.5) < tolerance)
    #expect(abs(interpolated.movementInput.y - 0.5) < tolerance)

    // Target velocity should be interpolated
    #expect(abs(interpolated.targetVelocity.x - 2.5) < tolerance)
    #expect(abs(interpolated.targetVelocity.z - 2.5) < tolerance)
}

// MARK: - Helpers

private let tolerance: Float = 1e-4

private func spawnDynamicEntity(
    id: EntityID,
    position: SimVec3,
    velocity: SimVec3,
    halfExtents: SimVec3 = SimVec3(x: 0.5, y: 0.5, z: 0.5)
) -> WorldState.Entity {
    var state = EntityState(
        id: id,
        transform: SimTransform(position: position),
        kinematics: .init(linearVelocity: velocity),
        flags: [.isDynamic]
    )
    state.collision = .init(offset: .zero, halfExtents: halfExtents)
    return WorldState.Entity(state: state)
}
