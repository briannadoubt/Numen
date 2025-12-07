import Foundation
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

// MARK: - Jump Tests

@Test func jumpVelocityCalculationIsCorrect() async throws {
    // v = sqrt(2 * g * h)
    // For g = 10, h = 2: v = sqrt(2 * 10 * 2) = sqrt(40) ≈ 6.32
    let velocity = CharacterController.jumpVelocityForHeight(2.0, gravity: 10.0)
    let expected = Float(sqrt(2.0 * 10.0 * 2.0))
    #expect(abs(velocity - expected) < tolerance)
}

@Test func basicJumpAppliesVelocity() async throws {
    var world = WorldState(parameters: .init(fixedTimeStep: SimTime.seconds(0.016), gravity: SimVec3(x: 0, y: -10, z: 0)))
    world.collisionSpace.addStaticSolid(
        AxisAlignedBounds(center: SimVec3(x: 0, y: 0, z: 0), halfExtents: SimVec3(x: 5, y: 0.5, z: 5)),
        restitution: 0.0
    )

    var entity = spawnDynamicEntity(id: 1, position: SimVec3(x: 0, y: 1, z: 0), velocity: .zero)
    entity.entityState.characterController = CharacterController(
        parameters: .init(jumpHeight: 2.0),
        state: .grounded
    )
    world.upsert(entity: entity)

    var system = MovementSystem()

    // Land and confirm grounded
    system.step(world: &world)
    world.advanceTick()

    // Press jump
    world.modifyEntity(withID: 1) { entity in
        entity.entityState.characterController?.jumpPressed = true
        entity.entityState.characterController?.jumpHeld = true
    }
    system.step(world: &world)

    let updated = try #require(world.entity(withID: 1)?.entityState)
    // Should have upward velocity
    #expect(updated.kinematics.linearVelocity.y > 0)
    #expect(updated.characterController?.state == .airborne)
}

@Test func variableJumpCutsVelocityOnRelease() async throws {
    var controller = CharacterController(
        parameters: .init(jumpHeight: 3.0, jumpCutMultiplier: 0.5),
        state: .airborne,
        jumpHeld: false,
        isJumpRising: true
    )

    // Simulate rising with 10 m/s upward velocity
    controller.processJump(deltaTime: 0.016, gravityMagnitude: 10, currentVerticalVelocity: 10)

    // Jump velocity should be negative (cutting the upward velocity)
    // Cut velocity = 10 * 0.5 = 5, delta = 5 - 10 = -5
    #expect(controller.jumpVelocity.y < 0)
    #expect(controller.isJumpRising == false)
}

@Test func doubleJumpWorksInAir() async throws {
    var controller = CharacterController(
        parameters: .init(extraJumps: 1),
        state: .airborne,
        jumpsRemaining: 1,
        timeSinceGrounded: 1.0 // Past coyote time
    )

    controller.jumpPressed = true
    controller.processJump(deltaTime: 0.016, gravityMagnitude: 10, currentVerticalVelocity: -5)

    #expect(controller.jumpExecutedThisFrame == true)
    #expect(controller.jumpsRemaining == 0)
    #expect(controller.jumpVelocity.y > 0)
}

@Test func noJumpWhenJumpsExhausted() async throws {
    var controller = CharacterController(
        parameters: .init(extraJumps: 0),
        state: .airborne,
        jumpsRemaining: 0,
        timeSinceGrounded: 1.0
    )

    controller.jumpPressed = true
    controller.processJump(deltaTime: 0.016, gravityMagnitude: 10, currentVerticalVelocity: -5)

    #expect(controller.jumpExecutedThisFrame == false)
    #expect(controller.jumpVelocity.y == 0)
}

@Test func coyoteTimeAllowsJumpAfterLeavingGround() async throws {
    var controller = CharacterController(
        parameters: .init(coyoteTime: 0.12),
        state: .airborne,
        jumpsRemaining: 1, // Has the initial jump
        timeSinceGrounded: 0.05 // Within coyote time
    )

    controller.jumpPressed = true
    controller.processJump(deltaTime: 0.016, gravityMagnitude: 10, currentVerticalVelocity: -2)

    #expect(controller.jumpExecutedThisFrame == true)
}

@Test func coyoteTimeExpiresCorrectly() async throws {
    var controller = CharacterController(
        parameters: .init(extraJumps: 0, coyoteTime: 0.12),
        state: .airborne,
        jumpsRemaining: 0, // No jumps left (ground jump already consumed by coyote expiry)
        timeSinceGrounded: 0.15 // Past coyote time
    )

    controller.jumpPressed = true
    controller.processJump(deltaTime: 0.016, gravityMagnitude: 10, currentVerticalVelocity: -2)

    // Should not jump because coyote time expired and no jumps remaining
    #expect(controller.jumpExecutedThisFrame == false)
}

@Test func jumpBufferStoresInput() async throws {
    var controller = CharacterController(
        parameters: .init(jumpBufferTime: 0.1),
        state: .airborne,
        jumpsRemaining: 0,
        timeSinceJumpPressed: 999
    )

    // Press jump while airborne with no jumps
    controller.jumpPressed = true
    controller.processJump(deltaTime: 0.016, gravityMagnitude: 10, currentVerticalVelocity: -5)

    // Should have stored the input time
    #expect(controller.timeSinceJumpPressed < 0.02)
}

@Test func jumpBufferExecutesOnLanding() async throws {
    // Test that a buffered jump executes when character becomes grounded
    var controller = CharacterController(
        parameters: .init(jumpBufferTime: 0.1),
        state: .grounded, // Just landed
        jumpsRemaining: 1,
        timeSinceJumpPressed: 0.05 // Jump was pressed 50ms ago (within buffer)
    )

    // Process jump on landing frame - buffer should trigger jump
    controller.processJump(deltaTime: 0.016, gravityMagnitude: 10, currentVerticalVelocity: 0)

    // Should have jumped due to buffered input
    #expect(controller.jumpExecutedThisFrame == true)
    #expect(controller.jumpVelocity.y > 0)
}

@Test func jumpsResetOnLanding() async throws {
    var controller = CharacterController(
        parameters: .init(extraJumps: 2),
        state: .grounded,
        jumpsRemaining: 0
    )

    controller.processJump(deltaTime: 0.016, gravityMagnitude: 10, currentVerticalVelocity: 0)

    // Should reset to 1 + extraJumps
    #expect(controller.jumpsRemaining == 3)
}

@Test func fallGravityMultiplierApplied() async throws {
    let controller = CharacterController(
        parameters: .init(fallGravityMultiplier: 2.0),
        state: .airborne
    )

    // Falling (negative velocity)
    let multiplier = controller.getGravityMultiplier(currentVerticalVelocity: -5)
    #expect(multiplier == 2.0)

    // Rising (positive velocity)
    let risingMultiplier = controller.getGravityMultiplier(currentVerticalVelocity: 5)
    #expect(risingMultiplier == 1.0)
}

@Test func wallJumpPushesAwayFromWall() async throws {
    var controller = CharacterController(
        parameters: .init(
            wallJumpEnabled: true,
            wallJumpForce: SimVec2(x: 8, y: 10)
        ),
        state: .wallSliding,
        jumpsRemaining: 1,
        timeSinceGrounded: 1.0, // Past coyote time so wall jump takes priority
        wallContactNormal: SimVec3(x: 1, y: 0, z: 0) // Wall to the left
    )

    controller.jumpPressed = true
    controller.processJump(deltaTime: 0.016, gravityMagnitude: 10, currentVerticalVelocity: -2)

    #expect(controller.jumpExecutedThisFrame == true)
    #expect(controller.jumpVelocity.x > 0) // Push right (away from wall)
    #expect(controller.jumpVelocity.y > 0) // Upward
}

@Test func wallSlideReducesGravity() async throws {
    let controller = CharacterController(
        parameters: .init(wallJumpEnabled: true),
        state: .wallSliding
    )

    let multiplier = controller.getGravityMultiplier(currentVerticalVelocity: -5)
    #expect(multiplier == 0.5) // Reduced gravity when wall sliding
}

@Test func wallContactDetection() async throws {
    var controller = CharacterController(
        parameters: .init(wallJumpEnabled: true),
        state: .airborne
    )

    // Hit a vertical wall
    controller.updateWallContact(normal: SimVec3(x: 1, y: 0, z: 0))
    #expect(controller.state == .wallSliding)
    #expect(controller.wallContactNormal != nil)

    // Leave the wall
    controller.updateWallContact(normal: nil)
    #expect(controller.state == .airborne)
    #expect(controller.wallContactNormal == nil)
}

@Test func jumpDeterminismWithAllFeatures() async throws {
    func runJumpSimulation() -> EntityState {
        var world = WorldState(parameters: .init(fixedTimeStep: SimTime.seconds(0.016), gravity: SimVec3(x: 0, y: -10, z: 0)))
        world.collisionSpace.addStaticSolid(
            AxisAlignedBounds(center: SimVec3(x: 0, y: 0, z: 0), halfExtents: SimVec3(x: 10, y: 0.5, z: 10)),
            restitution: 0.0
        )

        var entity = spawnDynamicEntity(id: 1, position: SimVec3(x: 0, y: 1, z: 0), velocity: .zero)
        entity.entityState.characterController = CharacterController(
            parameters: .init(
                jumpHeight: 2.0,
                extraJumps: 1,
                jumpCutMultiplier: 0.5,
                coyoteTime: 0.12,
                jumpBufferTime: 0.1,
                fallGravityMultiplier: 1.5
            )
        )
        world.upsert(entity: entity)

        var system = MovementSystem()

        for tick in 0..<180 {
            world.modifyEntity(withID: 1) { entity in
                // Jump at tick 10, release at tick 15, double jump at tick 40
                if tick == 10 {
                    entity.entityState.characterController?.jumpPressed = true
                    entity.entityState.characterController?.jumpHeld = true
                } else if tick == 15 {
                    entity.entityState.characterController?.jumpHeld = false
                } else if tick == 40 {
                    entity.entityState.characterController?.jumpPressed = true
                    entity.entityState.characterController?.jumpHeld = true
                } else if tick == 45 {
                    entity.entityState.characterController?.jumpHeld = false
                }
            }
            system.step(world: &world)
            world.advanceTick()
        }

        return world.entity(withID: 1)!.entityState
    }

    let result1 = runJumpSimulation()
    let result2 = runJumpSimulation()

    #expect(result1 == result2)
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
