import NumenCore

/// A sphere primitive entity.
///
/// Usage:
/// ```swift
/// Sphere(radius: 0.2, color: .blue)
///     .position(x: 0, y: 1, z: 0)
/// ```
public struct Sphere: NumenContent, EntityModifiable {
    public var descriptor: EntityDescriptor

    /// Create a sphere with the given radius and color.
    public init(radius: Float = 0.5, color: PrimitiveColor = .white) {
        self.descriptor = EntityDescriptor(
            primitive: .sphere(radius: radius, color: color)
        )
    }

    public func collect(into collector: inout SceneCollector) {
        collector.addEntity(descriptor)
    }

    // MARK: - EntityModifiable

    public func withDescriptor(_ transform: (inout EntityDescriptor) -> Void) -> Sphere {
        var copy = self
        transform(&copy.descriptor)
        return copy
    }
}
