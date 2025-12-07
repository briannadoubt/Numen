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

    public init(
        walkSpeed: Float = 5.0,
        runSpeed: Float = 10.0,
        acceleration: Float = 50.0,
        deceleration: Float = 50.0,
        airControl: Float = 0.3,
        turnSpeed: Float = 10.0,
        maxSlopeAngle: Float = .pi / 4,
        cameraRelativeMovement: Bool = true
    ) {
        self.walkSpeed = max(0, walkSpeed)
        self.runSpeed = max(0, runSpeed)
        self.acceleration = max(0, acceleration)
        self.deceleration = max(0, deceleration)
        self.airControl = SimMath.clamp01(airControl)
        self.turnSpeed = max(0, turnSpeed)
        self.maxSlopeAngle = SimMath.clamp(maxSlopeAngle, min: 0, max: .pi / 2)
        self.cameraRelativeMovement = cameraRelativeMovement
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

    public init(
        parameters: CharacterControllerParameters = .default,
        state: CharacterMovementState = .grounded,
        movementInput: SimVec2 = .zero,
        isSprinting: Bool = false,
        cameraYaw: Float = 0,
        targetVelocity: SimVec3 = .zero,
        targetYaw: Float = 0
    ) {
        self.parameters = parameters
        self.state = state
        self.movementInput = movementInput
        self.isSprinting = isSprinting
        self.cameraYaw = cameraYaw
        self.targetVelocity = targetVelocity
        self.targetYaw = targetYaw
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
            targetYaw: SimMath.lerpAngle(targetYaw, other.targetYaw, t: clamped)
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
            // Forward (negative Z in world) and right (positive X)
            worldDirection = SimVec3(
                x: normalizedInput.x * cosYaw + normalizedInput.y * sinYaw,
                y: 0,
                z: normalizedInput.x * (-sinYaw) + normalizedInput.y * cosYaw
            )
        } else {
            // Direct world-space input
            worldDirection = SimVec3(x: normalizedInput.x, y: 0, z: normalizedInput.y)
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
    mutating func updateState(isGrounded: Bool, groundNormal: SimVec3?) {
        if isGrounded {
            if let normal = groundNormal {
                // Check slope angle
                let slopeAngle = acos(SimMath.clamp(normal.y, min: -1, max: 1))
                if slopeAngle > parameters.maxSlopeAngle {
                    state = .sliding
                } else {
                    state = .grounded
                }
            } else {
                state = .grounded
            }
        } else {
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
