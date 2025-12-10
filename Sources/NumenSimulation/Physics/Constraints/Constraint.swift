import Foundation
import NumenCore

// MARK: - SimQuaternion Vector Rotation

extension SimQuaternion {
    /// Rotates a vector by this quaternion.
    public func rotate(_ v: SimVec3) -> SimVec3 {
        // q * v * q^-1 using optimized formula
        let qv = SimVec3(x: x, y: y, z: z)
        let uv = qv.cross(v)
        let uuv = qv.cross(uv)
        return v + (uv * w + uuv) * 2.0
    }
}

// MARK: - Constraint Type

/// Identifies the type of physics constraint.
public enum ConstraintType: String, Sendable, Codable, Hashable {
    case fixed
    case hinge
    case ball
    case slider
    case distance
    case spring
}

// MARK: - Joint Limits

/// Defines angular or linear limits for a constraint.
@frozen
public struct JointLimits: Sendable, Codable, Hashable {
    /// Minimum value (angle in radians or distance in units).
    public let min: Float

    /// Maximum value.
    public let max: Float

    /// Softness of the limit (0 = hard, 1 = soft). Affects bounce behavior.
    public let softness: Float

    /// Bounciness when hitting the limit (0 = no bounce, 1 = full bounce).
    public let bounciness: Float

    public init(min: Float, max: Float, softness: Float = 0, bounciness: Float = 0) {
        self.min = min
        self.max = max
        self.softness = SimMath.clamp01(softness)
        self.bounciness = SimMath.clamp01(bounciness)
    }

    /// Creates angle limits in degrees.
    public static func degrees(min: Float, max: Float, softness: Float = 0, bounciness: Float = 0) -> JointLimits {
        JointLimits(
            min: min * Float.pi / 180,
            max: max * Float.pi / 180,
            softness: softness,
            bounciness: bounciness
        )
    }

    /// Checks if a value is within limits.
    public func contains(_ value: Float) -> Bool {
        value >= min && value <= max
    }

    /// Clamps a value to the limits.
    public func clamp(_ value: Float) -> Float {
        SimMath.clamp(value, min: min, max: max)
    }

    /// Returns the violation amount (negative if below min, positive if above max, 0 if within).
    public func violation(_ value: Float) -> Float {
        if value < min {
            return value - min
        } else if value > max {
            return value - max
        }
        return 0
    }
}

// MARK: - Joint Motor

/// Defines a motor for driving a constraint.
@frozen
public struct JointMotor: Sendable, Codable, Hashable {
    /// Target velocity (radians/sec for angular, units/sec for linear).
    public let targetVelocity: Float

    /// Maximum force/torque the motor can apply.
    public let maxForce: Float

    /// Whether the motor is enabled.
    public let enabled: Bool

    public init(targetVelocity: Float, maxForce: Float, enabled: Bool = true) {
        self.targetVelocity = targetVelocity
        self.maxForce = max(0, maxForce)
        self.enabled = enabled
    }

    /// A disabled motor.
    public static let disabled = JointMotor(targetVelocity: 0, maxForce: 0, enabled: false)
}

// MARK: - Break Settings

/// Defines when a constraint breaks.
@frozen
public struct BreakSettings: Sendable, Codable, Hashable {
    /// Force required to break the constraint (nil = unbreakable).
    public let breakForce: Float?

    /// Torque required to break the constraint (nil = unbreakable).
    public let breakTorque: Float?

    public init(breakForce: Float? = nil, breakTorque: Float? = nil) {
        self.breakForce = breakForce
        self.breakTorque = breakTorque
    }

    /// Unbreakable settings.
    public static let unbreakable = BreakSettings()

    /// Checks if the constraint should break given current force and torque.
    public func shouldBreak(force: Float, torque: Float) -> Bool {
        if let breakForce, force >= breakForce {
            return true
        }
        if let breakTorque, torque >= breakTorque {
            return true
        }
        return false
    }
}

// MARK: - Constraint State

/// Runtime state of a constraint.
public struct ConstraintState: Sendable, Codable, Hashable {
    /// Current accumulated impulse for warm starting.
    public var accumulatedImpulse: SimVec3

    /// Current accumulated angular impulse.
    public var accumulatedAngularImpulse: SimVec3

    /// Whether the constraint is broken.
    public var isBroken: Bool

    /// Current force being applied.
    public var currentForce: Float

    /// Current torque being applied.
    public var currentTorque: Float

    public init() {
        self.accumulatedImpulse = .zero
        self.accumulatedAngularImpulse = .zero
        self.isBroken = false
        self.currentForce = 0
        self.currentTorque = 0
    }
}

// MARK: - Constraint Protocol

/// Protocol for physics constraints that connect two rigid bodies.
public protocol Constraint: Sendable {
    /// The type of this constraint.
    var constraintType: ConstraintType { get }

    /// Entity ID of the first body (can be nil for world anchor).
    var bodyA: EntityID? { get }

    /// Entity ID of the second body.
    var bodyB: EntityID { get }

    /// Anchor point on body A in local space.
    var anchorA: SimVec3 { get }

    /// Anchor point on body B in local space.
    var anchorB: SimVec3 { get }

    /// Break settings for this constraint.
    var breakSettings: BreakSettings { get }

    /// Whether this constraint is enabled.
    var isEnabled: Bool { get }

    /// Computes the constraint error (position/orientation violation).
    /// - Parameters:
    ///   - stateA: Transform of body A (or world if nil).
    ///   - stateB: Transform of body B.
    /// - Returns: The constraint error vector.
    func computeError(stateA: SimTransform, stateB: SimTransform) -> SimVec3

    /// Computes the angular constraint error.
    func computeAngularError(
        stateA: SimTransform, orientationA: SimQuaternion,
        stateB: SimTransform, orientationB: SimQuaternion
    ) -> SimVec3

    /// Computes the Jacobian for velocity constraints.
    func computeJacobian(stateA: SimTransform, stateB: SimTransform) -> ConstraintJacobian

    /// Computes the impulse needed to satisfy the constraint.
    func computeImpulse(
        error: SimVec3,
        jacobian: ConstraintJacobian,
        velocityA: SimVec3, angularVelocityA: SimVec3,
        velocityB: SimVec3, angularVelocityB: SimVec3,
        inverseMassA: Float, inverseInertiaA: Float,
        inverseMassB: Float, inverseInertiaB: Float,
        deltaTime: Float
    ) -> ConstraintImpulse
}

// MARK: - Constraint Jacobian

/// Jacobian matrix components for constraint solving.
public struct ConstraintJacobian: Sendable {
    /// Linear component for body A.
    public let linearA: SimVec3

    /// Angular component for body A.
    public let angularA: SimVec3

    /// Linear component for body B.
    public let linearB: SimVec3

    /// Angular component for body B.
    public let angularB: SimVec3

    public init(
        linearA: SimVec3 = .zero,
        angularA: SimVec3 = .zero,
        linearB: SimVec3 = .zero,
        angularB: SimVec3 = .zero
    ) {
        self.linearA = linearA
        self.angularA = angularA
        self.linearB = linearB
        self.angularB = angularB
    }
}

// MARK: - Constraint Impulse

/// Impulse to be applied to satisfy a constraint.
public struct ConstraintImpulse: Sendable {
    /// Linear impulse for body A.
    public let linearA: SimVec3

    /// Angular impulse for body A.
    public let angularA: SimVec3

    /// Linear impulse for body B.
    public let linearB: SimVec3

    /// Angular impulse for body B.
    public let angularB: SimVec3

    public init(
        linearA: SimVec3 = .zero,
        angularA: SimVec3 = .zero,
        linearB: SimVec3 = .zero,
        angularB: SimVec3 = .zero
    ) {
        self.linearA = linearA
        self.angularA = angularA
        self.linearB = linearB
        self.angularB = angularB
    }

    /// Zero impulse.
    public static let zero = ConstraintImpulse()
}

// MARK: - Constraint Helpers

public extension Constraint {
    /// Computes world-space anchor position for body A.
    func worldAnchorA(transform: SimTransform) -> SimVec3 {
        transform.transformPoint(anchorA)
    }

    /// Computes world-space anchor position for body B.
    func worldAnchorB(transform: SimTransform) -> SimVec3 {
        transform.transformPoint(anchorB)
    }

    /// Default angular error (no angular constraint).
    func computeAngularError(
        stateA: SimTransform, orientationA: SimQuaternion,
        stateB: SimTransform, orientationB: SimQuaternion
    ) -> SimVec3 {
        .zero
    }
}

// MARK: - Any Constraint

/// Type-erased wrapper for constraints.
public struct AnyConstraint: Constraint, Sendable {
    private let _constraintType: ConstraintType
    private let _bodyA: EntityID?
    private let _bodyB: EntityID
    private let _anchorA: SimVec3
    private let _anchorB: SimVec3
    private let _breakSettings: BreakSettings
    private let _isEnabled: Bool
    private let _computeError: @Sendable (SimTransform, SimTransform) -> SimVec3
    private let _computeAngularError: @Sendable (SimTransform, SimQuaternion, SimTransform, SimQuaternion) -> SimVec3
    private let _computeJacobian: @Sendable (SimTransform, SimTransform) -> ConstraintJacobian
    private let _computeImpulse: @Sendable (SimVec3, ConstraintJacobian, SimVec3, SimVec3, SimVec3, SimVec3, Float, Float, Float, Float, Float) -> ConstraintImpulse

    public var constraintType: ConstraintType { _constraintType }
    public var bodyA: EntityID? { _bodyA }
    public var bodyB: EntityID { _bodyB }
    public var anchorA: SimVec3 { _anchorA }
    public var anchorB: SimVec3 { _anchorB }
    public var breakSettings: BreakSettings { _breakSettings }
    public var isEnabled: Bool { _isEnabled }

    public init<C: Constraint>(_ constraint: C) {
        _constraintType = constraint.constraintType
        _bodyA = constraint.bodyA
        _bodyB = constraint.bodyB
        _anchorA = constraint.anchorA
        _anchorB = constraint.anchorB
        _breakSettings = constraint.breakSettings
        _isEnabled = constraint.isEnabled
        _computeError = { constraint.computeError(stateA: $0, stateB: $1) }
        _computeAngularError = { constraint.computeAngularError(stateA: $0, orientationA: $1, stateB: $2, orientationB: $3) }
        _computeJacobian = { constraint.computeJacobian(stateA: $0, stateB: $1) }
        _computeImpulse = { error, jacobian, velA, angVelA, velB, angVelB, invMassA, invInertiaA, invMassB, invInertiaB, dt in
            constraint.computeImpulse(
                error: error,
                jacobian: jacobian,
                velocityA: velA, angularVelocityA: angVelA,
                velocityB: velB, angularVelocityB: angVelB,
                inverseMassA: invMassA, inverseInertiaA: invInertiaA,
                inverseMassB: invMassB, inverseInertiaB: invInertiaB,
                deltaTime: dt
            )
        }
    }

    public func computeError(stateA: SimTransform, stateB: SimTransform) -> SimVec3 {
        _computeError(stateA, stateB)
    }

    public func computeAngularError(
        stateA: SimTransform, orientationA: SimQuaternion,
        stateB: SimTransform, orientationB: SimQuaternion
    ) -> SimVec3 {
        _computeAngularError(stateA, orientationA, stateB, orientationB)
    }

    public func computeJacobian(stateA: SimTransform, stateB: SimTransform) -> ConstraintJacobian {
        _computeJacobian(stateA, stateB)
    }

    public func computeImpulse(
        error: SimVec3,
        jacobian: ConstraintJacobian,
        velocityA: SimVec3, angularVelocityA: SimVec3,
        velocityB: SimVec3, angularVelocityB: SimVec3,
        inverseMassA: Float, inverseInertiaA: Float,
        inverseMassB: Float, inverseInertiaB: Float,
        deltaTime: Float
    ) -> ConstraintImpulse {
        _computeImpulse(error, jacobian, velocityA, angularVelocityA, velocityB, angularVelocityB, inverseMassA, inverseInertiaA, inverseMassB, inverseInertiaB, deltaTime)
    }
}
