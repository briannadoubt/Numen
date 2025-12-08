import Foundation
import NumenCore

// MARK: - Capsule Shape

/// A capsule collision shape (cylinder with hemispherical ends).
/// By default oriented along the Y axis (vertical capsule).
@frozen
public struct CapsuleShape: CollisionShape, Sendable, Codable, Hashable {
    /// Radius of the capsule (cylinder and hemispheres).
    public let radius: Float

    /// Height of the cylindrical portion (not including hemispheres).
    /// Total height = cylinderHeight + 2 * radius.
    public let cylinderHeight: Float

    /// Local center offset (relative to transform position).
    public let center: SimVec3

    public var shapeType: ShapeType { .capsule }

    /// Total height including hemispheres.
    public var totalHeight: Float {
        cylinderHeight + 2.0 * radius
    }

    /// Distance from center to each hemisphere center.
    public var halfHeight: Float {
        cylinderHeight * 0.5
    }

    public init(radius: Float, totalHeight: Float, center: SimVec3 = .zero) {
        self.radius = max(0.001, radius)
        self.cylinderHeight = max(0, totalHeight - 2.0 * radius)
        self.center = center
    }

    /// Creates a capsule from radius and cylinder height.
    public init(radius: Float, cylinderHeight: Float, center: SimVec3 = .zero) {
        self.radius = max(0.001, radius)
        self.cylinderHeight = max(0, cylinderHeight)
        self.center = center
    }

    // MARK: - CollisionShape

    public func boundingBox(at transform: SimTransform) -> AxisAlignedBounds {
        let worldCenter = transform.transformPoint(center)

        // For Y-axis rotation, the capsule rotates but remains vertical
        // The bounding box needs to account for the capsule's vertical extent
        let extentX = radius
        let extentY = halfHeight + radius
        let extentZ = radius

        return AxisAlignedBounds(
            center: worldCenter,
            halfExtents: SimVec3(x: extentX, y: extentY, z: extentZ)
        )
    }

    public func support(direction: SimVec3, at transform: SimTransform) -> SimVec3 {
        let worldCenter = transform.transformPoint(center)

        // The capsule's axis is along Y
        // Find which hemisphere is in the direction
        let up = SimVec3(x: 0, y: 1, z: 0)
        let dotUp = direction.dot(up)

        // Center of the hemisphere in the direction
        let hemisphereCenter: SimVec3
        if dotUp >= 0 {
            hemisphereCenter = worldCenter + up * halfHeight
        } else {
            hemisphereCenter = worldCenter - up * halfHeight
        }

        // Support point is on the hemisphere surface
        let normalizedDir = direction.normalized()
        return hemisphereCenter + normalizedDir * radius
    }

    public func contains(point: SimVec3, at transform: SimTransform) -> Bool {
        let worldCenter = transform.transformPoint(center)
        let closest = closestPointOnAxis(to: point, worldCenter: worldCenter)
        let distanceSquared = (point - closest).lengthSquared
        return distanceSquared <= radius * radius + SimMath.defaultTolerance
    }

    public func closestPoint(to point: SimVec3, at transform: SimTransform) -> SimVec3 {
        let worldCenter = transform.transformPoint(center)
        let axisPoint = closestPointOnAxis(to: point, worldCenter: worldCenter)

        let toPoint = point - axisPoint
        let distance = toPoint.length

        if distance < SimMath.defaultTolerance {
            // Point is on the axis, return any surface point
            return axisPoint + SimVec3(x: radius, y: 0, z: 0)
        }

        let direction = toPoint * (1.0 / distance)
        return axisPoint + direction * radius
    }

    // MARK: - Capsule-Specific

    /// Returns the closest point on the capsule's central axis to the given point.
    public func closestPointOnAxis(to point: SimVec3, worldCenter: SimVec3) -> SimVec3 {
        // Project point onto the axis (Y-axis centered at worldCenter)
        let localY = point.y - worldCenter.y

        // Clamp to cylinder extent
        let clampedY = SimMath.clamp(localY, min: -halfHeight, max: halfHeight)

        return SimVec3(x: worldCenter.x, y: worldCenter.y + clampedY, z: worldCenter.z)
    }

    /// Returns the world-space center of the capsule.
    public func worldCenter(at transform: SimTransform) -> SimVec3 {
        transform.transformPoint(center)
    }

    /// Returns the centers of the two hemispheres in world space.
    public func hemisphereCenters(at transform: SimTransform) -> (top: SimVec3, bottom: SimVec3) {
        let worldCenter = transform.transformPoint(center)
        let offset = SimVec3(x: 0, y: halfHeight, z: 0)
        return (top: worldCenter + offset, bottom: worldCenter - offset)
    }

    /// Returns the line segment representing the capsule's axis.
    /// - Returns: (start, end) points of the axis segment.
    public func axisSegment(at transform: SimTransform) -> (start: SimVec3, end: SimVec3) {
        let centers = hemisphereCenters(at: transform)
        return (start: centers.bottom, end: centers.top)
    }
}

// MARK: - Line Segment Utilities

public extension CapsuleShape {
    /// Computes the closest points between two line segments.
    /// - Parameters:
    ///   - p1, q1: First segment endpoints.
    ///   - p2, q2: Second segment endpoints.
    /// - Returns: (closest point on segment 1, closest point on segment 2).
    static func closestPointsBetweenSegments(
        p1: SimVec3, q1: SimVec3,
        p2: SimVec3, q2: SimVec3
    ) -> (SimVec3, SimVec3) {
        let d1 = q1 - p1 // Direction of segment 1
        let d2 = q2 - p2 // Direction of segment 2
        let r = p1 - p2

        let a = d1.dot(d1) // Squared length of segment 1
        let e = d2.dot(d2) // Squared length of segment 2
        let f = d2.dot(r)

        let tolerance = SimMath.defaultTolerance

        var s: Float = 0
        var t: Float = 0

        // Check if either or both segments degenerate into points
        if a <= tolerance && e <= tolerance {
            // Both segments are points
            return (p1, p2)
        }

        if a <= tolerance {
            // First segment is a point
            s = 0
            t = SimMath.clamp01(f / e)
        } else {
            let c = d1.dot(r)
            if e <= tolerance {
                // Second segment is a point
                t = 0
                s = SimMath.clamp01(-c / a)
            } else {
                // General nondegenerate case
                let b = d1.dot(d2)
                let denom = a * e - b * b

                // If segments not parallel, compute closest point on segment 1 to segment 2
                if abs(denom) > tolerance {
                    s = SimMath.clamp01((b * f - c * e) / denom)
                } else {
                    s = 0
                }

                // Compute point on segment 2 closest to S on segment 1
                t = (b * s + f) / e

                // If t is outside [0,1], clamp and recompute s
                if t < 0 {
                    t = 0
                    s = SimMath.clamp01(-c / a)
                } else if t > 1 {
                    t = 1
                    s = SimMath.clamp01((b - c) / a)
                }
            }
        }

        let c1 = p1 + d1 * s
        let c2 = p2 + d2 * t
        return (c1, c2)
    }
}
