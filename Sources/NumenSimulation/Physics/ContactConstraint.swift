import Foundation
import NumenCore

// MARK: - Contact Constraint

/// A constraint generated from collision detection.
/// Handles non-penetration and friction between two bodies.
public struct ContactConstraint: Sendable {
    /// Entity ID of the first body.
    public let bodyA: EntityID

    /// Entity ID of the second body.
    public let bodyB: EntityID

    /// World-space contact point.
    public let contactPoint: SimVec3

    /// Contact normal (points from A toward B).
    public let normal: SimVec3

    /// Penetration depth (positive when overlapping).
    public let penetration: Float

    /// Restitution coefficient (bounciness).
    public let restitution: Float

    /// Friction coefficient.
    public let friction: Float

    // MARK: - Solver State

    /// Accumulated normal impulse for warm starting.
    public var accumulatedNormalImpulse: Float

    /// Accumulated tangent impulse 1 for friction.
    public var accumulatedTangentImpulse1: Float

    /// Accumulated tangent impulse 2 for friction.
    public var accumulatedTangentImpulse2: Float

    /// First tangent direction (perpendicular to normal).
    public let tangent1: SimVec3

    /// Second tangent direction (perpendicular to normal and tangent1).
    public let tangent2: SimVec3

    /// Bias for position correction (Baumgarte stabilization).
    public var bias: Float

    /// Effective mass for normal impulse calculation.
    public var effectiveMassNormal: Float

    /// Effective mass for tangent1 impulse calculation.
    public var effectiveMassTangent1: Float

    /// Effective mass for tangent2 impulse calculation.
    public var effectiveMassTangent2: Float

    /// Whether this is a new contact (restitution should be applied).
    public var isNew: Bool

    // MARK: - Contact ID

    /// Unique identifier for contact matching across frames.
    public let contactID: ContactID

    public init(
        bodyA: EntityID,
        bodyB: EntityID,
        contactPoint: SimVec3,
        normal: SimVec3,
        penetration: Float,
        restitution: Float = 0.3,
        friction: Float = 0.5
    ) {
        self.bodyA = bodyA
        self.bodyB = bodyB
        self.contactPoint = contactPoint
        self.normal = normal.normalized()
        self.penetration = penetration
        self.restitution = SimMath.clamp01(restitution)
        self.friction = max(0, friction)

        // Compute tangent vectors for friction
        let (t1, t2) = Self.computeTangents(normal: self.normal)
        self.tangent1 = t1
        self.tangent2 = t2

        // Initialize solver state
        self.accumulatedNormalImpulse = 0
        self.accumulatedTangentImpulse1 = 0
        self.accumulatedTangentImpulse2 = 0
        self.bias = 0
        self.effectiveMassNormal = 0
        self.effectiveMassTangent1 = 0
        self.effectiveMassTangent2 = 0
        self.isNew = true

        // Generate contact ID from body IDs and approximate position
        self.contactID = ContactID(
            bodyA: bodyA,
            bodyB: bodyB,
            featureA: Self.hashPosition(contactPoint),
            featureB: Self.hashPosition(contactPoint + normal * penetration)
        )
    }

    /// Creates contact constraints from a contact manifold.
    public static func fromManifold(
        _ manifold: ContactManifold,
        bodyA: EntityID,
        bodyB: EntityID,
        restitution: Float = 0.3,
        friction: Float = 0.5
    ) -> [ContactConstraint] {
        manifold.points.map { point in
            ContactConstraint(
                bodyA: bodyA,
                bodyB: bodyB,
                contactPoint: point.position,
                normal: point.normal,
                penetration: point.depth,
                restitution: restitution,
                friction: friction
            )
        }
    }

    // MARK: - Tangent Computation

    /// Computes two orthogonal tangent vectors perpendicular to the normal.
    private static func computeTangents(normal: SimVec3) -> (SimVec3, SimVec3) {
        // Choose a reference vector that's not parallel to normal
        let reference: SimVec3
        if abs(normal.y) < 0.9 {
            reference = SimVec3(x: 0, y: 1, z: 0)
        } else {
            reference = SimVec3(x: 1, y: 0, z: 0)
        }

        // First tangent: cross product gives perpendicular
        let tangent1 = normal.cross(reference).normalized()

        // Second tangent: perpendicular to both normal and tangent1
        let tangent2 = normal.cross(tangent1).normalized()

        return (tangent1, tangent2)
    }

    // MARK: - Contact ID Helpers

    /// Hashes a position to an integer for contact matching.
    private static func hashPosition(_ position: SimVec3) -> UInt32 {
        // Quantize position to grid cells for stable matching
        let scale: Float = 100.0  // 1cm precision
        let x = Int32(position.x * scale) & 0x3FF  // 10 bits
        let y = Int32(position.y * scale) & 0x3FF
        let z = Int32(position.z * scale) & 0x3FF
        return UInt32(bitPattern: (x << 20) | (y << 10) | z)
    }

    // MARK: - Solver Methods

    /// Prepares the constraint for solving (computes effective masses and bias).
    public mutating func preSolve(
        transformA: SimTransform,
        transformB: SimTransform,
        velocityA: SimVec3,
        angularVelocityA: SimVec3,
        velocityB: SimVec3,
        angularVelocityB: SimVec3,
        inverseMassA: Float,
        inverseInertiaA: Float,
        inverseMassB: Float,
        inverseInertiaB: Float,
        config: SolverConfiguration,
        deltaTime: Float
    ) {
        // Compute relative position from center of mass to contact point
        let rA = contactPoint - transformA.position
        let rB = contactPoint - transformB.position

        // Compute effective mass for normal direction
        effectiveMassNormal = computeEffectiveMass(
            direction: normal,
            rA: rA,
            rB: rB,
            inverseMassA: inverseMassA,
            inverseInertiaA: inverseInertiaA,
            inverseMassB: inverseMassB,
            inverseInertiaB: inverseInertiaB
        )

        // Compute effective mass for tangent directions
        effectiveMassTangent1 = computeEffectiveMass(
            direction: tangent1,
            rA: rA,
            rB: rB,
            inverseMassA: inverseMassA,
            inverseInertiaA: inverseInertiaA,
            inverseMassB: inverseMassB,
            inverseInertiaB: inverseInertiaB
        )

        effectiveMassTangent2 = computeEffectiveMass(
            direction: tangent2,
            rA: rA,
            rB: rB,
            inverseMassA: inverseMassA,
            inverseInertiaA: inverseInertiaA,
            inverseMassB: inverseMassB,
            inverseInertiaB: inverseInertiaB
        )

        // Compute bias for position correction (Baumgarte stabilization)
        let allowedPenetration = max(0, penetration - config.contactSlop)
        bias = config.baumgarte * allowedPenetration / deltaTime

        // Add restitution bias for new contacts
        if isNew {
            let relativeVelocity = computeRelativeVelocity(
                velocityA: velocityA,
                angularVelocityA: angularVelocityA,
                velocityB: velocityB,
                angularVelocityB: angularVelocityB,
                rA: rA,
                rB: rB
            )
            let normalVelocity = relativeVelocity.dot(normal)

            // Only apply restitution if moving toward each other fast enough
            if normalVelocity < -config.restitutionVelocityThreshold {
                bias += -restitution * normalVelocity
            }
        }
    }

    /// Computes effective mass for a direction.
    private func computeEffectiveMass(
        direction: SimVec3,
        rA: SimVec3,
        rB: SimVec3,
        inverseMassA: Float,
        inverseInertiaA: Float,
        inverseMassB: Float,
        inverseInertiaB: Float
    ) -> Float {
        // K = 1/mA + 1/mB + (rA × n)² / IA + (rB × n)² / IB
        let rnA = rA.cross(direction)
        let rnB = rB.cross(direction)

        let k = inverseMassA + inverseMassB +
            inverseInertiaA * rnA.lengthSquared +
            inverseInertiaB * rnB.lengthSquared

        return k > SimMath.defaultTolerance ? 1.0 / k : 0
    }

    /// Computes relative velocity at contact point.
    private func computeRelativeVelocity(
        velocityA: SimVec3,
        angularVelocityA: SimVec3,
        velocityB: SimVec3,
        angularVelocityB: SimVec3,
        rA: SimVec3,
        rB: SimVec3
    ) -> SimVec3 {
        // v = vB + ωB × rB - vA - ωA × rA
        let vAtContactA = velocityA + angularVelocityA.cross(rA)
        let vAtContactB = velocityB + angularVelocityB.cross(rB)
        return vAtContactB - vAtContactA
    }

    /// Solves the velocity constraint, computing impulses to apply.
    public mutating func solveVelocity(
        transformA: SimTransform,
        transformB: SimTransform,
        velocityA: inout SimVec3,
        angularVelocityA: inout SimVec3,
        velocityB: inout SimVec3,
        angularVelocityB: inout SimVec3,
        inverseMassA: Float,
        inverseInertiaA: Float,
        inverseMassB: Float,
        inverseInertiaB: Float,
        config: SolverConfiguration
    ) {
        let rA = contactPoint - transformA.position
        let rB = contactPoint - transformB.position

        // Compute current relative velocity
        let relVel = computeRelativeVelocity(
            velocityA: velocityA,
            angularVelocityA: angularVelocityA,
            velocityB: velocityB,
            angularVelocityB: angularVelocityB,
            rA: rA,
            rB: rB
        )

        // Solve normal constraint
        let normalVel = relVel.dot(normal)
        var normalImpulse = effectiveMassNormal * (-normalVel + bias)

        // Clamp accumulated impulse (contacts can only push, not pull)
        let oldAccumulatedNormal = accumulatedNormalImpulse
        accumulatedNormalImpulse = max(0, accumulatedNormalImpulse + normalImpulse)
        normalImpulse = accumulatedNormalImpulse - oldAccumulatedNormal

        // Clamp to max impulse
        normalImpulse = min(normalImpulse, config.maxImpulse)

        // Apply normal impulse
        let normalImpulseVec = normal * normalImpulse
        applyImpulse(
            impulse: normalImpulseVec,
            rA: rA,
            rB: rB,
            velocityA: &velocityA,
            angularVelocityA: &angularVelocityA,
            velocityB: &velocityB,
            angularVelocityB: &angularVelocityB,
            inverseMassA: inverseMassA,
            inverseInertiaA: inverseInertiaA,
            inverseMassB: inverseMassB,
            inverseInertiaB: inverseInertiaB
        )

        // Solve friction constraints
        // Max friction impulse based on normal impulse
        let maxFriction = friction * accumulatedNormalImpulse

        // Recompute relative velocity after normal impulse
        let relVel2 = computeRelativeVelocity(
            velocityA: velocityA,
            angularVelocityA: angularVelocityA,
            velocityB: velocityB,
            angularVelocityB: angularVelocityB,
            rA: rA,
            rB: rB
        )

        // Tangent 1 friction
        let tangent1Vel = relVel2.dot(tangent1)
        var tangent1Impulse = effectiveMassTangent1 * (-tangent1Vel)

        let oldAccumulatedTangent1 = accumulatedTangentImpulse1
        accumulatedTangentImpulse1 = SimMath.clamp(
            accumulatedTangentImpulse1 + tangent1Impulse,
            min: -maxFriction,
            max: maxFriction
        )
        tangent1Impulse = accumulatedTangentImpulse1 - oldAccumulatedTangent1

        // Apply tangent1 impulse
        let tangent1ImpulseVec = tangent1 * tangent1Impulse
        applyImpulse(
            impulse: tangent1ImpulseVec,
            rA: rA,
            rB: rB,
            velocityA: &velocityA,
            angularVelocityA: &angularVelocityA,
            velocityB: &velocityB,
            angularVelocityB: &angularVelocityB,
            inverseMassA: inverseMassA,
            inverseInertiaA: inverseInertiaA,
            inverseMassB: inverseMassB,
            inverseInertiaB: inverseInertiaB
        )

        // Tangent 2 friction
        let relVel3 = computeRelativeVelocity(
            velocityA: velocityA,
            angularVelocityA: angularVelocityA,
            velocityB: velocityB,
            angularVelocityB: angularVelocityB,
            rA: rA,
            rB: rB
        )
        let tangent2Vel = relVel3.dot(tangent2)
        var tangent2Impulse = effectiveMassTangent2 * (-tangent2Vel)

        let oldAccumulatedTangent2 = accumulatedTangentImpulse2
        accumulatedTangentImpulse2 = SimMath.clamp(
            accumulatedTangentImpulse2 + tangent2Impulse,
            min: -maxFriction,
            max: maxFriction
        )
        tangent2Impulse = accumulatedTangentImpulse2 - oldAccumulatedTangent2

        // Apply tangent2 impulse
        let tangent2ImpulseVec = tangent2 * tangent2Impulse
        applyImpulse(
            impulse: tangent2ImpulseVec,
            rA: rA,
            rB: rB,
            velocityA: &velocityA,
            angularVelocityA: &angularVelocityA,
            velocityB: &velocityB,
            angularVelocityB: &angularVelocityB,
            inverseMassA: inverseMassA,
            inverseInertiaA: inverseInertiaA,
            inverseMassB: inverseMassB,
            inverseInertiaB: inverseInertiaB
        )
    }

    /// Applies an impulse to both bodies.
    private func applyImpulse(
        impulse: SimVec3,
        rA: SimVec3,
        rB: SimVec3,
        velocityA: inout SimVec3,
        angularVelocityA: inout SimVec3,
        velocityB: inout SimVec3,
        angularVelocityB: inout SimVec3,
        inverseMassA: Float,
        inverseInertiaA: Float,
        inverseMassB: Float,
        inverseInertiaB: Float
    ) {
        // Body A: subtract impulse (reaction)
        velocityA = velocityA - impulse * inverseMassA
        angularVelocityA = angularVelocityA - rA.cross(impulse) * inverseInertiaA

        // Body B: add impulse (action)
        velocityB = velocityB + impulse * inverseMassB
        angularVelocityB = angularVelocityB + rB.cross(impulse) * inverseInertiaB
    }

    /// Solves position constraint to reduce penetration.
    public func solvePosition(
        transformA: inout SimTransform,
        transformB: inout SimTransform,
        inverseMassA: Float,
        inverseMassB: Float,
        config: SolverConfiguration
    ) -> Float {
        // Only correct if penetrating beyond slop
        let correction = max(0, penetration - config.contactSlop)
        guard correction > 0 else { return 0 }

        // Compute position correction
        let totalInverseMass = inverseMassA + inverseMassB
        guard totalInverseMass > SimMath.defaultTolerance else { return correction }

        let correctionAmount = correction * config.baumgarte / totalInverseMass

        // Move bodies apart along normal
        transformA.position = transformA.position - normal * (correctionAmount * inverseMassA)
        transformB.position = transformB.position + normal * (correctionAmount * inverseMassB)

        return correction
    }

    /// Applies warm start impulses from previous frame.
    public func applyWarmStart(
        transformA: SimTransform,
        transformB: SimTransform,
        velocityA: inout SimVec3,
        angularVelocityA: inout SimVec3,
        velocityB: inout SimVec3,
        angularVelocityB: inout SimVec3,
        inverseMassA: Float,
        inverseInertiaA: Float,
        inverseMassB: Float,
        inverseInertiaB: Float,
        scale: Float
    ) {
        let rA = contactPoint - transformA.position
        let rB = contactPoint - transformB.position

        // Scale accumulated impulses
        let normalImpulse = accumulatedNormalImpulse * scale
        let tangent1Impulse = accumulatedTangentImpulse1 * scale
        let tangent2Impulse = accumulatedTangentImpulse2 * scale

        // Apply combined impulse
        let totalImpulse = normal * normalImpulse +
            tangent1 * tangent1Impulse +
            tangent2 * tangent2Impulse

        applyImpulse(
            impulse: totalImpulse,
            rA: rA,
            rB: rB,
            velocityA: &velocityA,
            angularVelocityA: &angularVelocityA,
            velocityB: &velocityB,
            angularVelocityB: &angularVelocityB,
            inverseMassA: inverseMassA,
            inverseInertiaA: inverseInertiaA,
            inverseMassB: inverseMassB,
            inverseInertiaB: inverseInertiaB
        )
    }
}

// MARK: - Contact ID

/// Unique identifier for matching contacts across frames.
@frozen
public struct ContactID: Sendable, Hashable {
    public let bodyA: EntityID
    public let bodyB: EntityID
    public let featureA: UInt32
    public let featureB: UInt32

    public init(bodyA: EntityID, bodyB: EntityID, featureA: UInt32, featureB: UInt32) {
        // Ensure consistent ordering for same pair
        if bodyA.rawValue < bodyB.rawValue {
            self.bodyA = bodyA
            self.bodyB = bodyB
            self.featureA = featureA
            self.featureB = featureB
        } else {
            self.bodyA = bodyB
            self.bodyB = bodyA
            self.featureA = featureB
            self.featureB = featureA
        }
    }
}

// MARK: - Contact Cache

/// Cache for warm starting contacts across frames.
public struct ContactCache: Sendable {
    /// Cached impulse data keyed by contact ID.
    public private(set) var cache: [ContactID: CachedContact]

    /// Maximum cache age before eviction.
    public let maxAge: Int

    public init(maxAge: Int = 3) {
        self.cache = [:]
        self.maxAge = maxAge
    }

    /// Stores contact data for warm starting.
    public mutating func store(_ contact: ContactConstraint) {
        cache[contact.contactID] = CachedContact(
            normalImpulse: contact.accumulatedNormalImpulse,
            tangent1Impulse: contact.accumulatedTangentImpulse1,
            tangent2Impulse: contact.accumulatedTangentImpulse2,
            age: 0
        )
    }

    /// Retrieves cached impulse for a contact.
    public func retrieve(for contactID: ContactID) -> CachedContact? {
        cache[contactID]
    }

    /// Ages all entries and removes stale ones.
    public mutating func ageAndPrune() {
        cache = cache.compactMapValues { cached in
            let aged = CachedContact(
                normalImpulse: cached.normalImpulse,
                tangent1Impulse: cached.tangent1Impulse,
                tangent2Impulse: cached.tangent2Impulse,
                age: cached.age + 1
            )
            return aged.age < maxAge ? aged : nil
        }
    }

    /// Clears all cached contacts.
    public mutating func clear() {
        cache.removeAll()
    }
}

/// Cached contact impulse data.
@frozen
public struct CachedContact: Sendable {
    public let normalImpulse: Float
    public let tangent1Impulse: Float
    public let tangent2Impulse: Float
    public let age: Int

    public init(
        normalImpulse: Float,
        tangent1Impulse: Float,
        tangent2Impulse: Float,
        age: Int
    ) {
        self.normalImpulse = normalImpulse
        self.tangent1Impulse = tangent1Impulse
        self.tangent2Impulse = tangent2Impulse
        self.age = age
    }
}

// MARK: - Physics Material Support

public extension ContactConstraint {
    /// Creates a contact constraint using physics materials.
    ///
    /// The materials are combined to determine friction and restitution.
    /// - Parameters:
    ///   - bodyA: Entity ID of the first body.
    ///   - bodyB: Entity ID of the second body.
    ///   - contactPoint: World-space contact point.
    ///   - normal: Contact normal (from A toward B).
    ///   - penetration: Penetration depth.
    ///   - materialA: Physics material of body A.
    ///   - materialB: Physics material of body B.
    init(
        bodyA: EntityID,
        bodyB: EntityID,
        contactPoint: SimVec3,
        normal: SimVec3,
        penetration: Float,
        materialA: PhysicsMaterial,
        materialB: PhysicsMaterial
    ) {
        let combined = PhysicsMaterial.combine(materialA, materialB)
        self.init(
            bodyA: bodyA,
            bodyB: bodyB,
            contactPoint: contactPoint,
            normal: normal,
            penetration: penetration,
            restitution: combined.restitution,
            friction: combined.dynamicFriction
        )
    }

    /// Creates contact constraints from a manifold using physics materials.
    ///
    /// - Parameters:
    ///   - manifold: Contact manifold from collision detection.
    ///   - bodyA: Entity ID of the first body.
    ///   - bodyB: Entity ID of the second body.
    ///   - materialA: Physics material of body A.
    ///   - materialB: Physics material of body B.
    /// - Returns: Array of contact constraints.
    static func fromManifold(
        _ manifold: ContactManifold,
        bodyA: EntityID,
        bodyB: EntityID,
        materialA: PhysicsMaterial,
        materialB: PhysicsMaterial
    ) -> [ContactConstraint] {
        let combined = PhysicsMaterial.combine(materialA, materialB)
        return manifold.points.map { point in
            ContactConstraint(
                bodyA: bodyA,
                bodyB: bodyB,
                contactPoint: point.position,
                normal: point.normal,
                penetration: point.depth,
                restitution: combined.restitution,
                friction: combined.dynamicFriction
            )
        }
    }
}
