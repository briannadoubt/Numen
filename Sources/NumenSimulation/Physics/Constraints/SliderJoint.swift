import Foundation
import NumenCore

// MARK: - Slider Joint

/// A constraint that allows translation along a single axis (prismatic joint).
/// Useful for pistons, drawers, and sliding mechanisms.
public struct SliderJoint: Constraint, Sendable, Hashable {
    public let constraintType: ConstraintType = .slider

    /// Entity ID of the first body (nil for world anchor).
    public let bodyA: EntityID?

    /// Entity ID of the second body.
    public let bodyB: EntityID

    /// Anchor point on body A in local space.
    public let anchorA: SimVec3

    /// Anchor point on body B in local space.
    public let anchorB: SimVec3

    /// Slide axis in body A's local space.
    public let axis: SimVec3

    /// Optional position limits along the axis.
    public let limits: JointLimits?

    /// Optional motor for driving the slider.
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
        axis: SimVec3 = SimVec3(x: 1, y: 0, z: 0),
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
        self.axis = axis.normalized()
        self.limits = limits
        self.motor = motor
        self.breakSettings = breakSettings
        self.isEnabled = isEnabled
        self.biasFactor = SimMath.clamp01(biasFactor)
    }

    /// Creates a horizontal slider (X-axis).
    public static func horizontal(
        bodyA: EntityID?,
        bodyB: EntityID,
        anchorA: SimVec3 = .zero,
        anchorB: SimVec3 = .zero,
        limits: JointLimits? = nil,
        motor: JointMotor? = nil
    ) -> SliderJoint {
        SliderJoint(
            bodyA: bodyA,
            bodyB: bodyB,
            anchorA: anchorA,
            anchorB: anchorB,
            axis: SimVec3(x: 1, y: 0, z: 0),
            limits: limits,
            motor: motor
        )
    }

    /// Creates a vertical slider (Y-axis).
    public static func vertical(
        bodyA: EntityID?,
        bodyB: EntityID,
        anchorA: SimVec3 = .zero,
        anchorB: SimVec3 = .zero,
        limits: JointLimits? = nil,
        motor: JointMotor? = nil
    ) -> SliderJoint {
        SliderJoint(
            bodyA: bodyA,
            bodyB: bodyB,
            anchorA: anchorA,
            anchorB: anchorB,
            axis: SimVec3(x: 0, y: 1, z: 0),
            limits: limits,
            motor: motor
        )
    }

    // MARK: - Slider-Specific

    /// Computes the current position along the slider axis.
    public func currentPosition(stateA: SimTransform, stateB: SimTransform) -> Float {
        let worldA = worldAnchorA(transform: stateA)
        let worldB = worldAnchorB(transform: stateB)
        let worldAxis = stateA.transformDirection(axis)
        let delta = worldB - worldA
        return delta.dot(worldAxis)
    }

    /// Computes the velocity along the slider axis.
    public func slideVelocity(
        velocityA: SimVec3, stateA: SimTransform,
        velocityB: SimVec3, stateB: SimTransform
    ) -> Float {
        let worldAxis = stateA.transformDirection(axis)
        let relativeVelocity = velocityB - velocityA
        return relativeVelocity.dot(worldAxis)
    }

    /// Whether the slider is at its limit.
    public func isAtLimit(stateA: SimTransform, stateB: SimTransform) -> Bool {
        guard let limits else { return false }
        let position = currentPosition(stateA: stateA, stateB: stateB)
        return position <= limits.min + SimMath.defaultTolerance ||
               position >= limits.max - SimMath.defaultTolerance
    }

    // MARK: - Constraint

    public func computeError(stateA: SimTransform, stateB: SimTransform) -> SimVec3 {
        // Position error: only constrain perpendicular to axis
        let worldA = worldAnchorA(transform: stateA)
        let worldB = worldAnchorB(transform: stateB)
        let worldAxis = stateA.transformDirection(axis)
        let delta = worldB - worldA

        // Project out the axis component (allowed motion)
        let axisComponent = worldAxis * delta.dot(worldAxis)
        var error = delta - axisComponent

        // Add limit violation along axis
        if let limits {
            let position = delta.dot(worldAxis)
            let violation = limits.violation(position)
            if abs(violation) > SimMath.defaultTolerance {
                error = error + worldAxis * violation
            }
        }

        return error
    }

    public func computeAngularError(
        stateA: SimTransform, orientationA: SimQuaternion,
        stateB: SimTransform, orientationB: SimQuaternion
    ) -> SimVec3 {
        // Angular constraint: bodies should not rotate relative to each other
        // (slider only allows translation)
        let errorQuat = orientationA.inverse * orientationB
        return SimVec3(x: errorQuat.x, y: errorQuat.y, z: errorQuat.z) * 2.0
    }

    public func computeJacobian(stateA: SimTransform, stateB: SimTransform) -> ConstraintJacobian {
        let worldA = worldAnchorA(transform: stateA)
        let worldB = worldAnchorB(transform: stateB)
        let worldAxis = stateA.transformDirection(axis)
        let delta = worldB - worldA

        // Remove axis component to get perpendicular error
        let axisComponent = worldAxis * delta.dot(worldAxis)
        let perpDelta = delta - axisComponent
        let direction = perpDelta.length > SimMath.defaultTolerance ? perpDelta.normalized() : findPerpendicular(to: worldAxis)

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
            // Motor force applied separately in constraint solver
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

// MARK: - Slider Joint Builder

public extension SliderJoint {
    /// Returns a copy with position limits.
    func withLimits(_ limits: JointLimits) -> SliderJoint {
        SliderJoint(
            bodyA: bodyA,
            bodyB: bodyB,
            anchorA: anchorA,
            anchorB: anchorB,
            axis: axis,
            limits: limits,
            motor: motor,
            breakSettings: breakSettings,
            isEnabled: isEnabled,
            biasFactor: biasFactor
        )
    }

    /// Returns a copy with position limits.
    func withLimits(min: Float, max: Float, softness: Float = 0, bounciness: Float = 0) -> SliderJoint {
        withLimits(JointLimits(min: min, max: max, softness: softness, bounciness: bounciness))
    }

    /// Returns a copy with a motor.
    func withMotor(_ motor: JointMotor) -> SliderJoint {
        SliderJoint(
            bodyA: bodyA,
            bodyB: bodyB,
            anchorA: anchorA,
            anchorB: anchorB,
            axis: axis,
            limits: limits,
            motor: motor,
            breakSettings: breakSettings,
            isEnabled: isEnabled,
            biasFactor: biasFactor
        )
    }

    /// Returns a copy with a motor targeting the specified velocity.
    func withMotor(targetVelocity: Float, maxForce: Float) -> SliderJoint {
        withMotor(JointMotor(targetVelocity: targetVelocity, maxForce: maxForce))
    }

    /// Returns a copy with break settings.
    func breakable(force: Float? = nil, torque: Float? = nil) -> SliderJoint {
        SliderJoint(
            bodyA: bodyA,
            bodyB: bodyB,
            anchorA: anchorA,
            anchorB: anchorB,
            axis: axis,
            limits: limits,
            motor: motor,
            breakSettings: BreakSettings(breakForce: force, breakTorque: torque),
            isEnabled: isEnabled,
            biasFactor: biasFactor
        )
    }
}
