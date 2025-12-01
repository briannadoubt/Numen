import NumenCore

/// A box primitive entity.
///
/// Usage:
/// ```swift
/// Box(size: 0.5, color: .red)
///     .position(x: 2, y: 0.25, z: 0)
///
/// // Or with separate dimensions:
/// Box(width: 1, height: 2, depth: 0.5, color: .green)
/// ```
public struct Box: NumenContent, EntityModifiable {
    public var descriptor: EntityDescriptor

    /// Create a uniform cube with the given size and color.
    public init(size: Float = 1.0, color: PrimitiveColor = .white) {
        self.descriptor = EntityDescriptor(
            primitive: .box(size: size, color: color)
        )
    }

    /// Create a box with separate width, height, and depth.
    public init(width: Float, height: Float, depth: Float, color: PrimitiveColor = .white) {
        self.descriptor = EntityDescriptor(
            primitive: .box3D(width: width, height: height, depth: depth, color: color)
        )
    }

    public func collect(into collector: inout SceneCollector) {
        collector.addEntity(descriptor)
    }

    // MARK: - EntityModifiable

    public func withDescriptor(_ transform: (inout EntityDescriptor) -> Void) -> Box {
        var copy = self
        transform(&copy.descriptor)
        return copy
    }
}
