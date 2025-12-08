import Foundation
import NumenCore

// MARK: - Sphere Shape

/// A sphere collision shape defined by its radius.
@frozen
public struct SphereShape: CollisionShape, Sendable, Codable, Hashable {
    /// Radius of the sphere.
    public let radius: Float

    /// Local center offset (relative to transform position).
    public let center: SimVec3

    public var shapeType: ShapeType { .sphere }

    public init(radius: Float, center: SimVec3 = .zero) {
        self.radius = max(0.001, radius)
        self.center = center
    }

    // MARK: - CollisionShape

    public func boundingBox(at transform: SimTransform) -> AxisAlignedBounds {
        let worldCenter = transform.transformPoint(center)
        let extents = SimVec3(x: radius, y: radius, z: radius)
        return AxisAlignedBounds(center: worldCenter, halfExtents: extents)
    }

    public func support(direction: SimVec3, at transform: SimTransform) -> SimVec3 {
        let worldCenter = transform.transformPoint(center)
        let normalizedDir = direction.normalized()
        return worldCenter + normalizedDir * radius
    }

    public func contains(point: SimVec3, at transform: SimTransform) -> Bool {
        let worldCenter = transform.transformPoint(center)
        let distanceSquared = (point - worldCenter).lengthSquared
        return distanceSquared <= radius * radius
    }

    public func closestPoint(to point: SimVec3, at transform: SimTransform) -> SimVec3 {
        let worldCenter = transform.transformPoint(center)
        let toPoint = point - worldCenter
        let distance = toPoint.length

        if distance < SimMath.defaultTolerance {
            // Point is at center, return any surface point
            return worldCenter + SimVec3(x: radius, y: 0, z: 0)
        }

        let direction = toPoint * (1.0 / distance)
        return worldCenter + direction * radius
    }

    // MARK: - Sphere-Specific

    /// Returns the world-space center of the sphere.
    public func worldCenter(at transform: SimTransform) -> SimVec3 {
        transform.transformPoint(center)
    }
}
