import Foundation
import NumenCore

// MARK: - Box Shape

/// An oriented bounding box (OBB) collision shape.
/// The box is axis-aligned in local space and rotated by the transform.
@frozen
public struct BoxShape: CollisionShape, Sendable, Codable, Hashable {
    /// Half extents in local space (half width, half height, half depth).
    public let halfExtents: SimVec3

    /// Local center offset (relative to transform position).
    public let center: SimVec3

    public var shapeType: ShapeType { .box }

    /// Full size of the box (width, height, depth).
    public var size: SimVec3 {
        halfExtents * 2.0
    }

    public init(halfExtents: SimVec3, center: SimVec3 = .zero) {
        self.halfExtents = SimVec3(
            x: max(0.001, halfExtents.x),
            y: max(0.001, halfExtents.y),
            z: max(0.001, halfExtents.z)
        )
        self.center = center
    }

    /// Creates a box from full size dimensions.
    public init(size: SimVec3, center: SimVec3 = .zero) {
        self.init(halfExtents: size * 0.5, center: center)
    }

    /// Creates a uniform cube.
    public init(size: Float, center: SimVec3 = .zero) {
        self.init(halfExtents: SimVec3(x: size * 0.5, y: size * 0.5, z: size * 0.5), center: center)
    }

    // MARK: - CollisionShape

    public func boundingBox(at transform: SimTransform) -> AxisAlignedBounds {
        let worldCenter = transform.transformPoint(center)

        // For Y-axis rotation, compute the rotated extents
        let cosA = abs(cos(transform.rotation.radians))
        let sinA = abs(sin(transform.rotation.radians))

        // Rotated bounding box extents
        let extentX = halfExtents.x * cosA + halfExtents.z * sinA
        let extentY = halfExtents.y
        let extentZ = halfExtents.x * sinA + halfExtents.z * cosA

        return AxisAlignedBounds(
            center: worldCenter,
            halfExtents: SimVec3(x: extentX, y: extentY, z: extentZ)
        )
    }

    public func support(direction: SimVec3, at transform: SimTransform) -> SimVec3 {
        let worldCenter = transform.transformPoint(center)

        // Transform direction to local space
        let localDir = transform.inverseTransformDirection(direction)

        // Find the corner in the direction
        let localSupport = SimVec3(
            x: localDir.x >= 0 ? halfExtents.x : -halfExtents.x,
            y: localDir.y >= 0 ? halfExtents.y : -halfExtents.y,
            z: localDir.z >= 0 ? halfExtents.z : -halfExtents.z
        )

        // Transform back to world space
        return worldCenter + transform.transformDirection(localSupport)
    }

    public func contains(point: SimVec3, at transform: SimTransform) -> Bool {
        // Transform point to local space (relative to box center)
        let worldCenter = transform.transformPoint(center)
        let localPoint = transform.inverseTransformDirection(point - worldCenter)

        return abs(localPoint.x) <= halfExtents.x + SimMath.defaultTolerance &&
               abs(localPoint.y) <= halfExtents.y + SimMath.defaultTolerance &&
               abs(localPoint.z) <= halfExtents.z + SimMath.defaultTolerance
    }

    public func closestPoint(to point: SimVec3, at transform: SimTransform) -> SimVec3 {
        let worldCenter = transform.transformPoint(center)

        // Transform point to local space
        let localPoint = transform.inverseTransformDirection(point - worldCenter)

        // Clamp to box bounds
        let closestLocal = SimVec3(
            x: SimMath.clamp(localPoint.x, min: -halfExtents.x, max: halfExtents.x),
            y: SimMath.clamp(localPoint.y, min: -halfExtents.y, max: halfExtents.y),
            z: SimMath.clamp(localPoint.z, min: -halfExtents.z, max: halfExtents.z)
        )

        // If point is inside, find closest face
        if localPoint.x == closestLocal.x && localPoint.y == closestLocal.y && localPoint.z == closestLocal.z {
            // Point is inside, find closest face
            let distX = min(halfExtents.x - abs(localPoint.x), abs(localPoint.x) + halfExtents.x)
            let distY = min(halfExtents.y - abs(localPoint.y), abs(localPoint.y) + halfExtents.y)
            let distZ = min(halfExtents.z - abs(localPoint.z), abs(localPoint.z) + halfExtents.z)

            var result = localPoint
            if distX <= distY && distX <= distZ {
                result.x = localPoint.x >= 0 ? halfExtents.x : -halfExtents.x
            } else if distY <= distX && distY <= distZ {
                result.y = localPoint.y >= 0 ? halfExtents.y : -halfExtents.y
            } else {
                result.z = localPoint.z >= 0 ? halfExtents.z : -halfExtents.z
            }
            return worldCenter + transform.transformDirection(result)
        }

        // Transform back to world space
        return worldCenter + transform.transformDirection(closestLocal)
    }

    // MARK: - Box-Specific

    /// Returns the world-space center of the box.
    public func worldCenter(at transform: SimTransform) -> SimVec3 {
        transform.transformPoint(center)
    }

    /// Returns the 8 corners of the box in world space.
    public func corners(at transform: SimTransform) -> [SimVec3] {
        let worldCenter = transform.transformPoint(center)
        var corners: [SimVec3] = []
        corners.reserveCapacity(8)

        for sx: Float in [-1, 1] {
            for sy: Float in [-1, 1] {
                for sz: Float in [-1, 1] {
                    let localCorner = SimVec3(
                        x: halfExtents.x * sx,
                        y: halfExtents.y * sy,
                        z: halfExtents.z * sz
                    )
                    corners.append(worldCenter + transform.transformDirection(localCorner))
                }
            }
        }

        return corners
    }

    /// Returns the 3 local axes of the box in world space.
    /// - Returns: Array of [right, up, forward] axes.
    public func axes(at transform: SimTransform) -> [SimVec3] {
        [
            transform.transformDirection(SimVec3(x: 1, y: 0, z: 0)),
            transform.transformDirection(SimVec3(x: 0, y: 1, z: 0)),
            transform.transformDirection(SimVec3(x: 0, y: 0, z: 1))
        ]
    }
}
