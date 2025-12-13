import Foundation
import NumenCore

/// Movement state for a character controller.
/// Determines which movement rules apply this frame.
@frozen
public enum CharacterMovementState: UInt8, Sendable, Codable, Equatable {
    /// Standing on solid ground. Full movement control.
    case grounded = 0
    /// In the air (jumping or falling). Limited movement control via airControl.
    case airborne = 1
    /// Sliding down a steep slope. Reduced control, gravity slides entity down.
    case sliding = 2
    /// Touching a wall while airborne. Can wall-jump (future 12.2).
    case wallSliding = 3
}

/// Configuration parameters for character movement.
/// These values are typically set at entity creation and don't change during gameplay.
@frozen
public struct CharacterControllerParameters: Sendable, Codable, Equatable {
    // MARK: - Movement Parameters

    /// Base horizontal movement speed (units per second).
    public var walkSpeed: Float

    /// Sprint movement speed (units per second). Used when sprint input is active.
    public var runSpeed: Float

    /// How quickly the character accelerates to target speed (units per second squared).
    /// Higher values = snappier movement, lower values = more sluggish.
    public var acceleration: Float

    /// How quickly the character decelerates to stop (units per second squared).
    /// Separate from acceleration for asymmetric feel (e.g., fast start, slow stop).
    public var deceleration: Float

    /// Multiplier for movement control while airborne (0.0 to 1.0).
    /// 0 = no air control (ballistic), 1 = full control like on ground.
    public var airControl: Float

    /// How fast the character can rotate to face movement direction (radians per second).
    public var turnSpeed: Float

    /// Slope angle threshold in radians. Slopes steeper than this cause sliding.
    /// Default ~45 degrees (π/4).
    public var maxSlopeAngle: Float

    /// Whether movement input is interpreted relative to camera facing direction.
    public var cameraRelativeMovement: Bool

    // MARK: - Jump Parameters

    /// Jump height in units. Converted to initial velocity using physics formula.
    /// v = sqrt(2 * g * h) where g is gravity magnitude.
    public var jumpHeight: Float

    /// Number of additional jumps available after leaving ground (0 = single jump, 1 = double jump).
    public var extraJumps: Int

    /// Multiplier applied to upward velocity when jump is released early (0.0 to 1.0).
    /// Lower values = more dramatic short hop. 0.5 is a good starting point.
    public var jumpCutMultiplier: Float

    /// Grace period (seconds) after leaving ground where jump is still allowed.
    /// Typical value: 0.1-0.15 seconds.
    public var coyoteTime: Float

    /// Input buffer window (seconds) where jump input is remembered before landing.
    /// Typical value: 0.1-0.15 seconds.
    public var jumpBufferTime: Float

    /// Gravity multiplier when falling (velocity.y < 0). Makes descent snappier.
    /// 1.0 = normal gravity, 2.0 = falls twice as fast.
    public var fallGravityMultiplier: Float

    /// Whether wall jumping is enabled.
    public var wallJumpEnabled: Bool

    /// Force applied during wall jump (x = away from wall, y = upward).
    /// The x component is applied in the direction away from the wall.
    public var wallJumpForce: SimVec2

    /// Whether wall jump consumes one of the extra jumps.
    public var wallJumpConsumesExtraJump: Bool

    /// Speed at which the character slides down a wall (units per second).
    public var wallSlideSpeed: Float

    // MARK: - Slope & Step Parameters

    /// Maximum height of obstacles the character can step over (units).
    /// Default: 0.3 meters.
    public var maxStepHeight: Float

    /// Maximum distance to snap down to ground when walking over gaps (units).
    /// Prevents bobbing on uneven terrain. Disabled when jumping (upward velocity).
    /// Default: 0.2 meters.
    public var groundSnapDistance: Float

    /// Multiplier for slide speed on steep slopes.
    /// Higher values make the character slide faster.
    public var slideSpeedMultiplier: Float

    // MARK: - Root Motion Parameters

    /// Whether root motion is enabled for this character.
    public var rootMotionEnabled: Bool

    /// Blend factor between physics and root motion (0 = physics, 1 = root motion).
    /// At 0.5, movement is 50% from input and 50% from animation.
    public var rootMotionBlend: Float

    /// Whether root motion translation is applied.
    public var rootMotionTranslation: Bool

    /// Whether root motion rotation is applied.
    public var rootMotionRotation: Bool

    public init(
        walkSpeed: Float = 5.0,
        runSpeed: Float = 10.0,
        acceleration: Float = 50.0,
        deceleration: Float = 50.0,
        airControl: Float = 0.3,
        turnSpeed: Float = 10.0,
        maxSlopeAngle: Float = .pi / 4,
        cameraRelativeMovement: Bool = true,
        jumpHeight: Float = 2.0,
        extraJumps: Int = 0,
        jumpCutMultiplier: Float = 0.5,
        coyoteTime: Float = 0.12,
        jumpBufferTime: Float = 0.1,
        fallGravityMultiplier: Float = 1.5,
        wallJumpEnabled: Bool = false,
        wallJumpForce: SimVec2 = SimVec2(x: 8, y: 10),
        wallJumpConsumesExtraJump: Bool = true,
        wallSlideSpeed: Float = 2.0,
        maxStepHeight: Float = 0.3,
        groundSnapDistance: Float = 0.2,
        slideSpeedMultiplier: Float = 1.5,
        rootMotionEnabled: Bool = false,
        rootMotionBlend: Float = 1.0,
        rootMotionTranslation: Bool = true,
        rootMotionRotation: Bool = true
    ) {
        self.walkSpeed = max(0, walkSpeed)
        self.runSpeed = max(0, runSpeed)
        self.acceleration = max(0, acceleration)
        self.deceleration = max(0, deceleration)
        self.airControl = SimMath.clamp01(airControl)
        self.turnSpeed = max(0, turnSpeed)
        self.maxSlopeAngle = SimMath.clamp(maxSlopeAngle, min: 0, max: .pi / 2)
        self.cameraRelativeMovement = cameraRelativeMovement
        self.jumpHeight = max(0, jumpHeight)
        self.extraJumps = max(0, extraJumps)
        self.jumpCutMultiplier = SimMath.clamp01(jumpCutMultiplier)
        self.coyoteTime = max(0, coyoteTime)
        self.jumpBufferTime = max(0, jumpBufferTime)
        self.fallGravityMultiplier = max(1, fallGravityMultiplier)
        self.wallJumpEnabled = wallJumpEnabled
        self.wallJumpForce = wallJumpForce
        self.wallJumpConsumesExtraJump = wallJumpConsumesExtraJump
        self.wallSlideSpeed = max(0, wallSlideSpeed)
        self.maxStepHeight = max(0, maxStepHeight)
        self.groundSnapDistance = max(0, groundSnapDistance)
        self.slideSpeedMultiplier = max(0, slideSpeedMultiplier)
        self.rootMotionEnabled = rootMotionEnabled
        self.rootMotionBlend = SimMath.clamp01(rootMotionBlend)
        self.rootMotionTranslation = rootMotionTranslation
        self.rootMotionRotation = rootMotionRotation
    }

    public static let `default` = CharacterControllerParameters()
}

/// Runtime state for a character controller.
/// This is the dynamic data that changes each frame.
@frozen
public struct CharacterController: Sendable, Codable, Equatable {
    /// The movement parameters for this character.
    public var parameters: CharacterControllerParameters

    /// Current movement state.
    public var state: CharacterMovementState

    /// Current horizontal movement input (x = strafe, z = forward/back).
    /// Magnitude should be 0-1 from input processing.
    public var movementInput: SimVec2

    /// Whether sprint input is active this frame.
    public var isSprinting: Bool

    /// The camera yaw angle (radians) for camera-relative movement.
    /// Updated each frame from camera state.
    public var cameraYaw: Float

    /// Target horizontal velocity based on input (computed each frame).
    /// Used by the movement system to accelerate toward.
    public var targetVelocity: SimVec3

    /// The facing direction (yaw angle in radians) the character is turning toward.
    public var targetYaw: Float

    // MARK: - Jump State

    /// Whether jump input was pressed this frame.
    public var jumpPressed: Bool

    /// Whether jump input is currently held.
    public var jumpHeld: Bool

    /// Number of jumps remaining (includes initial jump when grounded).
    public var jumpsRemaining: Int

    /// Time since the character left the ground (for coyote time).
    /// Reset to 0 when grounded.
    public var timeSinceGrounded: Float

    /// Time since jump was pressed (for input buffering).
    /// Reset when jump is consumed or expires.
    public var timeSinceJumpPressed: Float

    /// Whether the character is in the rising part of a jump.
    /// Used for variable jump height (cut velocity on release).
    public var isJumpRising: Bool

    /// Direction of wall contact for wall jumping (normalized horizontal).
    /// nil if not touching a wall.
    public var wallContactNormal: SimVec3?

    /// Whether a jump was just executed this frame (for applying velocity).
    public var jumpExecutedThisFrame: Bool

    /// The velocity to apply from the jump (set when jump is executed).
    public var jumpVelocity: SimVec3

    // MARK: - Slope & Step State

    /// Current ground normal from collision detection.
    /// Used for slope calculations.
    public var groundNormal: SimVec3?

    /// Current slope angle in radians (0 = flat, π/2 = vertical).
    /// Computed from groundNormal.
    public var slopeAngle: Float

    /// Whether ground snap should be applied this frame.
    /// Disabled when jumping or moving upward.
    public var shouldApplyGroundSnap: Bool

    /// Whether the character is near an edge (for animation hints).
    public var nearEdge: Bool

    // MARK: - Root Motion State

    /// Root motion velocity to blend with physics this frame.
    /// Set by animation system before movement processing.
    public var rootMotionVelocity: SimVec3

    /// Root motion rotation delta this frame (yaw in radians).
    /// Set by animation system before movement processing.
    public var rootMotionYawDelta: Float

    public init(
        parameters: CharacterControllerParameters = .default,
        state: CharacterMovementState = .grounded,
        movementInput: SimVec2 = .zero,
        isSprinting: Bool = false,
        cameraYaw: Float = 0,
        targetVelocity: SimVec3 = .zero,
        targetYaw: Float = 0,
        jumpPressed: Bool = false,
        jumpHeld: Bool = false,
        jumpsRemaining: Int = 1,
        timeSinceGrounded: Float = 0,
        timeSinceJumpPressed: Float = 999,
        isJumpRising: Bool = false,
        wallContactNormal: SimVec3? = nil,
        jumpExecutedThisFrame: Bool = false,
        jumpVelocity: SimVec3 = .zero,
        groundNormal: SimVec3? = nil,
        slopeAngle: Float = 0,
        shouldApplyGroundSnap: Bool = true,
        nearEdge: Bool = false,
        rootMotionVelocity: SimVec3 = .zero,
        rootMotionYawDelta: Float = 0
    ) {
        self.parameters = parameters
        self.state = state
        self.movementInput = movementInput
        self.isSprinting = isSprinting
        self.cameraYaw = cameraYaw
        self.targetVelocity = targetVelocity
        self.targetYaw = targetYaw
        self.jumpPressed = jumpPressed
        self.jumpHeld = jumpHeld
        self.jumpsRemaining = jumpsRemaining
        self.timeSinceGrounded = timeSinceGrounded
        self.timeSinceJumpPressed = timeSinceJumpPressed
        self.isJumpRising = isJumpRising
        self.wallContactNormal = wallContactNormal
        self.jumpExecutedThisFrame = jumpExecutedThisFrame
        self.jumpVelocity = jumpVelocity
        self.groundNormal = groundNormal
        self.slopeAngle = slopeAngle
        self.shouldApplyGroundSnap = shouldApplyGroundSnap
        self.nearEdge = nearEdge
        self.rootMotionVelocity = rootMotionVelocity
        self.rootMotionYawDelta = rootMotionYawDelta
    }

    /// Interpolate between two character controller states for smooth rendering.
    public func interpolated(to other: CharacterController, t: Float) -> CharacterController {
        let clamped = SimMath.clamp01(t)
        return CharacterController(
            parameters: clamped < 0.5 ? parameters : other.parameters,
            state: clamped < 0.5 ? state : other.state,
            movementInput: movementInput.lerp(to: other.movementInput, t: clamped),
            isSprinting: clamped < 0.5 ? isSprinting : other.isSprinting,
            cameraYaw: SimMath.lerpAngle(cameraYaw, other.cameraYaw, t: clamped),
            targetVelocity: targetVelocity.lerp(to: other.targetVelocity, t: clamped),
            targetYaw: SimMath.lerpAngle(targetYaw, other.targetYaw, t: clamped),
            jumpPressed: clamped < 0.5 ? jumpPressed : other.jumpPressed,
            jumpHeld: clamped < 0.5 ? jumpHeld : other.jumpHeld,
            jumpsRemaining: clamped < 0.5 ? jumpsRemaining : other.jumpsRemaining,
            timeSinceGrounded: timeSinceGrounded + (other.timeSinceGrounded - timeSinceGrounded) * clamped,
            timeSinceJumpPressed: timeSinceJumpPressed + (other.timeSinceJumpPressed - timeSinceJumpPressed) * clamped,
            isJumpRising: clamped < 0.5 ? isJumpRising : other.isJumpRising,
            wallContactNormal: clamped < 0.5 ? wallContactNormal : other.wallContactNormal,
            jumpExecutedThisFrame: clamped < 0.5 ? jumpExecutedThisFrame : other.jumpExecutedThisFrame,
            jumpVelocity: jumpVelocity.lerp(to: other.jumpVelocity, t: clamped),
            groundNormal: clamped < 0.5 ? groundNormal : other.groundNormal,
            slopeAngle: slopeAngle + (other.slopeAngle - slopeAngle) * clamped,
            shouldApplyGroundSnap: clamped < 0.5 ? shouldApplyGroundSnap : other.shouldApplyGroundSnap,
            nearEdge: clamped < 0.5 ? nearEdge : other.nearEdge,
            rootMotionVelocity: rootMotionVelocity.lerp(to: other.rootMotionVelocity, t: clamped),
            rootMotionYawDelta: rootMotionYawDelta + (other.rootMotionYawDelta - rootMotionYawDelta) * clamped
        )
    }
}

// MARK: - Character Movement Processing

public extension CharacterController {
    /// Update target velocity based on current input and state.
    /// Call this each tick before movement integration.
    mutating func updateTargetVelocity() {
        // Get target speed based on sprint state
        let targetSpeed = isSprinting ? parameters.runSpeed : parameters.walkSpeed

        // Handle zero input case
        guard movementInput.x != 0 || movementInput.y != 0 else {
            targetVelocity = .zero
            return
        }

        // Normalize input if magnitude > 1
        var normalizedInput = movementInput
        let inputMagnitude = normalizedInput.length
        if inputMagnitude > 1.0 {
            normalizedInput = normalizedInput * (1.0 / inputMagnitude)
        }

        // Convert input to world-space direction
        // Input: x = strafe (right positive), y = forward (forward positive)
        var worldDirection: SimVec3

        if parameters.cameraRelativeMovement {
            // Rotate input by camera yaw
            let cosYaw = cos(cameraYaw)
            let sinYaw = sin(cameraYaw)
            // Forward is negative Z in world space, right is positive X
            // Input: x = strafe (right positive), y = forward (positive = toward camera look direction)
            worldDirection = SimVec3(
                x: normalizedInput.x * cosYaw - normalizedInput.y * sinYaw,
                y: 0,
                z: normalizedInput.x * (-sinYaw) - normalizedInput.y * cosYaw
            )
        } else {
            // Direct world-space input (forward = negative Z)
            worldDirection = SimVec3(x: normalizedInput.x, y: 0, z: -normalizedInput.y)
        }

        // Apply target speed
        targetVelocity = worldDirection * targetSpeed

        // Update target yaw based on movement direction
        if worldDirection.x != 0 || worldDirection.z != 0 {
            targetYaw = atan2(worldDirection.x, worldDirection.z)
        }
    }

    /// Update movement state based on ground detection.
    /// Call this after collision resolution each tick.
    mutating func updateState(isGrounded: Bool, groundNormal newGroundNormal: SimVec3?) {
        // Store ground normal for slope calculations
        self.groundNormal = newGroundNormal

        if isGrounded {
            if let normal = newGroundNormal {
                // Calculate slope angle from ground normal
                // normal.y = cos(angle), so angle = acos(normal.y)
                slopeAngle = acos(SimMath.clamp(normal.y, min: -1, max: 1))

                if slopeAngle > parameters.maxSlopeAngle {
                    state = .sliding
                } else {
                    state = .grounded
                }
            } else {
                slopeAngle = 0
                state = .grounded
            }
        } else {
            slopeAngle = 0
            // Airborne - could extend to detect wall sliding here
            state = .airborne
        }
    }

    /// Get the effective control multiplier for current state.
    var controlMultiplier: Float {
        switch state {
        case .grounded:
            return 1.0
        case .airborne:
            return parameters.airControl
        case .sliding:
            return 0.2 // Limited control when sliding
        case .wallSliding:
            return 0.1 // Very limited control when wall sliding
        }
    }

    /// Get the effective acceleration for current state (accounting for control).
    var effectiveAcceleration: Float {
        parameters.acceleration * controlMultiplier
    }

    /// Get the effective deceleration for current state.
    var effectiveDeceleration: Float {
        parameters.deceleration * controlMultiplier
    }
}

// MARK: - Jump Processing

public extension CharacterController {
    /// Calculate jump velocity from height using physics formula.
    /// v = sqrt(2 * g * h) where g is gravity magnitude.
    static func jumpVelocityForHeight(_ height: Float, gravity: Float) -> Float {
        let gravityMagnitude = abs(gravity)
        guard gravityMagnitude > 0 else { return 0 }
        return sqrt(2 * gravityMagnitude * height)
    }

    /// Process jump input and update jump state.
    /// Call this each tick with the current gravity magnitude.
    /// - Parameters:
    ///   - deltaTime: Time step in seconds
    ///   - gravityMagnitude: Absolute value of gravity (e.g., 9.81)
    ///   - currentVerticalVelocity: Current Y velocity for variable jump height
    mutating func processJump(
        deltaTime: Float,
        gravityMagnitude: Float,
        currentVerticalVelocity: Float
    ) {
        // Reset frame-specific state
        jumpExecutedThisFrame = false
        jumpVelocity = .zero

        // Update timers
        if state == .grounded {
            timeSinceGrounded = 0
            // Reset jumps when grounded
            jumpsRemaining = 1 + parameters.extraJumps
            isJumpRising = false
        } else {
            timeSinceGrounded += deltaTime
        }

        // Track jump input timing for buffering
        if jumpPressed {
            timeSinceJumpPressed = 0
        } else {
            timeSinceJumpPressed += deltaTime
        }

        // Check if we can jump
        let canCoyoteJump = state != .grounded && timeSinceGrounded <= parameters.coyoteTime && jumpsRemaining > parameters.extraJumps
        let canAirJump = state == .airborne && jumpsRemaining > 0 && timeSinceGrounded > parameters.coyoteTime
        let canGroundJump = state == .grounded
        let canWallJump = state == .wallSliding && parameters.wallJumpEnabled && wallContactNormal != nil

        // Check for buffered jump (input was pressed recently)
        let hasBufferedJump = timeSinceJumpPressed <= parameters.jumpBufferTime

        // Determine if we should execute a jump
        let shouldJump = (jumpPressed || hasBufferedJump) && (canGroundJump || canCoyoteJump || canAirJump || canWallJump)

        if shouldJump {
            executeJump(gravityMagnitude: gravityMagnitude, isWallJump: canWallJump && !canGroundJump && !canCoyoteJump)
        }

        // Handle variable jump height (cut velocity on release)
        if isJumpRising && !jumpHeld && currentVerticalVelocity > 0 {
            // Player released jump while rising - cut the upward velocity
            let cutVelocity = currentVerticalVelocity * parameters.jumpCutMultiplier
            jumpVelocity = SimVec3(x: 0, y: cutVelocity - currentVerticalVelocity, z: 0)
            isJumpRising = false
        }

        // Stop rising state when velocity becomes negative
        if isJumpRising && currentVerticalVelocity <= 0 {
            isJumpRising = false
        }

        // Clear jump pressed flag after processing
        jumpPressed = false
    }

    /// Execute a jump, applying the appropriate velocity.
    private mutating func executeJump(gravityMagnitude: Float, isWallJump: Bool) {
        let jumpSpeed = Self.jumpVelocityForHeight(parameters.jumpHeight, gravity: gravityMagnitude)

        if isWallJump, let wallNormal = wallContactNormal {
            // Wall jump: push away from wall + upward
            let awayDirection = SimVec3(x: wallNormal.x, y: 0, z: wallNormal.z).normalized()
            jumpVelocity = SimVec3(
                x: awayDirection.x * parameters.wallJumpForce.x,
                y: parameters.wallJumpForce.y,
                z: awayDirection.z * parameters.wallJumpForce.x
            )

            // Consume extra jump if configured
            if parameters.wallJumpConsumesExtraJump && jumpsRemaining > 0 {
                jumpsRemaining -= 1
            }
        } else {
            // Normal jump: straight up
            jumpVelocity = SimVec3(x: 0, y: jumpSpeed, z: 0)
            jumpsRemaining -= 1
        }

        jumpExecutedThisFrame = true
        isJumpRising = true
        timeSinceJumpPressed = 999 // Clear buffer
        state = .airborne
        timeSinceGrounded = parameters.coyoteTime + 0.01 // Prevent immediate coyote jump
    }

    /// Update wall contact state from collision detection.
    /// Call this after collision resolution with the wall normal if touching a wall.
    mutating func updateWallContact(normal: SimVec3?) {
        if let normal = normal, parameters.wallJumpEnabled {
            // Only consider horizontal walls for wall sliding
            let horizontalLength = sqrt(normal.x * normal.x + normal.z * normal.z)
            if horizontalLength > 0.5 { // Wall is mostly vertical
                wallContactNormal = SimVec3(x: normal.x, y: 0, z: normal.z).normalized()
                if state == .airborne {
                    state = .wallSliding
                }
            } else {
                wallContactNormal = nil
            }
        } else {
            wallContactNormal = nil
            if state == .wallSliding {
                state = .airborne
            }
        }
    }

    /// Get the gravity multiplier for the current state.
    /// Returns higher multiplier when falling for snappier descent.
    func getGravityMultiplier(currentVerticalVelocity: Float) -> Float {
        // Wall sliding takes priority - reduced gravity for wall cling
        if state == .wallSliding {
            return 0.5
        }
        // Apply fall multiplier when falling
        if currentVerticalVelocity < 0 {
            return parameters.fallGravityMultiplier
        }
        return 1.0
    }

    /// Get the wall slide velocity cap.
    /// Returns the maximum downward velocity when wall sliding.
    var wallSlideMaxFallSpeed: Float {
        -parameters.wallSlideSpeed
    }
}

// MARK: - Slope & Step Processing

public extension CharacterController {
    /// Project horizontal movement onto the slope surface.
    /// Maintains speed when moving along slopes.
    /// - Parameters:
    ///   - velocity: The horizontal velocity to project
    ///   - groundNormal: The ground surface normal
    /// - Returns: Velocity projected onto the slope plane
    func projectVelocityOntoSlope(_ velocity: SimVec3, groundNormal: SimVec3) -> SimVec3 {
        // For flat ground, no projection needed
        guard groundNormal.y < 0.999 else { return velocity }

        // Calculate the slope tangent (horizontal direction of slope)
        // The tangent is perpendicular to the normal in the horizontal plane
        let horizontalVelocity = SimVec3(x: velocity.x, y: 0, z: velocity.z)
        let speed = horizontalVelocity.length
        guard speed > 0.001 else { return velocity }

        // Normalize horizontal direction
        let horizontalDir = horizontalVelocity * (1.0 / speed)

        // Project horizontal direction onto slope plane
        // Formula: v_projected = v - (v · n) * n
        let dotProduct = horizontalDir.x * groundNormal.x + horizontalDir.y * groundNormal.y + horizontalDir.z * groundNormal.z
        var projected = SimVec3(
            x: horizontalDir.x - dotProduct * groundNormal.x,
            y: horizontalDir.y - dotProduct * groundNormal.y,
            z: horizontalDir.z - dotProduct * groundNormal.z
        )

        // Normalize and scale by original speed
        let projectedLength = projected.length
        if projectedLength > 0.001 {
            projected = projected * (speed / projectedLength)
        }

        return projected
    }

    /// Calculate slide velocity for steep slopes.
    /// The character slides down in the direction of steepest descent.
    /// - Parameters:
    ///   - gravity: World gravity vector
    ///   - friction: Surface friction coefficient
    ///   - deltaTime: Time step in seconds
    /// - Returns: Slide velocity to apply
    func calculateSlideVelocity(gravity: SimVec3, friction: Float, deltaTime: Float) -> SimVec3 {
        guard state == .sliding, let normal = groundNormal else { return .zero }

        // Calculate the slide direction (steepest descent on slope)
        // This is the component of gravity parallel to the slope surface
        let gravityDotNormal = gravity.x * normal.x + gravity.y * normal.y + gravity.z * normal.z
        let slideDirection = SimVec3(
            x: gravity.x - gravityDotNormal * normal.x,
            y: gravity.y - gravityDotNormal * normal.y,
            z: gravity.z - gravityDotNormal * normal.z
        )

        // Calculate slide acceleration based on slope steepness and friction
        // steeper slope = more slide force, more friction = less slide
        let slopeFactor = sin(slopeAngle)
        let frictionFactor = 1.0 - SimMath.clamp01(friction)

        // Apply slide speed multiplier
        let slideAcceleration = slideDirection * (slopeFactor * frictionFactor * parameters.slideSpeedMultiplier)

        return slideAcceleration * deltaTime
    }

    /// Check if ground snapping should be applied.
    /// Disabled when jumping or moving significantly upward.
    /// - Parameter verticalVelocity: Current vertical velocity
    mutating func updateGroundSnapState(verticalVelocity: Float) {
        // Disable ground snap when:
        // 1. Jump was just executed
        // 2. Moving significantly upward (jumping/launched)
        // 3. In sliding state (let physics handle it)
        if jumpExecutedThisFrame || verticalVelocity > 1.0 || state == .sliding {
            shouldApplyGroundSnap = false
        } else {
            shouldApplyGroundSnap = true
        }
    }

    /// Get the ground snap distance based on current state.
    /// Returns 0 if ground snap is disabled.
    var effectiveGroundSnapDistance: Float {
        shouldApplyGroundSnap ? parameters.groundSnapDistance : 0
    }

    /// Check if an obstacle height is within step climbing range.
    /// - Parameter height: Height of the obstacle
    /// - Returns: True if the obstacle can be stepped over
    func canStepOver(height: Float) -> Bool {
        height > 0 && height <= parameters.maxStepHeight && state == .grounded
    }
}

// MARK: - Root Motion Processing

public extension CharacterController {
    /// Sets the root motion from an animation delta for this tick.
    ///
    /// Call this after extracting root motion from the animation system
    /// but before movement processing.
    ///
    /// - Parameters:
    ///   - translation: World-space translation delta from animation.
    ///   - yawDelta: Yaw rotation delta from animation (radians).
    ///   - deltaTime: Time step in seconds.
    mutating func setRootMotion(translation: SimVec3, yawDelta: Float, deltaTime: Float) {
        guard parameters.rootMotionEnabled && deltaTime > 0 else {
            rootMotionVelocity = .zero
            rootMotionYawDelta = 0
            return
        }

        // Convert translation delta to velocity
        if parameters.rootMotionTranslation {
            rootMotionVelocity = translation * (1.0 / deltaTime)
        } else {
            rootMotionVelocity = .zero
        }

        // Store rotation delta
        if parameters.rootMotionRotation {
            rootMotionYawDelta = yawDelta
        } else {
            rootMotionYawDelta = 0
        }
    }

    /// Clears root motion state.
    /// Call this at the end of the frame after motion has been applied.
    mutating func clearRootMotion() {
        rootMotionVelocity = .zero
        rootMotionYawDelta = 0
    }

    /// Returns the blended target velocity combining input and root motion.
    ///
    /// - Returns: Velocity blended between input-driven and root motion.
    func blendedTargetVelocity() -> SimVec3 {
        guard parameters.rootMotionEnabled else {
            return targetVelocity
        }

        let blend = parameters.rootMotionBlend

        // At blend 0.0: full physics/input control
        // At blend 1.0: full root motion
        if blend <= 0 {
            return targetVelocity
        } else if blend >= 1.0 {
            return rootMotionVelocity
        } else {
            // Linear blend between input velocity and root motion velocity
            return targetVelocity * (1.0 - blend) + rootMotionVelocity * blend
        }
    }

    /// Returns the blended target yaw combining input and root motion.
    ///
    /// - Returns: Target yaw with root motion rotation applied.
    func blendedTargetYaw(currentYaw: Float) -> Float {
        guard parameters.rootMotionEnabled && parameters.rootMotionRotation else {
            return targetYaw
        }

        let blend = parameters.rootMotionBlend

        if blend <= 0 {
            return targetYaw
        } else if blend >= 1.0 {
            // Full root motion: apply delta to current yaw
            return currentYaw + rootMotionYawDelta
        } else {
            // Blend: interpolate between input-driven yaw and root motion yaw
            let inputContribution = targetYaw
            let rootMotionYaw = currentYaw + rootMotionYawDelta
            return SimMath.lerpAngle(inputContribution, rootMotionYaw, t: blend)
        }
    }

    /// Whether root motion is currently active.
    var isRootMotionActive: Bool {
        parameters.rootMotionEnabled && parameters.rootMotionBlend > 0
    }

    /// Whether root motion should override input for translation.
    var rootMotionOverridesTranslation: Bool {
        parameters.rootMotionEnabled &&
        parameters.rootMotionTranslation &&
        parameters.rootMotionBlend >= 1.0
    }

    /// Whether root motion should override input for rotation.
    var rootMotionOverridesRotation: Bool {
        parameters.rootMotionEnabled &&
        parameters.rootMotionRotation &&
        parameters.rootMotionBlend >= 1.0
    }
}

// MARK: - SimVec2 Helpers

public extension SimVec2 {
    /// Linear interpolation between two vectors.
    func lerp(to other: SimVec2, t: Float) -> SimVec2 {
        SimVec2(
            x: x + (other.x - x) * t,
            y: y + (other.y - y) * t
        )
    }
}

// MARK: - SimMath Angle Helpers

public extension SimMath {
    /// Interpolate between two angles (in radians), taking the shortest path.
    static func lerpAngle(_ from: Float, _ to: Float, t: Float) -> Float {
        var delta = to - from
        // Normalize delta to [-π, π]
        while delta > .pi { delta -= 2 * .pi }
        while delta < -.pi { delta += 2 * .pi }
        return from + delta * t
    }
}
