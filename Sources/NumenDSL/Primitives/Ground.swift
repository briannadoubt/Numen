import NumenCore

/// A flat ground plane primitive.
///
/// Usage:
/// ```swift
/// Ground(size: 10)
///     .material(.grid)
/// ```
public struct Ground: NumenContent, EntityModifiable {
    public var descriptor: EntityDescriptor

    /// Create a ground plane with the given size.
    /// The plane is centered at the origin on the XZ plane (Y = 0).
    public init(size: Float = 10.0) {
        self.descriptor = EntityDescriptor(
            primitive: .ground(size: size)
        )
    }

    public func collect(into collector: inout SceneCollector) {
        collector.addEntity(descriptor)
    }

    // MARK: - EntityModifiable

    public func withDescriptor(_ transform: (inout EntityDescriptor) -> Void) -> Ground {
        var copy = self
        transform(&copy.descriptor)
        return copy
    }
}
