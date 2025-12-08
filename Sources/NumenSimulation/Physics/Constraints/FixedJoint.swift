import Foundation
import NumenCore

// MARK: - Fixed Joint

/// A constraint that welds two rigid bodies together.
/// Both position and orientation are locked relative to each other.
public struct FixedJoint: Constraint, Sendable, Hashable {
    public let constraintType: ConstraintType = .fixed

    /// Entity ID of the first body (nil for world anchor).
    public let bodyA: EntityID?

    /// Entity ID of the second body.
    public let bodyB: EntityID

    /// Anchor point on body A in local space.
    public let anchorA: SimVec3

    /// Anchor point on body B in local space.
    public let anchorB: SimVec3

    /// Initial relative orientation of B relative to A.
    public let relativeOrientation: SimQuaternion

    /// Break settings.
    public let breakSettings: BreakSettings

    /// Whether the constraint is enabled.
    public let isEnabled: Bool

    /// Bias factor for position correction (0-1).
    public let biasFactor: Float

    public init(
        bodyA: EntityID?,
        bodyB: EntityID,
        anchorA: SimVec3 = .zero,
        anchorB: SimVec3 = .zero,
        relativeOrientation: SimQuaternion = .identity,
        breakSettings: BreakSettings = .unbreakable,
        isEnabled: Bool = true,
        biasFactor: Float = 0.2
    ) {
        self.bodyA = bodyA
        self.bodyB = bodyB
        self.anchorA = anchorA
        self.anchorB = anchorB
        self.relativeOrientation = relativeOrientation
        self.breakSettings = breakSettings
        self.isEnabled = isEnabled
        self.biasFactor = SimMath.clamp01(biasFactor)
    }

    /// Creates a fixed joint between two entities at their current relative position.
    public static func weld(
        _ bodyA: EntityID?,
        to bodyB: EntityID,
        anchorA: SimVec3 = .zero,
        anchorB: SimVec3 = .zero,
        breakForce: Float? = nil,
        breakTorque: Float? = nil
    ) -> FixedJoint {
        FixedJoint(
            bodyA: bodyA,
            bodyB: bodyB,
            anchorA: anchorA,
            anchorB: anchorB,
            breakSettings: BreakSettings(breakForce: breakForce, breakTorque: breakTorque)
        )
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
        // Angular error: B should maintain relative orientation to A
        let targetOrientation = orientationA * relativeOrientation
        let errorQuat = targetOrientation * orientationB.inverse

        // Extract axis-angle from error quaternion
        // For small errors, the vector part approximates the error
        return SimVec3(x: errorQuat.x, y: errorQuat.y, z: errorQuat.z) * 2.0
    }

    public func computeJacobian(stateA: SimTransform, stateB: SimTransform) -> ConstraintJacobian {
        // For fixed joint, the Jacobian is straightforward:
        // Linear: direction from A to B
        // Angular: cross product of anchor offset

        let worldA = worldAnchorA(transform: stateA)
        let worldB = worldAnchorB(transform: stateB)
        let delta = worldB - worldA
        let direction = delta.length > SimMath.defaultTolerance ? delta.normalized() : SimVec3(x: 1, y: 0, z: 0)

        // Offset from body centers to anchors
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
        // Compute relative velocity at constraint point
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

        // Clamp impulse if needed
        let direction = error.length > SimMath.defaultTolerance ? error.normalized() : SimVec3(x: 1, y: 0, z: 0)

        return ConstraintImpulse(
            linearA: direction * lambda * -1,
            angularA: jacobian.angularA * lambda,
            linearB: direction * lambda,
            angularB: jacobian.angularB * lambda * -1
        )
    }
}
