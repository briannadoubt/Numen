import Foundation
import NumenCore

// MARK: - Distance Joint

/// A constraint that maintains a fixed distance between two anchor points.
/// Can act as a rigid rod (exact distance) or rope (max distance only).
public struct DistanceJoint: Constraint, Sendable, Hashable {
    public let constraintType: ConstraintType = .distance

    /// Entity ID of the first body (nil for world anchor).
    public let bodyA: EntityID?

    /// Entity ID of the second body.
    public let bodyB: EntityID

    /// Anchor point on body A in local space.
    public let anchorA: SimVec3

    /// Anchor point on body B in local space.
    public let anchorB: SimVec3

    /// Target distance between anchors.
    public let distance: Float

    /// Minimum distance (for rope-like behavior, nil = exact distance).
    public let minDistance: Float?

    /// Maximum distance (for chain-like behavior, nil = exact distance).
    public let maxDistance: Float?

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
        distance: Float,
        minDistance: Float? = nil,
        maxDistance: Float? = nil,
        breakSettings: BreakSettings = .unbreakable,
        isEnabled: Bool = true,
        biasFactor: Float = 0.2
    ) {
        self.bodyA = bodyA
        self.bodyB = bodyB
        self.anchorA = anchorA
        self.anchorB = anchorB
        self.distance = max(0, distance)
        self.minDistance = minDistance.map { max(0, $0) }
        self.maxDistance = maxDistance.map { max(0, $0) }
        self.breakSettings = breakSettings
        self.isEnabled = isEnabled
        self.biasFactor = SimMath.clamp01(biasFactor)
    }

    /// Creates a rigid rod constraint (exact distance).
    public static func rod(
        bodyA: EntityID?,
        bodyB: EntityID,
        anchorA: SimVec3 = .zero,
        anchorB: SimVec3 = .zero,
        length: Float
    ) -> DistanceJoint {
        DistanceJoint(
            bodyA: bodyA,
            bodyB: bodyB,
            anchorA: anchorA,
            anchorB: anchorB,
            distance: length
        )
    }

    /// Creates a rope constraint (max distance only, can be shorter).
    public static func rope(
        bodyA: EntityID?,
        bodyB: EntityID,
        anchorA: SimVec3 = .zero,
        anchorB: SimVec3 = .zero,
        maxLength: Float
    ) -> DistanceJoint {
        DistanceJoint(
            bodyA: bodyA,
            bodyB: bodyB,
            anchorA: anchorA,
            anchorB: anchorB,
            distance: maxLength,
            minDistance: 0,
            maxDistance: maxLength
        )
    }

    /// Creates a chain link constraint (min and max distance).
    public static func chain(
        bodyA: EntityID?,
        bodyB: EntityID,
        anchorA: SimVec3 = .zero,
        anchorB: SimVec3 = .zero,
        minLength: Float,
        maxLength: Float
    ) -> DistanceJoint {
        DistanceJoint(
            bodyA: bodyA,
            bodyB: bodyB,
            anchorA: anchorA,
            anchorB: anchorB,
            distance: (minLength + maxLength) * 0.5,
            minDistance: minLength,
            maxDistance: maxLength
        )
    }

    // MARK: - Distance-Specific

    /// Computes the current distance between anchors.
    public func currentDistance(stateA: SimTransform, stateB: SimTransform) -> Float {
        let worldA = worldAnchorA(transform: stateA)
        let worldB = worldAnchorB(transform: stateB)
        return (worldB - worldA).length
    }

    /// Computes the rate of change of distance (closing/separating speed).
    public func distanceVelocity(
        stateA: SimTransform, velocityA: SimVec3,
        stateB: SimTransform, velocityB: SimVec3
    ) -> Float {
        let worldA = worldAnchorA(transform: stateA)
        let worldB = worldAnchorB(transform: stateB)
        let delta = worldB - worldA
        let dist = delta.length
        guard dist > SimMath.defaultTolerance else { return 0 }

        let direction = delta * (1.0 / dist)
        let relativeVelocity = velocityB - velocityA
        return relativeVelocity.dot(direction)
    }

    /// Whether the distance is at a limit.
    public func isAtLimit(stateA: SimTransform, stateB: SimTransform) -> Bool {
        let current = currentDistance(stateA: stateA, stateB: stateB)

        if let minDist = minDistance, current <= minDist + SimMath.defaultTolerance {
            return true
        }
        if let maxDist = maxDistance, current >= maxDist - SimMath.defaultTolerance {
            return true
        }

        // For exact distance (no range), check against target
        if minDistance == nil && maxDistance == nil {
            return abs(current - distance) < SimMath.defaultTolerance
        }

        return false
    }

    /// Whether the constraint is currently active (violated).
    public func isActive(stateA: SimTransform, stateB: SimTransform) -> Bool {
        let current = currentDistance(stateA: stateA, stateB: stateB)

        // Check if outside allowed range
        if let minDist = minDistance, current < minDist - SimMath.defaultTolerance {
            return true
        }
        if let maxDist = maxDistance, current > maxDist + SimMath.defaultTolerance {
            return true
        }

        // For exact distance, always active if not at target
        if minDistance == nil && maxDistance == nil {
            return abs(current - distance) > SimMath.defaultTolerance
        }

        return false
    }

    // MARK: - Constraint

    public func computeError(stateA: SimTransform, stateB: SimTransform) -> SimVec3 {
        let worldA = worldAnchorA(transform: stateA)
        let worldB = worldAnchorB(transform: stateB)
        let delta = worldB - worldA
        let currentDist = delta.length

        guard currentDist > SimMath.defaultTolerance else {
            // Points coincident - pick arbitrary direction
            return SimVec3(x: distance, y: 0, z: 0)
        }

        let direction = delta * (1.0 / currentDist)

        // Compute target distance based on limits
        let targetDist: Float
        if let minDist = minDistance, let maxDist = maxDistance {
            targetDist = SimMath.clamp(currentDist, min: minDist, max: maxDist)
        } else if let minDist = minDistance {
            targetDist = max(currentDist, minDist)
        } else if let maxDist = maxDistance {
            targetDist = min(currentDist, maxDist)
        } else {
            targetDist = distance
        }

        let error = currentDist - targetDist
        return direction * error
    }

    public func computeJacobian(stateA: SimTransform, stateB: SimTransform) -> ConstraintJacobian {
        let worldA = worldAnchorA(transform: stateA)
        let worldB = worldAnchorB(transform: stateB)
        let delta = worldB - worldA
        let dist = delta.length

        let direction: SimVec3
        if dist > SimMath.defaultTolerance {
            direction = delta * (1.0 / dist)
        } else {
            direction = SimVec3(x: 1, y: 0, z: 0)
        }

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
        // Compute relative velocity along constraint direction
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

// MARK: - Distance Joint Builder

public extension DistanceJoint {
    /// Returns a copy with minimum distance constraint.
    func withMinDistance(_ minDist: Float) -> DistanceJoint {
        DistanceJoint(
            bodyA: bodyA,
            bodyB: bodyB,
            anchorA: anchorA,
            anchorB: anchorB,
            distance: distance,
            minDistance: minDist,
            maxDistance: maxDistance,
            breakSettings: breakSettings,
            isEnabled: isEnabled,
            biasFactor: biasFactor
        )
    }

    /// Returns a copy with maximum distance constraint.
    func withMaxDistance(_ maxDist: Float) -> DistanceJoint {
        DistanceJoint(
            bodyA: bodyA,
            bodyB: bodyB,
            anchorA: anchorA,
            anchorB: anchorB,
            distance: distance,
            minDistance: minDistance,
            maxDistance: maxDist,
            breakSettings: breakSettings,
            isEnabled: isEnabled,
            biasFactor: biasFactor
        )
    }

    /// Returns a copy with distance range.
    func withRange(min: Float, max: Float) -> DistanceJoint {
        DistanceJoint(
            bodyA: bodyA,
            bodyB: bodyB,
            anchorA: anchorA,
            anchorB: anchorB,
            distance: (min + max) * 0.5,
            minDistance: min,
            maxDistance: max,
            breakSettings: breakSettings,
            isEnabled: isEnabled,
            biasFactor: biasFactor
        )
    }

    /// Returns a copy with break settings.
    func breakable(force: Float? = nil, torque: Float? = nil) -> DistanceJoint {
        DistanceJoint(
            bodyA: bodyA,
            bodyB: bodyB,
            anchorA: anchorA,
            anchorB: anchorB,
            distance: distance,
            minDistance: minDistance,
            maxDistance: maxDistance,
            breakSettings: BreakSettings(breakForce: force, breakTorque: torque),
            isEnabled: isEnabled,
            biasFactor: biasFactor
        )
    }
}
