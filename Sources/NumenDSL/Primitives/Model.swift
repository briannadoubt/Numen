import NumenCore

/// A 3D model loaded from a USDZ or Reality file.
///
/// Usage:
/// ```swift
/// Model(named: "spaceship")
///     .position(x: 0, y: 2, z: 0)
///     .scale(0.5)
/// ```
public struct Model: NumenContent, EntityModifiable {
    public var descriptor: EntityDescriptor

    /// Create a model entity that loads from the given asset name.
    /// The name should match a .usdz or .reality file in your app bundle.
    public init(named name: String) {
        self.descriptor = EntityDescriptor(
            primitive: .model(named: name)
        )
    }

    public func collect(into collector: inout SceneCollector) {
        collector.addEntity(descriptor)
    }

    // MARK: - EntityModifiable

    public func withDescriptor(_ transform: (inout EntityDescriptor) -> Void) -> Model {
        var copy = self
        transform(&copy.descriptor)
        return copy
    }
}
