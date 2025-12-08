import Foundation
import NumenCore

// MARK: - Plane Shape

/// An infinite plane collision shape defined by normal and distance from origin.
/// The plane equation is: normal · point = distance
@frozen
public struct PlaneShape: CollisionShape, Sendable, Codable, Hashable {
    /// Normal vector of the plane (should be normalized).
    public let normal: SimVec3

    /// Distance from origin along the normal.
    /// Positive means the plane is in front of the origin.
    public let distance: Float

    public var shapeType: ShapeType { .plane }

    public init(normal: SimVec3, distance: Float) {
        let len = normal.length
        if len > SimMath.defaultTolerance {
            self.normal = normal * (1.0 / len)
        } else {
            self.normal = SimVec3(x: 0, y: 1, z: 0) // Default to up
        }
        self.distance = distance
    }

    /// Creates a plane from a normal and a point on the plane.
    public init(normal: SimVec3, point: SimVec3) {
        let normalizedNormal: SimVec3
        let len = normal.length
        if len > SimMath.defaultTolerance {
            normalizedNormal = normal * (1.0 / len)
        } else {
            normalizedNormal = SimVec3(x: 0, y: 1, z: 0)
        }
        self.normal = normalizedNormal
        self.distance = normalizedNormal.dot(point)
    }

    /// Creates a horizontal ground plane at the given height.
    public static func ground(height: Float = 0) -> PlaneShape {
        PlaneShape(normal: SimVec3(x: 0, y: 1, z: 0), distance: height)
    }

    // MARK: - CollisionShape

    public func boundingBox(at transform: SimTransform) -> AxisAlignedBounds {
        // Infinite plane has infinite bounds
        // Return a very large box for broad phase (won't be culled)
        let huge: Float = 10000
        return AxisAlignedBounds(
            center: normal * distance,
            halfExtents: SimVec3(x: huge, y: huge, z: huge)
        )
    }

    public func support(direction: SimVec3, at transform: SimTransform) -> SimVec3 {
        // For an infinite plane, support in normal direction is infinite
        // Return a point on the plane in the given direction
        let dotNormal = direction.dot(normal)

        if dotNormal > SimMath.defaultTolerance {
            // Direction points toward the positive side, return far point
            return normal * distance + direction.normalized() * 10000
        } else if dotNormal < -SimMath.defaultTolerance {
            // Direction points toward negative side
            return normal * distance - normal * 10000
        } else {
            // Direction is parallel to plane
            return normal * distance + direction.normalized() * 10000
        }
    }

    public func contains(point: SimVec3, at transform: SimTransform) -> Bool {
        // A point is "on" the plane if its signed distance is ~0
        let signedDist = signedDistance(to: point)
        return abs(signedDist) <= SimMath.defaultTolerance
    }

    public func closestPoint(to point: SimVec3, at transform: SimTransform) -> SimVec3 {
        // Project point onto plane
        let signedDist = signedDistance(to: point)
        return point - normal * signedDist
    }

    // MARK: - Plane-Specific

    /// Returns the signed distance from a point to the plane.
    /// Positive means the point is in front (normal side).
    /// Negative means behind.
    public func signedDistance(to point: SimVec3) -> Float {
        normal.dot(point) - distance
    }

    /// Returns which side of the plane a point is on.
    /// - Returns: 1 for front (normal side), -1 for back, 0 for on the plane.
    public func side(of point: SimVec3) -> Int {
        let dist = signedDistance(to: point)
        if dist > SimMath.defaultTolerance { return 1 }
        if dist < -SimMath.defaultTolerance { return -1 }
        return 0
    }

    /// Projects a point onto the plane.
    public func project(_ point: SimVec3) -> SimVec3 {
        let signedDist = signedDistance(to: point)
        return point - normal * signedDist
    }

    /// Reflects a point across the plane.
    public func reflect(_ point: SimVec3) -> SimVec3 {
        let signedDist = signedDistance(to: point)
        return point - normal * signedDist * 2.0
    }

    /// Reflects a direction vector off the plane.
    public func reflectDirection(_ direction: SimVec3) -> SimVec3 {
        let dotNormal = direction.dot(normal)
        return direction - normal * dotNormal * 2.0
    }
}
