import Foundation
import NumenCore

// MARK: - CCD Mode

/// Continuous Collision Detection mode for rigid bodies.
@frozen
public enum CCDMode: String, Sendable, Codable, Hashable {
    /// No continuous collision detection.
    case none

    /// Swept volume test only - detects tunneling but doesn't resolve.
    case sweep

    /// Full CCD with speculative contacts and substepping.
    case speculative
}

// MARK: - CCD Configuration

/// Configuration for continuous collision detection on a rigid body.
@frozen
public struct CCDConfiguration: Sendable, Codable, Hashable {
    /// The CCD mode to use.
    public var mode: CCDMode

    /// Velocity threshold above which CCD is enabled.
    /// Objects moving slower than this use discrete collision.
    public var velocityThreshold: Float

    /// Maximum substeps for CCD resolution.
    public var maxSubsteps: Int

    /// Collision skin width for speculative contacts.
    public var skinWidth: Float

    public init(
        mode: CCDMode = .none,
        velocityThreshold: Float = 5.0,
        maxSubsteps: Int = 4,
        skinWidth: Float = 0.01
    ) {
        self.mode = mode
        self.velocityThreshold = max(0.1, velocityThreshold)
        self.maxSubsteps = max(1, min(maxSubsteps, 8))
        self.skinWidth = max(0, skinWidth)
    }

    /// Default CCD configuration (disabled).
    public static let disabled = CCDConfiguration()

    /// Standard CCD configuration for fast-moving objects.
    public static let standard = CCDConfiguration(
        mode: .sweep,
        velocityThreshold: 5.0,
        maxSubsteps: 4
    )

    /// Aggressive CCD configuration for bullets and projectiles.
    public static let projectile = CCDConfiguration(
        mode: .speculative,
        velocityThreshold: 2.0,
        maxSubsteps: 8,
        skinWidth: 0.005
    )
}

// MARK: - Continuous Collision Detection

/// Continuous Collision Detection system for preventing tunneling.
///
/// CCD is used when objects move fast enough that discrete collision
/// detection might miss collisions (tunneling through thin geometry).
public enum ContinuousCollision {

    /// Result of a continuous collision query.
    public struct CollisionResult: Sendable {
        /// Entity ID that had the collision.
        public let entityID: EntityID

        /// Time of impact as fraction of delta time [0, 1].
        public let timeOfImpact: Float

        /// Contact normal at time of impact.
        public let normal: SimVec3

        /// Contact point at time of impact.
        public let contactPoint: SimVec3

        /// The static solid that was hit (if applicable).
        public let solidIndex: Int?

        /// The other entity that was hit (if applicable).
        public let otherEntityID: EntityID?

        public init(
            entityID: EntityID,
            timeOfImpact: Float,
            normal: SimVec3,
            contactPoint: SimVec3,
            solidIndex: Int? = nil,
            otherEntityID: EntityID? = nil
        ) {
            self.entityID = entityID
            self.timeOfImpact = timeOfImpact
            self.normal = normal
            self.contactPoint = contactPoint
            self.solidIndex = solidIndex
            self.otherEntityID = otherEntityID
        }
    }

    // MARK: - Fast-Moving Detection

    /// Determines if an entity needs CCD based on its velocity and configuration.
    ///
    /// - Parameters:
    ///   - velocity: Current velocity.
    ///   - config: CCD configuration.
    ///   - boundingRadius: Approximate radius of the object.
    ///   - deltaTime: Time step.
    /// - Returns: True if CCD should be used.
    public static func needsCCD(
        velocity: SimVec3,
        config: CCDConfiguration,
        boundingRadius: Float,
        deltaTime: Float
    ) -> Bool {
        guard config.mode != .none else { return false }

        let speed = velocity.length

        // Fast check: is velocity above threshold?
        if speed < config.velocityThreshold {
            return false
        }

        // Motion-based check: will the object move more than its radius?
        let displacement = speed * deltaTime
        return displacement > boundingRadius * 0.5
    }

    // MARK: - Entity vs Static Solids

    /// Performs CCD between a moving entity and static solids.
    ///
    /// - Parameters:
    ///   - bounds: Entity bounds at time 0.
    ///   - velocity: Entity velocity.
    ///   - entityID: Entity identifier.
    ///   - solids: Array of static solids to test against.
    ///   - deltaTime: Time step.
    /// - Returns: Earliest collision result, or nil if no collision.
    public static func sweepAgainstSolids(
        bounds: AxisAlignedBounds,
        velocity: SimVec3,
        entityID: EntityID,
        solids: [StaticSolid],
        deltaTime: Float
    ) -> CollisionResult? {
        // Compute swept bounds for broad phase
        let sweptBounds = bounds.swept(velocity: velocity, deltaTime: deltaTime)

        var earliestResult: CollisionResult?
        var earliestTime: Float = deltaTime

        for (index, solid) in solids.enumerated() {
            // Broad phase: check if swept bounds intersect solid
            guard sweptBounds.intersects(solid.bounds) else { continue }

            // Narrow phase: compute exact TOI
            guard let toi = TimeOfImpact.aabbVsStaticAABB(
                bounds,
                velocity: velocity,
                solid.bounds,
                maxTime: deltaTime
            ) else { continue }

            if toi.time < earliestTime {
                earliestTime = toi.time
                earliestResult = CollisionResult(
                    entityID: entityID,
                    timeOfImpact: toi.time / deltaTime,
                    normal: toi.normal,
                    contactPoint: toi.point,
                    solidIndex: index
                )
            }
        }

        return earliestResult
    }

    /// Performs CCD between a moving sphere and static solids.
    ///
    /// - Parameters:
    ///   - center: Sphere center at time 0.
    ///   - radius: Sphere radius.
    ///   - velocity: Sphere velocity.
    ///   - entityID: Entity identifier.
    ///   - solids: Array of static solids to test against.
    ///   - deltaTime: Time step.
    /// - Returns: Earliest collision result, or nil if no collision.
    public static func sweepSphereAgainstSolids(
        center: SimVec3,
        radius: Float,
        velocity: SimVec3,
        entityID: EntityID,
        solids: [StaticSolid],
        deltaTime: Float
    ) -> CollisionResult? {
        // Create bounds for broad phase
        let sphereBounds = AxisAlignedBounds(
            center: center,
            halfExtents: SimVec3(x: radius, y: radius, z: radius)
        )
        let sweptBounds = sphereBounds.swept(velocity: velocity, deltaTime: deltaTime)

        var earliestResult: CollisionResult?
        var earliestTime: Float = deltaTime

        for (index, solid) in solids.enumerated() {
            // Broad phase
            guard sweptBounds.intersects(solid.bounds) else { continue }

            // For sphere vs AABB, we approximate by expanding the AABB by the sphere radius
            // and doing a point vs AABB test
            let expandedBounds = AxisAlignedBounds(
                minimum: solid.bounds.minimum - SimVec3(x: radius, y: radius, z: radius),
                maximum: solid.bounds.maximum + SimVec3(x: radius, y: radius, z: radius)
            )

            // Ray cast from sphere center
            guard let toi = rayVsAABB(
                origin: center,
                direction: velocity.normalized(),
                bounds: expandedBounds,
                maxDistance: velocity.length * deltaTime
            ) else { continue }

            if toi.time < earliestTime {
                earliestTime = toi.time
                earliestResult = CollisionResult(
                    entityID: entityID,
                    timeOfImpact: toi.time / deltaTime,
                    normal: toi.normal,
                    contactPoint: toi.point,
                    solidIndex: index
                )
            }
        }

        return earliestResult
    }

    // MARK: - Entity vs Entity

    /// Performs CCD between two moving entities.
    ///
    /// - Parameters:
    ///   - boundsA: First entity bounds.
    ///   - velocityA: First entity velocity.
    ///   - entityA: First entity ID.
    ///   - boundsB: Second entity bounds.
    ///   - velocityB: Second entity velocity.
    ///   - entityB: Second entity ID.
    ///   - deltaTime: Time step.
    /// - Returns: Collision result for entity A, or nil.
    public static func sweepEntityVsEntity(
        boundsA: AxisAlignedBounds,
        velocityA: SimVec3,
        entityA: EntityID,
        boundsB: AxisAlignedBounds,
        velocityB: SimVec3,
        entityB: EntityID,
        deltaTime: Float
    ) -> CollisionResult? {
        guard let toi = TimeOfImpact.aabbVsAABB(
            boundsA,
            velocityA: velocityA,
            boundsB,
            velocityB: velocityB,
            maxTime: deltaTime
        ) else { return nil }

        return CollisionResult(
            entityID: entityA,
            timeOfImpact: toi.time / deltaTime,
            normal: toi.normal,
            contactPoint: toi.point,
            otherEntityID: entityB
        )
    }

    // MARK: - Substepping

    /// Represents the result of CCD substepping.
    public struct SubstepResult: Sendable {
        /// Final position after CCD resolution.
        public let position: SimVec3

        /// Final velocity (may be modified by collision response).
        public let velocity: SimVec3

        /// All collisions that occurred during substepping.
        public let collisions: [CollisionResult]

        /// Time remaining after all substeps.
        public let remainingTime: Float
    }

    /// Performs CCD with substepping to resolve multiple collisions.
    ///
    /// - Parameters:
    ///   - position: Starting position.
    ///   - velocity: Starting velocity.
    ///   - bounds: Entity bounds.
    ///   - entityID: Entity identifier.
    ///   - solids: Static solids to test against.
    ///   - config: CCD configuration.
    ///   - deltaTime: Total time step.
    ///   - restitution: Bounce coefficient.
    /// - Returns: Substep result with final position and velocity.
    public static func performSubstepping(
        position: SimVec3,
        velocity: SimVec3,
        bounds: AxisAlignedBounds,
        entityID: EntityID,
        solids: [StaticSolid],
        config: CCDConfiguration,
        deltaTime: Float,
        restitution: Float = 0.0
    ) -> SubstepResult {
        var currentPosition = position
        var currentVelocity = velocity
        var currentBounds = bounds
        var remainingTime = deltaTime
        var collisions: [CollisionResult] = []
        var substepCount = 0

        while remainingTime > SimMath.defaultTolerance && substepCount < config.maxSubsteps {
            substepCount += 1

            // Check for collision during this substep
            guard let collision = sweepAgainstSolids(
                bounds: currentBounds,
                velocity: currentVelocity,
                entityID: entityID,
                solids: solids,
                deltaTime: remainingTime
            ) else {
                // No collision, move full remaining distance
                currentPosition = currentPosition + currentVelocity * remainingTime
                currentBounds = AxisAlignedBounds(
                    center: currentPosition,
                    halfExtents: bounds.halfExtents
                )
                remainingTime = 0
                break
            }

            collisions.append(collision)

            // Move to just before collision point
            let safeTime = max(0, collision.timeOfImpact * remainingTime - config.skinWidth / max(currentVelocity.length, 0.001))
            currentPosition = currentPosition + currentVelocity * safeTime
            currentBounds = AxisAlignedBounds(
                center: currentPosition,
                halfExtents: bounds.halfExtents
            )

            // Reflect velocity based on collision normal
            let normalVelocity = currentVelocity.dot(collision.normal) * collision.normal
            let tangentVelocity = currentVelocity - normalVelocity

            // Apply restitution to normal component, keep tangent
            currentVelocity = tangentVelocity - normalVelocity * restitution

            // Update remaining time
            remainingTime -= safeTime
        }

        return SubstepResult(
            position: currentPosition,
            velocity: currentVelocity,
            collisions: collisions,
            remainingTime: remainingTime
        )
    }

    // MARK: - Ray vs AABB

    /// Performs a ray cast against an AABB.
    private static func rayVsAABB(
        origin: SimVec3,
        direction: SimVec3,
        bounds: AxisAlignedBounds,
        maxDistance: Float
    ) -> TimeOfImpact.Result? {
        var tMin: Float = 0
        var tMax: Float = maxDistance
        var hitNormal = SimVec3.zero

        // Check each axis
        for axis in 0..<3 {
            let o = origin[axis]
            let d = direction[axis]
            let minB = bounds.minimum[axis]
            let maxB = bounds.maximum[axis]

            if abs(d) < SimMath.defaultTolerance {
                // Ray parallel to slab
                if o < minB || o > maxB {
                    return nil
                }
            } else {
                let invD = 1.0 / d
                var t1 = (minB - o) * invD
                var t2 = (maxB - o) * invD

                var axisNormal = SimVec3.zero
                axisNormal[axis] = -1

                if t1 > t2 {
                    swap(&t1, &t2)
                    axisNormal[axis] = 1
                }

                if t1 > tMin {
                    tMin = t1
                    hitNormal = axisNormal
                }
                tMax = min(tMax, t2)

                if tMin > tMax {
                    return nil
                }
            }
        }

        let hitPoint = origin + direction * tMin
        return TimeOfImpact.Result(time: tMin, normal: hitNormal, point: hitPoint)
    }
}

// MARK: - SimVec3 Subscript Extension

private extension SimVec3 {
    subscript(index: Int) -> Float {
        get {
            switch index {
            case 0: return x
            case 1: return y
            case 2: return z
            default: fatalError("SimVec3 index out of range")
            }
        }
        set {
            switch index {
            case 0: x = newValue
            case 1: y = newValue
            case 2: z = newValue
            default: fatalError("SimVec3 index out of range")
            }
        }
    }
}
