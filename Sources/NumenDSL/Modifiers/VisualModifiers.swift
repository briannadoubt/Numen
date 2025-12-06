import Foundation
import NumenCore

// MARK: - Animation Types

/// Visual animations that run on the render side (not simulation deterministic).
public enum VisualAnimation: Sendable, Equatable {
    /// Continuous rotation around an axis.
    case rotate(speed: Float, axis: RotationAxis)
    /// Bobbing up and down (hovering effect).
    case bob(height: Float, speed: Float)
    /// Pulsing scale animation.
    case pulse(scale: Float, speed: Float)
}

/// Axis for rotation animation.
public enum RotationAxis: Sendable, Equatable {
    case x, y, z
    case custom(x: Float, y: Float, z: Float)

    var vector: SimVec3 {
        switch self {
        case .x: return SimVec3(x: 1, y: 0, z: 0)
        case .y: return SimVec3(x: 0, y: 1, z: 0)
        case .z: return SimVec3(x: 0, y: 0, z: 1)
        case .custom(let x, let y, let z): return SimVec3(x: x, y: y, z: z)
        }
    }
}

// MARK: - PBR Material

/// Physically-based rendering material configuration.
public struct PBRMaterial: Sendable, Equatable {
    public var baseColor: PrimitiveColor
    public var roughness: Float
    public var metallic: Float

    public init(baseColor: PrimitiveColor, roughness: Float = 0.5, metallic: Float = 0.0) {
        self.baseColor = baseColor
        self.roughness = max(0, min(1, roughness))
        self.metallic = max(0, min(1, metallic))
    }
}

// MARK: - Effect Configurations

/// Highlight effect for selection/hover.
public struct HighlightEffect: Sendable, Equatable {
    public var color: PrimitiveColor
    public var intensity: Float

    public init(color: PrimitiveColor, intensity: Float = 1.0) {
        self.color = color
        self.intensity = max(0, intensity)
    }
}

/// Outline effect around an entity.
public struct OutlineEffect: Sendable, Equatable {
    public var color: PrimitiveColor
    public var width: Float

    public init(color: PrimitiveColor, width: Float = 0.02) {
        self.color = color
        self.width = max(0.001, width)
    }
}

/// Glow/emissive effect.
public struct GlowEffect: Sendable, Equatable {
    public var color: PrimitiveColor
    public var intensity: Float

    public init(color: PrimitiveColor, intensity: Float = 1.0) {
        self.color = color
        self.intensity = max(0, intensity)
    }
}

// MARK: - Shadow Configuration

/// Shadow rendering configuration.
public struct ShadowConfiguration: Sendable, Equatable {
    public var castsShadow: Bool
    public var receivesShadow: Bool

    public init(castsShadow: Bool = true, receivesShadow: Bool = true) {
        self.castsShadow = castsShadow
        self.receivesShadow = receivesShadow
    }

    public static let enabled = ShadowConfiguration()
    public static let disabled = ShadowConfiguration(castsShadow: false, receivesShadow: false)
    public static let castsOnly = ShadowConfiguration(castsShadow: true, receivesShadow: false)
    public static let receivesOnly = ShadowConfiguration(castsShadow: false, receivesShadow: true)
}

// MARK: - Debug Visual Options

/// Debug visualization options.
public struct DebugVisuals: Sendable, Equatable, OptionSet {
    public let rawValue: UInt8

    public init(rawValue: UInt8) {
        self.rawValue = rawValue
    }

    /// Show collision shape wireframe.
    public static let collider = DebugVisuals(rawValue: 1 << 0)
    /// Show velocity vector.
    public static let velocity = DebugVisuals(rawValue: 1 << 1)
    /// Show movement path/trajectory.
    public static let path = DebugVisuals(rawValue: 1 << 2)
    /// Show entity ID label.
    public static let label = DebugVisuals(rawValue: 1 << 3)

    public static let all: DebugVisuals = [.collider, .velocity, .path, .label]
}

// MARK: - Visual Modifiers Storage

/// Collected visual modifiers for an entity.
public struct VisualModifiers: Sendable, Equatable {
    /// PBR material configuration (overrides simple color).
    public var pbrMaterial: PBRMaterial?

    /// Unlit material (ignores lighting).
    public var isUnlit: Bool = false

    /// Texture name from bundle.
    public var textureName: String?

    /// Visual animations.
    public var animations: [VisualAnimation] = []

    /// Highlight effect.
    public var highlight: HighlightEffect?

    /// Outline effect.
    public var outline: OutlineEffect?

    /// Glow/emissive effect.
    public var glow: GlowEffect?

    /// Shadow configuration.
    public var shadow: ShadowConfiguration?

    /// Whether entity always faces camera.
    public var isBillboard: Bool = false

    /// Conditional visibility.
    public var isVisible: Bool = true

    /// Debug visualization flags.
    public var debugVisuals: DebugVisuals = []

    public init() {}
}

// MARK: - Entity Modifier Extensions

extension EntityModifiable {
    // MARK: - Material Extensions
    // Note: .color() and .opacity() are defined in EntityModifiable.swift

    /// Apply a PBR (physically-based rendering) material.
    public func material(pbr baseColor: PrimitiveColor, roughness: Float = 0.5, metallic: Float = 0.0) -> Self {
        withDescriptor { descriptor in
            ensureVisualModifiers(&descriptor)
            descriptor.modifiers.visual?.pbrMaterial = PBRMaterial(
                baseColor: baseColor,
                roughness: roughness,
                metallic: metallic
            )
        }
    }

    /// Use an unlit material (ignores scene lighting).
    public func unlit() -> Self {
        withDescriptor { descriptor in
            ensureVisualModifiers(&descriptor)
            descriptor.modifiers.visual?.isUnlit = true
        }
    }

    // MARK: - Textures

    /// Apply a texture from the app bundle.
    public func texture(named name: String) -> Self {
        withDescriptor { descriptor in
            ensureVisualModifiers(&descriptor)
            descriptor.modifiers.visual?.textureName = name
        }
    }

    // MARK: - Effects

    /// Add a highlight effect (for selection/hover states).
    public func highlight(color: PrimitiveColor, intensity: Float = 1.0) -> Self {
        withDescriptor { descriptor in
            ensureVisualModifiers(&descriptor)
            descriptor.modifiers.visual?.highlight = HighlightEffect(color: color, intensity: intensity)
        }
    }

    /// Add an outline effect around the entity.
    public func outline(color: PrimitiveColor, width: Float = 0.02) -> Self {
        withDescriptor { descriptor in
            ensureVisualModifiers(&descriptor)
            descriptor.modifiers.visual?.outline = OutlineEffect(color: color, width: width)
        }
    }

    /// Add a glow/emissive effect.
    public func glow(color: PrimitiveColor, intensity: Float = 1.0) -> Self {
        withDescriptor { descriptor in
            ensureVisualModifiers(&descriptor)
            descriptor.modifiers.visual?.glow = GlowEffect(color: color, intensity: intensity)
        }
    }

    // MARK: - Animation

    /// Add a visual animation (runs on render side, not simulation).
    public func animation(_ animation: VisualAnimation) -> Self {
        withDescriptor { descriptor in
            ensureVisualModifiers(&descriptor)
            descriptor.modifiers.visual?.animations.append(animation)
        }
    }

    // MARK: - Visibility & Billboard

    /// Set whether the entity is visible.
    public func visible(_ isVisible: Bool) -> Self {
        withDescriptor { descriptor in
            ensureVisualModifiers(&descriptor)
            descriptor.modifiers.visual?.isVisible = isVisible
        }
    }

    /// Make the entity always face the camera.
    public func billboard() -> Self {
        withDescriptor { descriptor in
            ensureVisualModifiers(&descriptor)
            descriptor.modifiers.visual?.isBillboard = true
        }
    }

    /// Configure shadow behavior.
    public func shadow(_ config: ShadowConfiguration) -> Self {
        withDescriptor { descriptor in
            ensureVisualModifiers(&descriptor)
            descriptor.modifiers.visual?.shadow = config
        }
    }

    /// Enable or disable shadows.
    public func shadow(_ enabled: Bool) -> Self {
        shadow(enabled ? .enabled : .disabled)
    }

    // MARK: - Debug Visuals

    /// Show the collision shape wireframe.
    public func showCollider() -> Self {
        withDescriptor { descriptor in
            ensureVisualModifiers(&descriptor)
            descriptor.modifiers.visual?.debugVisuals.insert(.collider)
        }
    }

    /// Show the velocity vector.
    public func showVelocity() -> Self {
        withDescriptor { descriptor in
            ensureVisualModifiers(&descriptor)
            descriptor.modifiers.visual?.debugVisuals.insert(.velocity)
        }
    }

    /// Show the movement path/trajectory.
    public func showPath() -> Self {
        withDescriptor { descriptor in
            ensureVisualModifiers(&descriptor)
            descriptor.modifiers.visual?.debugVisuals.insert(.path)
        }
    }

    /// Show the entity ID label.
    public func showLabel() -> Self {
        withDescriptor { descriptor in
            ensureVisualModifiers(&descriptor)
            descriptor.modifiers.visual?.debugVisuals.insert(.label)
        }
    }

    /// Enable multiple debug visualizations.
    public func debugVisuals(_ visuals: DebugVisuals) -> Self {
        withDescriptor { descriptor in
            ensureVisualModifiers(&descriptor)
            descriptor.modifiers.visual?.debugVisuals = visuals
        }
    }
}

private func ensureVisualModifiers(_ descriptor: inout EntityDescriptor) {
    if descriptor.modifiers.visual == nil {
        descriptor.modifiers.visual = VisualModifiers()
    }
}
