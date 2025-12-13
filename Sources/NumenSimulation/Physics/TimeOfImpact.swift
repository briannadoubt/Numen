import Foundation
import NumenCore

// MARK: - Time of Impact

/// Time of Impact (TOI) calculations for continuous collision detection.
/// TOI is the earliest time at which two moving shapes will collide.
public enum TimeOfImpact {
    /// Result of a time of impact query.
    public struct Result: Sendable, Equatable {
        /// Time of first contact in the range [0, maxTime].
        public let time: Float

        /// Contact normal at time of impact (points from A to B).
        public let normal: SimVec3

        /// Contact point at time of impact.
        public let point: SimVec3

        public init(time: Float, normal: SimVec3, point: SimVec3) {
            self.time = time
            self.normal = normal
            self.point = point
        }
    }

    // MARK: - AABB vs AABB (Swept)

    /// Computes time of impact between two moving AABBs.
    ///
    /// Uses the separating axis theorem on the relative motion.
    /// Returns nil if no collision occurs within the time range.
    ///
    /// - Parameters:
    ///   - boundsA: First AABB at time 0.
    ///   - velocityA: Velocity of first AABB.
    ///   - boundsB: Second AABB at time 0.
    ///   - velocityB: Velocity of second AABB.
    ///   - maxTime: Maximum time to check (typically delta time).
    /// - Returns: TOI result if collision occurs, nil otherwise.
    public static func aabbVsAABB(
        _ boundsA: AxisAlignedBounds,
        velocityA: SimVec3,
        _ boundsB: AxisAlignedBounds,
        velocityB: SimVec3,
        maxTime: Float
    ) -> Result? {
        // Relative velocity (B relative to A)
        let relVel = velocityB - velocityA

        // If relative velocity is zero, check static intersection
        if relVel.lengthSquared < SimMath.defaultTolerance * SimMath.defaultTolerance {
            if boundsA.intersects(boundsB) {
                let contactPoint = (boundsA.center + boundsB.center) * 0.5
                return Result(time: 0, normal: SimVec3(x: 0, y: 1, z: 0), point: contactPoint)
            }
            return nil
        }

        // Find entry and exit times for each axis
        var tEntry: Float = 0
        var tExit: Float = maxTime
        var entryAxis = 0
        var entrySign: Float = 1

        for axis in 0..<3 {
            let minA = boundsA.minimum[axis]
            let maxA = boundsA.maximum[axis]
            let minB = boundsB.minimum[axis]
            let maxB = boundsB.maximum[axis]
            let vel = relVel[axis]

            if abs(vel) < SimMath.defaultTolerance {
                // Parallel - check if overlapping on this axis
                if maxA < minB || maxB < minA {
                    return nil // No overlap, no collision possible
                }
            } else {
                // Time to first and last contact on this axis
                let invVel = 1.0 / vel
                var t1 = (minA - maxB) * invVel // A entering from below B
                var t2 = (maxA - minB) * invVel // A exiting above B

                // t1 should be entry time, t2 should be exit time
                var sign: Float = -1
                if t1 > t2 {
                    swap(&t1, &t2)
                    sign = 1
                }

                // Track latest entry and earliest exit
                if t1 > tEntry {
                    tEntry = t1
                    entryAxis = axis
                    entrySign = sign
                }
                if t2 < tExit {
                    tExit = t2
                }

                // If entry is after exit on any axis, no collision
                if tEntry > tExit {
                    return nil
                }
            }
        }

        // Check if collision happens within time range
        if tEntry < 0 || tEntry > maxTime {
            // Already overlapping or collision is in the past/future
            if tEntry < 0 && tExit > 0 && boundsA.intersects(boundsB) {
                // Currently overlapping
                let contactPoint = (boundsA.center + boundsB.center) * 0.5
                return Result(time: 0, normal: SimVec3(x: 0, y: 1, z: 0), point: contactPoint)
            }
            return nil
        }

        // Compute collision normal based on entry axis
        var normal = SimVec3.zero
        normal[entryAxis] = entrySign

        // Compute contact point at time of impact
        let posA = boundsA.center + velocityA * tEntry
        let posB = boundsB.center + velocityB * tEntry
        let contactPoint = (posA + posB) * 0.5

        return Result(time: tEntry, normal: normal, point: contactPoint)
    }

    // MARK: - AABB vs Static AABB

    /// Computes time of impact between a moving AABB and a static AABB.
    ///
    /// - Parameters:
    ///   - movingBounds: Moving AABB at time 0.
    ///   - velocity: Velocity of moving AABB.
    ///   - staticBounds: Static AABB.
    ///   - maxTime: Maximum time to check.
    /// - Returns: TOI result if collision occurs, nil otherwise.
    public static func aabbVsStaticAABB(
        _ movingBounds: AxisAlignedBounds,
        velocity: SimVec3,
        _ staticBounds: AxisAlignedBounds,
        maxTime: Float
    ) -> Result? {
        aabbVsAABB(movingBounds, velocityA: velocity, staticBounds, velocityB: .zero, maxTime: maxTime)
    }

    // MARK: - Sphere vs Sphere

    /// Computes time of impact between two moving spheres.
    ///
    /// Uses analytical quadratic solution for ray-sphere intersection.
    ///
    /// - Parameters:
    ///   - centerA: Center of sphere A at time 0.
    ///   - radiusA: Radius of sphere A.
    ///   - velocityA: Velocity of sphere A.
    ///   - centerB: Center of sphere B at time 0.
    ///   - radiusB: Radius of sphere B.
    ///   - velocityB: Velocity of sphere B.
    ///   - maxTime: Maximum time to check.
    /// - Returns: TOI result if collision occurs, nil otherwise.
    public static func sphereVsSphere(
        centerA: SimVec3,
        radiusA: Float,
        velocityA: SimVec3,
        centerB: SimVec3,
        radiusB: Float,
        velocityB: SimVec3,
        maxTime: Float
    ) -> Result? {
        // Relative motion: treat B as stationary, A moves with relative velocity
        let relVel = velocityA - velocityB
        let relPos = centerA - centerB
        let combinedRadius = radiusA + radiusB

        // Check if already overlapping
        let distSq = relPos.lengthSquared
        if distSq <= combinedRadius * combinedRadius {
            let dist = Float(sqrt(Double(distSq)))
            let normal = dist > SimMath.defaultTolerance ? relPos * (1.0 / dist) : SimVec3(x: 0, y: 1, z: 0)
            let contactPoint = centerB + normal * radiusB
            return Result(time: 0, normal: normal, point: contactPoint)
        }

        // Solve quadratic: |relPos + relVel * t|² = combinedRadius²
        // a*t² + b*t + c = 0
        let a = relVel.lengthSquared
        let b = 2.0 * relPos.dot(relVel)
        let c = distSq - combinedRadius * combinedRadius

        // No relative motion
        if a < SimMath.defaultTolerance * SimMath.defaultTolerance {
            return nil
        }

        let discriminant = b * b - 4.0 * a * c
        if discriminant < 0 {
            return nil // No collision
        }

        let sqrtDisc = Float(sqrt(Double(discriminant)))
        let t1 = (-b - sqrtDisc) / (2.0 * a)
        let t2 = (-b + sqrtDisc) / (2.0 * a)

        // Take earliest positive time within range
        var t: Float
        if t1 >= 0 && t1 <= maxTime {
            t = t1
        } else if t2 >= 0 && t2 <= maxTime {
            t = t2
        } else if t1 < 0 && t2 > maxTime {
            return nil // Passing through but not in time range
        } else {
            return nil
        }

        // Compute collision point and normal at time t
        let posA = centerA + velocityA * t
        let posB = centerB + velocityB * t
        let toA = posA - posB
        let dist = toA.length
        let normal = dist > SimMath.defaultTolerance ? toA * (1.0 / dist) : SimVec3(x: 0, y: 1, z: 0)
        let contactPoint = posB + normal * radiusB

        return Result(time: t, normal: normal, point: contactPoint)
    }

    // MARK: - Sphere vs Plane

    /// Computes time of impact between a moving sphere and a plane.
    ///
    /// - Parameters:
    ///   - center: Center of sphere at time 0.
    ///   - radius: Radius of sphere.
    ///   - velocity: Velocity of sphere.
    ///   - planeNormal: Normal of the plane (must be normalized).
    ///   - planeDistance: Distance from origin to plane along normal.
    ///   - maxTime: Maximum time to check.
    /// - Returns: TOI result if collision occurs, nil otherwise.
    public static func sphereVsPlane(
        center: SimVec3,
        radius: Float,
        velocity: SimVec3,
        planeNormal: SimVec3,
        planeDistance: Float,
        maxTime: Float
    ) -> Result? {
        // Signed distance from sphere center to plane
        let dist = center.dot(planeNormal) - planeDistance

        // Already penetrating
        if abs(dist) <= radius {
            let contactPoint = center - planeNormal * dist
            return Result(time: 0, normal: planeNormal, point: contactPoint)
        }

        // Velocity toward plane
        let velToward = velocity.dot(planeNormal)

        // Moving away from plane or stationary
        if dist > 0 && velToward >= 0 {
            return nil
        }
        if dist < 0 && velToward <= 0 {
            return nil
        }
        // Edge case: already touching plane and not moving toward it
        if abs(velToward) < 1e-10 {
            return nil
        }

        // Time to reach plane surface
        // When above plane: dist + velToward * t = radius
        // When below plane: dist + velToward * t = -radius
        let effectiveRadius = dist > 0 ? radius : -radius
        let t = (effectiveRadius - dist) / velToward

        if t < 0 || t > maxTime {
            return nil
        }

        // Contact point at time t
        let contactPoint = center + velocity * t - planeNormal * effectiveRadius

        return Result(time: t, normal: dist > 0 ? planeNormal : planeNormal * -1, point: contactPoint)
    }

    // MARK: - AABB vs Plane

    /// Computes time of impact between a moving AABB and a plane.
    ///
    /// - Parameters:
    ///   - bounds: AABB at time 0.
    ///   - velocity: Velocity of AABB.
    ///   - planeNormal: Normal of the plane (must be normalized).
    ///   - planeDistance: Distance from origin to plane along normal.
    ///   - maxTime: Maximum time to check.
    /// - Returns: TOI result if collision occurs, nil otherwise.
    public static func aabbVsPlane(
        _ bounds: AxisAlignedBounds,
        velocity: SimVec3,
        planeNormal: SimVec3,
        planeDistance: Float,
        maxTime: Float
    ) -> Result? {
        // Find the corner closest to the plane in the direction of motion
        let halfExtents = bounds.halfExtents
        let center = bounds.center

        // Effective radius along plane normal
        let effectiveRadius = abs(halfExtents.x * planeNormal.x) +
                              abs(halfExtents.y * planeNormal.y) +
                              abs(halfExtents.z * planeNormal.z)

        // Use sphere-plane with effective radius
        return sphereVsPlane(
            center: center,
            radius: effectiveRadius,
            velocity: velocity,
            planeNormal: planeNormal,
            planeDistance: planeDistance,
            maxTime: maxTime
        )
    }
}

// MARK: - Swept Bounds

public extension AxisAlignedBounds {
    /// Creates a bounding box that encompasses the AABB's path over a time interval.
    ///
    /// - Parameters:
    ///   - velocity: Velocity of the AABB.
    ///   - deltaTime: Time interval.
    /// - Returns: Expanded bounds containing the swept volume.
    func swept(velocity: SimVec3, deltaTime: Float) -> AxisAlignedBounds {
        let displacement = velocity * deltaTime

        // Expand in direction of motion
        var newMin = minimum
        var newMax = maximum

        if displacement.x > 0 {
            newMax.x += displacement.x
        } else {
            newMin.x += displacement.x
        }

        if displacement.y > 0 {
            newMax.y += displacement.y
        } else {
            newMin.y += displacement.y
        }

        if displacement.z > 0 {
            newMax.z += displacement.z
        } else {
            newMin.z += displacement.z
        }

        return AxisAlignedBounds(minimum: newMin, maximum: newMax)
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
