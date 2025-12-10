import Foundation
import NumenCore
import NumenSimulation

// MARK: - Attribute Query Protocol

/// Protocol for querying entity attributes from callbacks.
public protocol AttributeQueryProvider: Sendable {
    /// Get the current value of an attribute for an entity.
    func attribute(_ key: AttributeKey, for entityID: EntityID) -> Float?

    /// Get the full attribute value including bounds and regen rate.
    func attributeValue(_ key: AttributeKey, for entityID: EntityID) -> AttributeValueSnapshot?

    /// Request an attribute change to be applied in the next tick.
    func requestAttributeChange(entityID: EntityID, key: AttributeKey, value: Float)
}

/// Snapshot of an attribute value including all properties.
public struct AttributeValueSnapshot: Sendable, Equatable {
    /// Current value.
    public let current: Float
    /// Minimum allowed value.
    public let minimum: Float
    /// Maximum allowed value.
    public let maximum: Float
    /// Regeneration rate (units per second).
    public let regenPerSecond: Float

    public init(current: Float, minimum: Float, maximum: Float, regenPerSecond: Float) {
        self.current = current
        self.minimum = minimum
        self.maximum = maximum
        self.regenPerSecond = regenPerSecond
    }

    /// Percentage of current value relative to maximum (0.0 to 1.0).
    public var percentage: Float {
        guard maximum > minimum else { return 0 }
        return (current - minimum) / (maximum - minimum)
    }

    /// Whether the attribute is at or below minimum.
    public var isDepleted: Bool {
        current <= minimum
    }

    /// Whether the attribute is at or above maximum.
    public var isFull: Bool {
        current >= maximum
    }
}

// MARK: - Attribute Key (DSL-level)

/// Type-safe key for entity attributes.
/// Provides built-in keys for common game attributes like health, mana, stamina.
public struct AttributeKey: Hashable, ExpressibleByStringLiteral, Sendable {
    public let rawValue: String

    public init(_ rawValue: String) {
        self.rawValue = rawValue
    }

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public init(stringLiteral value: String) {
        self.rawValue = value
    }

    // MARK: - Built-in Attribute Keys

    /// Health attribute - typically 0-100, often with regeneration.
    public static let health = AttributeKey("health")

    /// Mana attribute - magical energy for abilities.
    public static let mana = AttributeKey("mana")

    /// Stamina attribute - physical energy for actions.
    public static let stamina = AttributeKey("stamina")

    /// Energy attribute - generic power source.
    public static let energy = AttributeKey("energy")

    /// Convert to simulation layer AttributeKey.
    var simulationKey: EntityState.AttributeKey {
        EntityState.AttributeKey(rawValue: rawValue)
    }
}

// MARK: - Attribute Configuration

/// Configuration for a single attribute applied via the DSL.
public struct AttributeConfiguration: Sendable, Equatable {
    public let key: AttributeKey
    public let initialValue: Float
    public let minimum: Float
    public let maximum: Float
    public let regenPerSecond: Float

    public init(
        key: AttributeKey,
        value: Float,
        min: Float = 0,
        max: Float = 100,
        regen: Float = 0
    ) {
        self.key = key
        self.initialValue = value
        self.minimum = min
        self.maximum = max
        self.regenPerSecond = regen
    }
}

// MARK: - Attribute Modifiers Storage

/// Storage for attribute modifiers on an entity.
public struct AttributeModifiersStorage: Sendable, Equatable {
    /// Configured attributes for this entity.
    public var attributes: [AttributeConfiguration] = []

    public init() {}

    /// Add or update an attribute configuration.
    public mutating func upsert(_ config: AttributeConfiguration) {
        if let index = attributes.firstIndex(where: { $0.key == config.key }) {
            attributes[index] = config
        } else {
            attributes.append(config)
        }
    }
}

// MARK: - Entity Modifier Extensions

extension EntityModifiable {
    /// Set an attribute with an initial value.
    ///
    /// Example:
    /// ```swift
    /// Sphere(radius: 0.5)
    ///     .attribute(.health, value: 100)
    /// ```
    public func attribute(_ key: AttributeKey, value: Float) -> Self {
        withDescriptor { descriptor in
            ensureAttributeModifiers(&descriptor)
            descriptor.modifiers.attributes?.upsert(
                AttributeConfiguration(key: key, value: value)
            )
        }
    }

    /// Set an attribute with initial value and min/max bounds.
    ///
    /// Example:
    /// ```swift
    /// Sphere(radius: 0.5)
    ///     .attribute(.health, value: 100, min: 0, max: 100)
    /// ```
    public func attribute(_ key: AttributeKey, value: Float, min: Float, max: Float) -> Self {
        withDescriptor { descriptor in
            ensureAttributeModifiers(&descriptor)
            descriptor.modifiers.attributes?.upsert(
                AttributeConfiguration(key: key, value: value, min: min, max: max)
            )
        }
    }

    /// Set an attribute with initial value, maximum, and regeneration rate.
    ///
    /// Example:
    /// ```swift
    /// Sphere(radius: 0.5)
    ///     .attribute(.mana, value: 50, max: 100, regen: 5.0)  // 5 per second
    /// ```
    public func attribute(_ key: AttributeKey, value: Float, max: Float, regen: Float) -> Self {
        withDescriptor { descriptor in
            ensureAttributeModifiers(&descriptor)
            descriptor.modifiers.attributes?.upsert(
                AttributeConfiguration(key: key, value: value, min: 0, max: max, regen: regen)
            )
        }
    }

    /// Set an attribute with full configuration.
    ///
    /// Example:
    /// ```swift
    /// Sphere(radius: 0.5)
    ///     .attribute(.stamina, value: 80, min: 0, max: 100, regen: 10.0)
    /// ```
    public func attribute(
        _ key: AttributeKey,
        value: Float,
        min: Float,
        max: Float,
        regen: Float
    ) -> Self {
        withDescriptor { descriptor in
            ensureAttributeModifiers(&descriptor)
            descriptor.modifiers.attributes?.upsert(
                AttributeConfiguration(key: key, value: value, min: min, max: max, regen: regen)
            )
        }
    }

    /// Set a custom string-based attribute.
    ///
    /// Example:
    /// ```swift
    /// Box(size: 1.0)
    ///     .attribute("fuel", value: 100, min: 0, max: 100)
    /// ```
    public func attribute(_ key: String, value: Float, min: Float = 0, max: Float = 100) -> Self {
        attribute(AttributeKey(key), value: value, min: min, max: max)
    }

    /// Set a custom string-based attribute with regeneration.
    ///
    /// Example:
    /// ```swift
    /// Box(size: 1.0)
    ///     .attribute("fuel", value: 100, max: 100, regen: 2.0)
    /// ```
    public func attribute(_ key: String, value: Float, max: Float, regen: Float) -> Self {
        attribute(AttributeKey(key), value: value, max: max, regen: regen)
    }
}

private func ensureAttributeModifiers(_ descriptor: inout EntityDescriptor) {
    if descriptor.modifiers.attributes == nil {
        descriptor.modifiers.attributes = AttributeModifiersStorage()
    }
}
