import Foundation
import NumenCore

// MARK: - Compound Shape Child

/// A child shape within a compound collider, with local transform offset.
public struct CompoundChild: Sendable {
    /// The collision shape for this child.
    public let shape: AnyCollisionShape

    /// Local transform offset relative to the parent entity.
    public let localTransform: SimTransform

    public init<S: CollisionShape>(_ shape: S, offset: SimVec3 = .zero, rotation: SimAngle = .zero) {
        self.shape = AnyCollisionShape(shape)
        self.localTransform = SimTransform(position: offset, rotation: rotation)
    }

    public init<S: CollisionShape>(_ shape: S, transform: SimTransform) {
        self.shape = AnyCollisionShape(shape)
        self.localTransform = transform
    }

    /// Computes the world transform for this child given the parent's world transform.
    public func worldTransform(parentTransform: SimTransform) -> SimTransform {
        // Combine parent and local transforms
        let worldPosition = parentTransform.transformPoint(localTransform.position)
        let worldRotation = SimAngle(radians: parentTransform.rotation.radians + localTransform.rotation.radians)
        return SimTransform(position: worldPosition, rotation: worldRotation, scale: parentTransform.scale)
    }
}

// MARK: - Compound Shape

/// A collision shape composed of multiple child shapes.
/// Each child has its own local transform offset.
/// Useful for complex objects like vehicles or characters with multiple collision volumes.
public struct CompoundShape: CollisionShape, Sendable {
    /// The child shapes with their local transforms.
    public let children: [CompoundChild]

    public var shapeType: ShapeType { .compound }

    /// Number of child shapes.
    public var count: Int { children.count }

    /// Whether the compound has any children.
    public var isEmpty: Bool { children.isEmpty }

    public init(children: [CompoundChild]) {
        self.children = children
    }

    /// Creates a compound shape from an array of shapes with default transforms.
    public init<S: CollisionShape>(shapes: [S]) {
        self.children = shapes.map { CompoundChild($0) }
    }

    // MARK: - CollisionShape

    public func boundingBox(at transform: SimTransform) -> AxisAlignedBounds {
        guard let first = children.first else {
            return AxisAlignedBounds(center: transform.position, halfExtents: .zero)
        }

        let firstWorldTransform = first.worldTransform(parentTransform: transform)
        var combined = first.shape.boundingBox(at: firstWorldTransform)

        for child in children.dropFirst() {
            let childWorldTransform = child.worldTransform(parentTransform: transform)
            let childBounds = child.shape.boundingBox(at: childWorldTransform)
            combined = combineBounds(combined, childBounds)
        }

        return combined
    }

    public func support(direction: SimVec3, at transform: SimTransform) -> SimVec3 {
        guard let first = children.first else {
            return transform.position
        }

        var maxSupport = first.shape.support(
            direction: direction,
            at: first.worldTransform(parentTransform: transform)
        )
        var maxDot = maxSupport.dot(direction)

        for child in children.dropFirst() {
            let childWorldTransform = child.worldTransform(parentTransform: transform)
            let support = child.shape.support(direction: direction, at: childWorldTransform)
            let dot = support.dot(direction)
            if dot > maxDot {
                maxDot = dot
                maxSupport = support
            }
        }

        return maxSupport
    }

    public func contains(point: SimVec3, at transform: SimTransform) -> Bool {
        for child in children {
            let childWorldTransform = child.worldTransform(parentTransform: transform)
            if child.shape.contains(point: point, at: childWorldTransform) {
                return true
            }
        }
        return false
    }

    public func closestPoint(to point: SimVec3, at transform: SimTransform) -> SimVec3 {
        guard let first = children.first else {
            return transform.position
        }

        var closest = first.shape.closestPoint(
            to: point,
            at: first.worldTransform(parentTransform: transform)
        )
        var minDistSq = (closest - point).lengthSquared

        for child in children.dropFirst() {
            let childWorldTransform = child.worldTransform(parentTransform: transform)
            let childClosest = child.shape.closestPoint(to: point, at: childWorldTransform)
            let distSq = (childClosest - point).lengthSquared
            if distSq < minDistSq {
                minDistSq = distSq
                closest = childClosest
            }
        }

        return closest
    }

    // MARK: - Compound-Specific

    /// Tests collision with another shape, returning contacts for all children.
    public func testAll(
        against otherShape: any CollisionShape,
        selfTransform: SimTransform,
        otherTransform: SimTransform
    ) -> [ContactManifold] {
        var results: [ContactManifold] = []

        for child in children {
            let childWorldTransform = child.worldTransform(parentTransform: selfTransform)
            if let manifold = ShapeCollision.test(
                child.shape, transformA: childWorldTransform,
                otherShape, transformB: otherTransform
            ) {
                results.append(manifold)
            }
        }

        return results
    }

    /// Tests collision between two compound shapes.
    public func testCompound(
        against other: CompoundShape,
        selfTransform: SimTransform,
        otherTransform: SimTransform
    ) -> [ContactManifold] {
        var results: [ContactManifold] = []

        for selfChild in children {
            let selfChildTransform = selfChild.worldTransform(parentTransform: selfTransform)

            for otherChild in other.children {
                let otherChildTransform = otherChild.worldTransform(parentTransform: otherTransform)

                if let manifold = ShapeCollision.test(
                    selfChild.shape, transformA: selfChildTransform,
                    otherChild.shape, transformB: otherChildTransform
                ) {
                    results.append(manifold)
                }
            }
        }

        return results
    }

    // MARK: - Helpers

    private func combineBounds(_ a: AxisAlignedBounds, _ b: AxisAlignedBounds) -> AxisAlignedBounds {
        let minPoint = SimVec3(
            x: min(a.minimum.x, b.minimum.x),
            y: min(a.minimum.y, b.minimum.y),
            z: min(a.minimum.z, b.minimum.z)
        )
        let maxPoint = SimVec3(
            x: max(a.maximum.x, b.maximum.x),
            y: max(a.maximum.y, b.maximum.y),
            z: max(a.maximum.z, b.maximum.z)
        )
        return AxisAlignedBounds(minimum: minPoint, maximum: maxPoint)
    }
}

// MARK: - Builder

/// Result builder for creating compound shapes declaratively.
@resultBuilder
public struct CompoundShapeBuilder {
    public static func buildBlock(_ children: CompoundChild...) -> [CompoundChild] {
        children
    }

    public static func buildArray(_ components: [[CompoundChild]]) -> [CompoundChild] {
        components.flatMap { $0 }
    }

    public static func buildOptional(_ component: [CompoundChild]?) -> [CompoundChild] {
        component ?? []
    }

    public static func buildEither(first component: [CompoundChild]) -> [CompoundChild] {
        component
    }

    public static func buildEither(second component: [CompoundChild]) -> [CompoundChild] {
        component
    }
}

public extension CompoundShape {
    /// Creates a compound shape using a result builder.
    init(@CompoundShapeBuilder _ builder: () -> [CompoundChild]) {
        self.children = builder()
    }
}

// MARK: - Convenience Extensions

public extension SphereShape {
    /// Creates a compound child from this sphere with an offset.
    func offset(_ offset: SimVec3) -> CompoundChild {
        CompoundChild(self, offset: offset)
    }

    /// Creates a compound child from this sphere with x/y/z offset.
    func offset(x: Float = 0, y: Float = 0, z: Float = 0) -> CompoundChild {
        CompoundChild(self, offset: SimVec3(x: x, y: y, z: z))
    }
}

public extension BoxShape {
    /// Creates a compound child from this box with an offset.
    func offset(_ offset: SimVec3) -> CompoundChild {
        CompoundChild(self, offset: offset)
    }

    /// Creates a compound child from this box with x/y/z offset.
    func offset(x: Float = 0, y: Float = 0, z: Float = 0) -> CompoundChild {
        CompoundChild(self, offset: SimVec3(x: x, y: y, z: z))
    }
}

public extension CapsuleShape {
    /// Creates a compound child from this capsule with an offset.
    func offset(_ offset: SimVec3) -> CompoundChild {
        CompoundChild(self, offset: offset)
    }

    /// Creates a compound child from this capsule with x/y/z offset.
    func offset(x: Float = 0, y: Float = 0, z: Float = 0) -> CompoundChild {
        CompoundChild(self, offset: SimVec3(x: x, y: y, z: z))
    }
}
