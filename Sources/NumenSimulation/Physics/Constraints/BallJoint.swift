import Foundation
import NumenCore

// MARK: - Ball Joint

/// A constraint that allows rotation around a point (3 degrees of freedom).
/// Also known as a spherical joint. Useful for ragdoll shoulders, hips, etc.
public struct BallJoint: Constraint, Sendable, Hashable {
    public let constraintType: ConstraintType = .ball

    /// Entity ID of the first body (nil for world anchor).
    public let bodyA: EntityID?

    /// Entity ID of the second body.
    public let bodyB: EntityID

    /// Anchor point on body A in local space.
    public let anchorA: SimVec3

    /// Anchor point on body B in local space.
    public let anchorB: SimVec3

    /// Optional cone limit for swing angle (radians from the twist axis).
    public let swingLimit: Float?

    /// Optional twist limit around the twist axis.
    public let twistLimits: JointLimits?

    /// Twist axis in body A's local space.
    public let twistAxis: SimVec3

    /// Break settings.
    public let breakSettings: BreakSettings

    /// Whether the constraint is enabled.
    public let isEnabled: Bool

    /// Bias factor for position correction.
    public let biasFactor: Float

    public init(
        bodyA: EntityID?,
        bodyB: EntityID,
        anchorA: SimVec3 = .zero,
        anchorB: SimVec3 = .zero,
        swingLimit: Float? = nil,
        twistLimits: JointLimits? = nil,
        twistAxis: SimVec3 = SimVec3(x: 0, y: 1, z: 0),
        breakSettings: BreakSettings = .unbreakable,
        isEnabled: Bool = true,
        biasFactor: Float = 0.2
    ) {
        self.bodyA = bodyA
        self.bodyB = bodyB
        self.anchorA = anchorA
        self.anchorB = anchorB
        self.swingLimit = swingLimit
        self.twistLimits = twistLimits
        self.twistAxis = twistAxis.normalized()
        self.breakSettings = breakSettings
        self.isEnabled = isEnabled
        self.biasFactor = SimMath.clamp01(biasFactor)
    }

    /// Creates a simple ball joint with no limits.
    public static func simple(
        bodyA: EntityID?,
        bodyB: EntityID,
        anchorA: SimVec3 = .zero,
        anchorB: SimVec3 = .zero
    ) -> BallJoint {
        BallJoint(bodyA: bodyA, bodyB: bodyB, anchorA: anchorA, anchorB: anchorB)
    }

    /// Creates a ball joint suitable for a shoulder.
    /// Typical range: 90-120 degree cone, limited twist.
    public static func shoulder(
        bodyA: EntityID?,
        bodyB: EntityID,
        anchorA: SimVec3 = .zero,
        anchorB: SimVec3 = .zero,
        swingLimit: Float = Float.pi * 0.5,
        twistMin: Float = -Float.pi * 0.5,
        twistMax: Float = Float.pi * 0.5
    ) -> BallJoint {
        BallJoint(
            bodyA: bodyA,
            bodyB: bodyB,
            anchorA: anchorA,
            anchorB: anchorB,
            swingLimit: swingLimit,
            twistLimits: JointLimits(min: twistMin, max: twistMax)
        )
    }

    /// Creates a ball joint suitable for a hip.
    /// Typically more limited than shoulder.
    public static func hip(
        bodyA: EntityID?,
        bodyB: EntityID,
        anchorA: SimVec3 = .zero,
        anchorB: SimVec3 = .zero,
        swingLimit: Float = Float.pi * 0.4,
        twistMin: Float = -Float.pi * 0.25,
        twistMax: Float = Float.pi * 0.25
    ) -> BallJoint {
        BallJoint(
            bodyA: bodyA,
            bodyB: bodyB,
            anchorA: anchorA,
            anchorB: anchorB,
            swingLimit: swingLimit,
            twistLimits: JointLimits(min: twistMin, max: twistMax)
        )
    }

    // MARK: - Ball Joint Specific

    /// Computes the swing angle (angle between twist axes).
    public func swingAngle(orientationA: SimQuaternion, orientationB: SimQuaternion) -> Float {
        let worldAxisA = orientationA.rotate(twistAxis)
        let worldAxisB = orientationB.rotate(twistAxis)
        let dot = SimMath.clamp(worldAxisA.dot(worldAxisB), min: -1, max: 1)
        return acos(dot)
    }

    /// Computes the twist angle around the twist axis.
    public func twistAngle(orientationA: SimQuaternion, orientationB: SimQuaternion) -> Float {
        // Decompose relative rotation into swing and twist
        let relativeRot = orientationA.inverse * orientationB

        // Project rotation onto twist axis
        let twistComponent = SimVec3(x: relativeRot.x, y: relativeRot.y, z: relativeRot.z)
        let projection = twistAxis * twistComponent.dot(twistAxis)

        // Twist quaternion
        let twistW = relativeRot.w
        let twistMag = projection.length
        if twistMag < SimMath.defaultTolerance {
            return 0
        }

        return 2.0 * atan2(twistMag, twistW)
    }

    /// Whether the swing is at its limit.
    public func isSwingAtLimit(orientationA: SimQuaternion, orientationB: SimQuaternion) -> Bool {
        guard let limit = swingLimit else { return false }
        let angle = swingAngle(orientationA: orientationA, orientationB: orientationB)
        return angle >= limit - SimMath.defaultTolerance
    }

    /// Whether the twist is at its limit.
    public func isTwistAtLimit(orientationA: SimQuaternion, orientationB: SimQuaternion) -> Bool {
        guard let limits = twistLimits else { return false }
        let angle = twistAngle(orientationA: orientationA, orientationB: orientationB)
        return angle <= limits.min + SimMath.defaultTolerance ||
               angle >= limits.max - SimMath.defaultTolerance
    }

    // MARK: - Constraint

    public func computeError(stateA: SimTransform, stateB: SimTransform) -> SimVec3 {
        // Position error: anchors should be at same world position
        let worldA = worldAnchorA(transform: stateA)
        let worldB = worldAnchorB(transform: stateB)
        return worldA - worldB
    }

    public func computeAngularError(
        stateA: SimTransform, orientationA: SimQuaternion,
        stateB: SimTransform, orientationB: SimQuaternion
    ) -> SimVec3 {
        var error = SimVec3.zero

        // Swing limit
        if let limit = swingLimit {
            let angle = swingAngle(orientationA: orientationA, orientationB: orientationB)
            if angle > limit {
                // Push back into cone
                let worldAxisA = orientationA.rotate(twistAxis)
                let worldAxisB = orientationB.rotate(twistAxis)
                let swingAxis = worldAxisA.cross(worldAxisB)
                if swingAxis.length > SimMath.defaultTolerance {
                    error = error + swingAxis.normalized() * (angle - limit)
                }
            }
        }

        // Twist limit
        if let limits = twistLimits {
            let angle = twistAngle(orientationA: orientationA, orientationB: orientationB)
            let violation = limits.violation(angle)
            if abs(violation) > SimMath.defaultTolerance {
                let worldTwistAxis = orientationA.rotate(twistAxis)
                error = error + worldTwistAxis * violation
            }
        }

        return error
    }

    public func computeJacobian(stateA: SimTransform, stateB: SimTransform) -> ConstraintJacobian {
        let worldA = worldAnchorA(transform: stateA)
        let worldB = worldAnchorB(transform: stateB)
        let delta = worldB - worldA
        let direction = delta.length > SimMath.defaultTolerance ? delta.normalized() : SimVec3(x: 1, y: 0, z: 0)

        let rA = worldA - stateA.position
        let rB = worldB - stateB.position

        return ConstraintJacobian(
            linearA: direction * -1,
            angularA: rA.cross(direction) * -1,
            linearB: direction,
            angularB: rB.cross(direction)
        )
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
        // Compute relative velocity
        let relativeVelocity =
            jacobian.linearA.dot(velocityA) +
            jacobian.angularA.dot(angularVelocityA) +
            jacobian.linearB.dot(velocityB) +
            jacobian.angularB.dot(angularVelocityB)

        // Effective mass
        let effectiveMass = inverseMassA + inverseMassB +
            inverseInertiaA * jacobian.angularA.lengthSquared +
            inverseInertiaB * jacobian.angularB.lengthSquared

        guard effectiveMass > SimMath.defaultTolerance else {
            return .zero
        }

        // Bias for position correction
        let bias = biasFactor * error.length / deltaTime

        // Impulse magnitude
        let lambda = -(relativeVelocity + bias) / effectiveMass

        let direction = error.length > SimMath.defaultTolerance ? error.normalized() : SimVec3(x: 1, y: 0, z: 0)

        return ConstraintImpulse(
            linearA: direction * lambda * -1,
            angularA: jacobian.angularA * lambda,
            linearB: direction * lambda,
            angularB: jacobian.angularB * lambda * -1
        )
    }
}

// MARK: - Ball Joint Builder

public extension BallJoint {
    /// Returns a copy with a swing limit.
    func withSwingLimit(_ limit: Float) -> BallJoint {
        BallJoint(
            bodyA: bodyA,
            bodyB: bodyB,
            anchorA: anchorA,
            anchorB: anchorB,
            swingLimit: limit,
            twistLimits: twistLimits,
            twistAxis: twistAxis,
            breakSettings: breakSettings,
            isEnabled: isEnabled,
            biasFactor: biasFactor
        )
    }

    /// Returns a copy with a swing limit in degrees.
    func withSwingLimit(degrees: Float) -> BallJoint {
        withSwingLimit(degrees * Float.pi / 180)
    }

    /// Returns a copy with twist limits.
    func withTwistLimits(_ limits: JointLimits) -> BallJoint {
        BallJoint(
            bodyA: bodyA,
            bodyB: bodyB,
            anchorA: anchorA,
            anchorB: anchorB,
            swingLimit: swingLimit,
            twistLimits: limits,
            twistAxis: twistAxis,
            breakSettings: breakSettings,
            isEnabled: isEnabled,
            biasFactor: biasFactor
        )
    }

    /// Returns a copy with twist limits in degrees.
    func withTwistLimits(minDegrees: Float, maxDegrees: Float) -> BallJoint {
        withTwistLimits(.degrees(min: minDegrees, max: maxDegrees))
    }

    /// Returns a copy with break settings.
    func breakable(force: Float? = nil, torque: Float? = nil) -> BallJoint {
        BallJoint(
            bodyA: bodyA,
            bodyB: bodyB,
            anchorA: anchorA,
            anchorB: anchorB,
            swingLimit: swingLimit,
            twistLimits: twistLimits,
            twistAxis: twistAxis,
            breakSettings: BreakSettings(breakForce: force, breakTorque: torque),
            isEnabled: isEnabled,
            biasFactor: biasFactor
        )
    }
}
