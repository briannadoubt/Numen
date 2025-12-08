import Foundation
import NumenCore

// MARK: - Contact Point

/// Represents a single contact point between two colliding shapes.
@frozen
public struct ContactPoint: Sendable, Equatable {
    /// World-space position of the contact.
    public let position: SimVec3

    /// Contact normal (points from shape A toward shape B).
    public let normal: SimVec3

    /// Penetration depth (positive when overlapping).
    public let depth: Float

    public init(position: SimVec3, normal: SimVec3, depth: Float) {
        self.position = position
        self.normal = normal
        self.depth = depth
    }
}

// MARK: - Contact Manifold

/// Collection of contact points between two shapes.
/// Box-box collisions may have up to 4 contact points.
@frozen
public struct ContactManifold: Sendable, Equatable {
    /// The contact points (1-4 typically).
    public private(set) var points: [ContactPoint]

    /// Primary contact normal (average or most significant).
    public let normal: SimVec3

    /// Maximum penetration depth.
    public var maxDepth: Float {
        points.map(\.depth).max() ?? 0
    }

    /// Number of contact points.
    public var count: Int {
        points.count
    }

    /// Whether there are any contacts.
    public var isEmpty: Bool {
        points.isEmpty
    }

    public init(points: [ContactPoint], normal: SimVec3) {
        self.points = points
        self.normal = normal
    }

    /// Creates a manifold with a single contact point.
    public init(point: ContactPoint) {
        self.points = [point]
        self.normal = point.normal
    }

    /// Empty manifold (no collision).
    public static let empty = ContactManifold(points: [], normal: .zero)

    /// Adds a contact point to the manifold.
    public mutating func addPoint(_ point: ContactPoint) {
        points.append(point)
    }
}

// MARK: - Shape Type

/// Identifies the type of collision shape for dispatch.
public enum ShapeType: String, Sendable, Codable, Hashable {
    case sphere
    case box
    case capsule
    case plane
    case compound
}

// MARK: - Collision Shape Protocol

/// Protocol for all collision shapes.
/// Shapes provide geometric queries used for collision detection.
public protocol CollisionShape: Sendable {
    /// The type of this shape.
    var shapeType: ShapeType { get }

    /// Returns the axis-aligned bounding box for broad-phase culling.
    func boundingBox(at transform: SimTransform) -> AxisAlignedBounds

    /// Returns the farthest point on the shape in the given direction.
    /// Used for GJK algorithm and contact generation.
    /// - Parameter direction: World-space direction (must be normalized).
    /// - Parameter transform: Shape's world transform.
    /// - Returns: World-space point on the shape surface.
    func support(direction: SimVec3, at transform: SimTransform) -> SimVec3

    /// Tests if a point is inside the shape.
    /// - Parameter point: World-space point to test.
    /// - Parameter transform: Shape's world transform.
    /// - Returns: True if the point is inside or on the surface.
    func contains(point: SimVec3, at transform: SimTransform) -> Bool

    /// Computes the closest point on the shape surface to the given point.
    /// - Parameter point: World-space point.
    /// - Parameter transform: Shape's world transform.
    /// - Returns: Closest point on the shape surface.
    func closestPoint(to point: SimVec3, at transform: SimTransform) -> SimVec3
}

// MARK: - Shape Transform Helpers

public extension SimTransform {
    /// Transforms a point from local space to world space.
    func transformPoint(_ localPoint: SimVec3) -> SimVec3 {
        // Apply rotation then translation
        let rotated = rotatePoint(localPoint)
        return rotated + position
    }

    /// Transforms a point from world space to local space.
    func inverseTransformPoint(_ worldPoint: SimVec3) -> SimVec3 {
        // Translate then inverse rotate
        let translated = worldPoint - position
        return inverseRotatePoint(translated)
    }

    /// Transforms a direction from local space to world space.
    func transformDirection(_ localDirection: SimVec3) -> SimVec3 {
        rotatePoint(localDirection)
    }

    /// Transforms a direction from world space to local space.
    func inverseTransformDirection(_ worldDirection: SimVec3) -> SimVec3 {
        inverseRotatePoint(worldDirection)
    }

    /// Rotates a point around Y axis by the transform's rotation.
    private func rotatePoint(_ point: SimVec3) -> SimVec3 {
        let cosA = cos(rotation.radians)
        let sinA = sin(rotation.radians)
        return SimVec3(
            x: point.x * cosA - point.z * sinA,
            y: point.y,
            z: point.x * sinA + point.z * cosA
        )
    }

    /// Inverse rotates a point around Y axis.
    private func inverseRotatePoint(_ point: SimVec3) -> SimVec3 {
        let cosA = cos(rotation.radians)
        let sinA = sin(rotation.radians)
        return SimVec3(
            x: point.x * cosA + point.z * sinA,
            y: point.y,
            z: -point.x * sinA + point.z * cosA
        )
    }
}

// MARK: - Any Collision Shape

/// Type-erased wrapper for collision shapes.
/// Allows storing different shape types in collections.
public struct AnyCollisionShape: CollisionShape, Sendable {
    private let _shapeType: ShapeType
    private let _boundingBox: @Sendable (SimTransform) -> AxisAlignedBounds
    private let _support: @Sendable (SimVec3, SimTransform) -> SimVec3
    private let _contains: @Sendable (SimVec3, SimTransform) -> Bool
    private let _closestPoint: @Sendable (SimVec3, SimTransform) -> SimVec3

    public var shapeType: ShapeType { _shapeType }

    public init<S: CollisionShape>(_ shape: S) {
        _shapeType = shape.shapeType
        _boundingBox = { shape.boundingBox(at: $0) }
        _support = { shape.support(direction: $0, at: $1) }
        _contains = { shape.contains(point: $0, at: $1) }
        _closestPoint = { shape.closestPoint(to: $0, at: $1) }
    }

    public func boundingBox(at transform: SimTransform) -> AxisAlignedBounds {
        _boundingBox(transform)
    }

    public func support(direction: SimVec3, at transform: SimTransform) -> SimVec3 {
        _support(direction, transform)
    }

    public func contains(point: SimVec3, at transform: SimTransform) -> Bool {
        _contains(point, transform)
    }

    public func closestPoint(to point: SimVec3, at transform: SimTransform) -> SimVec3 {
        _closestPoint(point, transform)
    }
}
