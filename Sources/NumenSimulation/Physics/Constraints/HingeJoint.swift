import Foundation
import NumenCore

// MARK: - Hinge Joint

/// A constraint that allows rotation around a single axis.
/// Useful for doors, wheels, and other rotating mechanisms.
public struct HingeJoint: Constraint, Sendable, Hashable {
    public let constraintType: ConstraintType = .hinge

    /// Entity ID of the first body (nil for world anchor).
    public let bodyA: EntityID?

    /// Entity ID of the second body.
    public let bodyB: EntityID

    /// Anchor point on body A in local space.
    public let anchorA: SimVec3

    /// Anchor point on body B in local space.
    public let anchorB: SimVec3

    /// Rotation axis in body A's local space.
    public let axisA: SimVec3

    /// Rotation axis in body B's local space (should align with axisA when constrained).
    public let axisB: SimVec3

    /// Optional angle limits.
    public let limits: JointLimits?

    /// Optional motor.
    public let motor: JointMotor?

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
        axisA: SimVec3 = SimVec3(x: 0, y: 1, z: 0),
        axisB: SimVec3 = SimVec3(x: 0, y: 1, z: 0),
        limits: JointLimits? = nil,
        motor: JointMotor? = nil,
        breakSettings: BreakSettings = .unbreakable,
        isEnabled: Bool = true,
        biasFactor: Float = 0.2
    ) {
        self.bodyA = bodyA
        self.bodyB = bodyB
        self.anchorA = anchorA
        self.anchorB = anchorB
        self.axisA = axisA.normalized()
        self.axisB = axisB.normalized()
        self.limits = limits
        self.motor = motor
        self.breakSettings = breakSettings
        self.isEnabled = isEnabled
        self.biasFactor = SimMath.clamp01(biasFactor)
    }

    /// Creates a Y-axis hinge (vertical door hinge).
    public static func yAxis(
        bodyA: EntityID?,
        bodyB: EntityID,
        anchorA: SimVec3 = .zero,
        anchorB: SimVec3 = .zero,
        limits: JointLimits? = nil,
        motor: JointMotor? = nil
    ) -> HingeJoint {
        HingeJoint(
            bodyA: bodyA,
            bodyB: bodyB,
            anchorA: anchorA,
            anchorB: anchorB,
            axisA: SimVec3(x: 0, y: 1, z: 0),
            axisB: SimVec3(x: 0, y: 1, z: 0),
            limits: limits,
            motor: motor
        )
    }

    /// Creates an X-axis hinge (horizontal wheel axle).
    public static func xAxis(
        bodyA: EntityID?,
        bodyB: EntityID,
        anchorA: SimVec3 = .zero,
        anchorB: SimVec3 = .zero,
        limits: JointLimits? = nil,
        motor: JointMotor? = nil
    ) -> HingeJoint {
        HingeJoint(
            bodyA: bodyA,
            bodyB: bodyB,
            anchorA: anchorA,
            anchorB: anchorB,
            axisA: SimVec3(x: 1, y: 0, z: 0),
            axisB: SimVec3(x: 1, y: 0, z: 0),
            limits: limits,
            motor: motor
        )
    }

    // MARK: - Hinge-Specific

    /// Computes the current angle of the hinge.
    public func currentAngle(orientationA: SimQuaternion, orientationB: SimQuaternion) -> Float {
        // Transform axis to world space
        let worldAxisA = orientationA.rotate(axisA)

        // Find perpendicular axes for angle measurement
        let perpA = findPerpendicular(to: axisA)
        let worldPerpA = orientationA.rotate(perpA)
        let worldPerpB = orientationB.rotate(perpA)

        // Compute angle between perpendicular vectors around the axis
        let dot = worldPerpA.dot(worldPerpB)
        let cross = worldPerpA.cross(worldPerpB)
        let sign = cross.dot(worldAxisA) >= 0 ? Float(1) : Float(-1)

        return sign * acos(SimMath.clamp(dot, min: -1, max: 1))
    }

    /// Computes the angular velocity around the hinge axis.
    public func hingeVelocity(
        angularVelocityA: SimVec3, orientationA: SimQuaternion,
        angularVelocityB: SimVec3, orientationB: SimQuaternion
    ) -> Float {
        let worldAxisA = orientationA.rotate(axisA)
        let relativeAngularVelocity = angularVelocityB - angularVelocityA
        return relativeAngularVelocity.dot(worldAxisA)
    }

    /// Whether the hinge is at its limit.
    public func isAtLimit(orientationA: SimQuaternion, orientationB: SimQuaternion) -> Bool {
        guard let limits else { return false }
        let angle = currentAngle(orientationA: orientationA, orientationB: orientationB)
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
        // Angular error: axes should be parallel
        let worldAxisA = orientationA.rotate(axisA)
        let worldAxisB = orientationB.rotate(axisB)

        // Error is the cross product (zero when parallel)
        let axisError = worldAxisA.cross(worldAxisB)

        // Add limit violation if applicable
        if let limits {
            let angle = currentAngle(orientationA: orientationA, orientationB: orientationB)
            let violation = limits.violation(angle)
            if abs(violation) > SimMath.defaultTolerance {
                // Add angular error to push back within limits
                return axisError + worldAxisA * violation
            }
        }

        return axisError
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

        // Motor contribution (reserved for future implementation)
        let motorImpulse: Float = 0
        if let motor, motor.enabled {
            // Motor torque applied separately in constraint solver
            _ = motor
        }

        // Bias for position correction
        let bias = biasFactor * error.length / deltaTime

        // Impulse magnitude
        let lambda = -(relativeVelocity + bias + motorImpulse) / effectiveMass

        let direction = error.length > SimMath.defaultTolerance ? error.normalized() : SimVec3(x: 1, y: 0, z: 0)

        return ConstraintImpulse(
            linearA: direction * lambda * -1,
            angularA: jacobian.angularA * lambda,
            linearB: direction * lambda,
            angularB: jacobian.angularB * lambda * -1
        )
    }

    // MARK: - Helpers

    /// Finds a vector perpendicular to the given axis.
    private func findPerpendicular(to axis: SimVec3) -> SimVec3 {
        let absX = abs(axis.x)
        let absY = abs(axis.y)
        let absZ = abs(axis.z)

        let other: SimVec3
        if absX <= absY && absX <= absZ {
            other = SimVec3(x: 1, y: 0, z: 0)
        } else if absY <= absX && absY <= absZ {
            other = SimVec3(x: 0, y: 1, z: 0)
        } else {
            other = SimVec3(x: 0, y: 0, z: 1)
        }

        return axis.cross(other).normalized()
    }
}

// MARK: - Hinge Joint Builder

public extension HingeJoint {
    /// Returns a copy with angle limits.
    func withLimits(_ limits: JointLimits) -> HingeJoint {
        HingeJoint(
            bodyA: bodyA,
            bodyB: bodyB,
            anchorA: anchorA,
            anchorB: anchorB,
            axisA: axisA,
            axisB: axisB,
            limits: limits,
            motor: motor,
            breakSettings: breakSettings,
            isEnabled: isEnabled,
            biasFactor: biasFactor
        )
    }

    /// Returns a copy with angle limits in degrees.
    func withLimits(minDegrees: Float, maxDegrees: Float, softness: Float = 0, bounciness: Float = 0) -> HingeJoint {
        withLimits(.degrees(min: minDegrees, max: maxDegrees, softness: softness, bounciness: bounciness))
    }

    /// Returns a copy with a motor.
    func withMotor(_ motor: JointMotor) -> HingeJoint {
        HingeJoint(
            bodyA: bodyA,
            bodyB: bodyB,
            anchorA: anchorA,
            anchorB: anchorB,
            axisA: axisA,
            axisB: axisB,
            limits: limits,
            motor: motor,
            breakSettings: breakSettings,
            isEnabled: isEnabled,
            biasFactor: biasFactor
        )
    }

    /// Returns a copy with a motor targeting the specified velocity.
    func withMotor(targetVelocity: Float, maxForce: Float) -> HingeJoint {
        withMotor(JointMotor(targetVelocity: targetVelocity, maxForce: maxForce))
    }

    /// Returns a copy with break settings.
    func breakable(force: Float? = nil, torque: Float? = nil) -> HingeJoint {
        HingeJoint(
            bodyA: bodyA,
            bodyB: bodyB,
            anchorA: anchorA,
            anchorB: anchorB,
            axisA: axisA,
            axisB: axisB,
            limits: limits,
            motor: motor,
            breakSettings: BreakSettings(breakForce: force, breakTorque: torque),
            isEnabled: isEnabled,
            biasFactor: biasFactor
        )
    }
}
