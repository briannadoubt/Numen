import Foundation
import NumenCore

// MARK: - Spring Joint

/// A constraint that applies spring forces to maintain a target distance.
/// Unlike DistanceJoint, SpringJoint allows stretching with proportional resistance.
public struct SpringJoint: Constraint, Sendable, Hashable {
    public let constraintType: ConstraintType = .spring

    /// Entity ID of the first body (nil for world anchor).
    public let bodyA: EntityID?

    /// Entity ID of the second body.
    public let bodyB: EntityID

    /// Anchor point on body A in local space.
    public let anchorA: SimVec3

    /// Anchor point on body B in local space.
    public let anchorB: SimVec3

    /// Rest length of the spring (natural length with no force).
    public let restLength: Float

    /// Spring stiffness (force per unit extension).
    public let stiffness: Float

    /// Damping coefficient (force per unit velocity).
    public let damping: Float

    /// Minimum length (optional hard limit).
    public let minLength: Float?

    /// Maximum length (optional hard limit).
    public let maxLength: Float?

    /// Break settings.
    public let breakSettings: BreakSettings

    /// Whether the constraint is enabled.
    public let isEnabled: Bool

    public init(
        bodyA: EntityID?,
        bodyB: EntityID,
        anchorA: SimVec3 = .zero,
        anchorB: SimVec3 = .zero,
        restLength: Float,
        stiffness: Float = 100,
        damping: Float = 10,
        minLength: Float? = nil,
        maxLength: Float? = nil,
        breakSettings: BreakSettings = .unbreakable,
        isEnabled: Bool = true
    ) {
        self.bodyA = bodyA
        self.bodyB = bodyB
        self.anchorA = anchorA
        self.anchorB = anchorB
        self.restLength = max(0, restLength)
        self.stiffness = max(0, stiffness)
        self.damping = max(0, damping)
        self.minLength = minLength.map { max(0, $0) }
        self.maxLength = maxLength.map { max(0, $0) }
        self.breakSettings = breakSettings
        self.isEnabled = isEnabled
    }

    /// Creates a soft spring (low stiffness, high damping).
    public static func soft(
        bodyA: EntityID?,
        bodyB: EntityID,
        anchorA: SimVec3 = .zero,
        anchorB: SimVec3 = .zero,
        restLength: Float
    ) -> SpringJoint {
        SpringJoint(
            bodyA: bodyA,
            bodyB: bodyB,
            anchorA: anchorA,
            anchorB: anchorB,
            restLength: restLength,
            stiffness: 50,
            damping: 20
        )
    }

    /// Creates a stiff spring (high stiffness, moderate damping).
    public static func stiff(
        bodyA: EntityID?,
        bodyB: EntityID,
        anchorA: SimVec3 = .zero,
        anchorB: SimVec3 = .zero,
        restLength: Float
    ) -> SpringJoint {
        SpringJoint(
            bodyA: bodyA,
            bodyB: bodyB,
            anchorA: anchorA,
            anchorB: anchorB,
            restLength: restLength,
            stiffness: 500,
            damping: 50
        )
    }

    /// Creates a critically damped spring (no oscillation).
    public static func criticallyDamped(
        bodyA: EntityID?,
        bodyB: EntityID,
        anchorA: SimVec3 = .zero,
        anchorB: SimVec3 = .zero,
        restLength: Float,
        stiffness: Float = 100
    ) -> SpringJoint {
        // Critical damping: c = 2 * sqrt(k * m), assuming m=1 for simplicity
        let criticalDamping = 2.0 * sqrt(stiffness)
        return SpringJoint(
            bodyA: bodyA,
            bodyB: bodyB,
            anchorA: anchorA,
            anchorB: anchorB,
            restLength: restLength,
            stiffness: stiffness,
            damping: criticalDamping
        )
    }

    /// Creates a bungee cord (spring only when extended beyond rest length).
    public static func bungee(
        bodyA: EntityID?,
        bodyB: EntityID,
        anchorA: SimVec3 = .zero,
        anchorB: SimVec3 = .zero,
        restLength: Float,
        stiffness: Float = 100
    ) -> SpringJoint {
        SpringJoint(
            bodyA: bodyA,
            bodyB: bodyB,
            anchorA: anchorA,
            anchorB: anchorB,
            restLength: restLength,
            stiffness: stiffness,
            damping: 5,
            minLength: 0,  // No compression resistance
            maxLength: nil
        )
    }

    // MARK: - Spring-Specific

    /// Computes the current length of the spring.
    public func currentLength(stateA: SimTransform, stateB: SimTransform) -> Float {
        let worldA = worldAnchorA(transform: stateA)
        let worldB = worldAnchorB(transform: stateB)
        return (worldB - worldA).length
    }

    /// Computes the current extension (positive = stretched, negative = compressed).
    public func currentExtension(stateA: SimTransform, stateB: SimTransform) -> Float {
        currentLength(stateA: stateA, stateB: stateB) - restLength
    }

    /// Computes the spring force magnitude (positive = pulling together).
    public func springForce(stateA: SimTransform, stateB: SimTransform) -> Float {
        let ext = currentExtension(stateA: stateA, stateB: stateB)

        // Check hard limits
        if let minLen = minLength {
            let current = restLength + ext
            if current < minLen && ext < 0 {
                return 0 // No compression force beyond minimum
            }
        }

        return stiffness * ext
    }

    /// Computes the damping force magnitude.
    public func dampingForce(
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
        let closingSpeed = relativeVelocity.dot(direction)

        return damping * closingSpeed
    }

    /// Computes the total spring force vector (applied to body B, opposite to body A).
    public func computeForce(
        stateA: SimTransform, velocityA: SimVec3,
        stateB: SimTransform, velocityB: SimVec3
    ) -> SimVec3 {
        let worldA = worldAnchorA(transform: stateA)
        let worldB = worldAnchorB(transform: stateB)
        let delta = worldB - worldA
        let dist = delta.length

        guard dist > SimMath.defaultTolerance else {
            return .zero
        }

        let direction = delta * (1.0 / dist)

        // Spring force (pulls when extended, pushes when compressed)
        let spring = springForce(stateA: stateA, stateB: stateB)

        // Damping force (resists relative motion)
        let damp = dampingForce(stateA: stateA, velocityA: velocityA, stateB: stateB, velocityB: velocityB)

        // Total force on B (toward A when positive)
        let totalForceMagnitude = -(spring + damp)
        return direction * totalForceMagnitude
    }

    /// Whether the spring is at a hard limit.
    public func isAtLimit(stateA: SimTransform, stateB: SimTransform) -> Bool {
        let length = currentLength(stateA: stateA, stateB: stateB)

        if let minLen = minLength, length <= minLen + SimMath.defaultTolerance {
            return true
        }
        if let maxLen = maxLength, length >= maxLen - SimMath.defaultTolerance {
            return true
        }

        return false
    }

    // MARK: - Constraint

    public func computeError(stateA: SimTransform, stateB: SimTransform) -> SimVec3 {
        // For springs, error is proportional to extension (not binary like rigid constraints)
        let worldA = worldAnchorA(transform: stateA)
        let worldB = worldAnchorB(transform: stateB)
        let delta = worldB - worldA
        let dist = delta.length

        guard dist > SimMath.defaultTolerance else {
            return SimVec3(x: restLength, y: 0, z: 0)
        }

        let direction = delta * (1.0 / dist)

        // Check hard limits
        if let minLen = minLength, dist < minLen {
            return direction * (dist - minLen)
        }
        if let maxLen = maxLength, dist > maxLen {
            return direction * (dist - maxLen)
        }

        // Soft constraint - return extension as "error" for spring behavior
        let extension_ = dist - restLength
        return direction * extension_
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

        // Spring-damper impulse
        let extension_ = error.length
        let springImpulse = stiffness * extension_ * deltaTime
        let dampingImpulse = damping * relativeVelocity * deltaTime

        // Total impulse (clamped by effective mass)
        let lambda = -(springImpulse + dampingImpulse) / effectiveMass

        let direction = error.length > SimMath.defaultTolerance ? error.normalized() : SimVec3(x: 1, y: 0, z: 0)

        return ConstraintImpulse(
            linearA: direction * lambda * -1,
            angularA: jacobian.angularA * lambda,
            linearB: direction * lambda,
            angularB: jacobian.angularB * lambda * -1
        )
    }
}

// MARK: - Spring Joint Builder

public extension SpringJoint {
    /// Returns a copy with different stiffness.
    func withStiffness(_ k: Float) -> SpringJoint {
        SpringJoint(
            bodyA: bodyA,
            bodyB: bodyB,
            anchorA: anchorA,
            anchorB: anchorB,
            restLength: restLength,
            stiffness: k,
            damping: damping,
            minLength: minLength,
            maxLength: maxLength,
            breakSettings: breakSettings,
            isEnabled: isEnabled
        )
    }

    /// Returns a copy with different damping.
    func withDamping(_ c: Float) -> SpringJoint {
        SpringJoint(
            bodyA: bodyA,
            bodyB: bodyB,
            anchorA: anchorA,
            anchorB: anchorB,
            restLength: restLength,
            stiffness: stiffness,
            damping: c,
            minLength: minLength,
            maxLength: maxLength,
            breakSettings: breakSettings,
            isEnabled: isEnabled
        )
    }

    /// Returns a copy with length limits.
    func withLimits(min: Float? = nil, max: Float? = nil) -> SpringJoint {
        SpringJoint(
            bodyA: bodyA,
            bodyB: bodyB,
            anchorA: anchorA,
            anchorB: anchorB,
            restLength: restLength,
            stiffness: stiffness,
            damping: damping,
            minLength: min,
            maxLength: max,
            breakSettings: breakSettings,
            isEnabled: isEnabled
        )
    }

    /// Returns a copy with break settings.
    func breakable(force: Float? = nil, torque: Float? = nil) -> SpringJoint {
        SpringJoint(
            bodyA: bodyA,
            bodyB: bodyB,
            anchorA: anchorA,
            anchorB: anchorB,
            restLength: restLength,
            stiffness: stiffness,
            damping: damping,
            minLength: minLength,
            maxLength: maxLength,
            breakSettings: BreakSettings(breakForce: force, breakTorque: torque),
            isEnabled: isEnabled
        )
    }
}
