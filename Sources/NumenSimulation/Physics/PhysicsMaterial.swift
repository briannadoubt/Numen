import Foundation
import NumenCore

// MARK: - Combine Mode

/// Defines how material properties are combined when two objects collide.
public enum CombineMode: String, Sendable, Codable, Hashable {
    /// Average: (a + b) / 2
    case average

    /// Minimum: min(a, b)
    case minimum

    /// Maximum: max(a, b)
    case maximum

    /// Multiply: a * b
    case multiply

    /// Geometric mean: sqrt(a * b) - default for most physics engines
    case geometric

    /// Combines two values using this mode.
    public func combine(_ a: Float, _ b: Float) -> Float {
        switch self {
        case .average:
            return (a + b) * 0.5
        case .minimum:
            return min(a, b)
        case .maximum:
            return max(a, b)
        case .multiply:
            return a * b
        case .geometric:
            return sqrt(a * b)
        }
    }
}

// MARK: - Physics Material

/// Defines physical surface properties for collision response.
///
/// Physics materials control friction and bounciness when objects collide.
/// Assign materials to colliders for consistent, realistic interactions.
@frozen
public struct PhysicsMaterial: Sendable, Codable, Hashable {
    /// Resistance to starting motion from rest.
    /// Higher values mean more force needed to start sliding.
    /// Range: [0, 1+] where 0 = frictionless, 1 = high friction
    public let staticFriction: Float

    /// Resistance during sliding motion.
    /// Typically lower than static friction.
    /// Range: [0, 1+] where 0 = frictionless, 1 = high friction
    public let dynamicFriction: Float

    /// Bounciness (coefficient of restitution).
    /// Range: [0, 1] where 0 = no bounce, 1 = perfect bounce
    public let restitution: Float

    /// How friction values are combined with other materials.
    public let frictionCombine: CombineMode

    /// How restitution values are combined with other materials.
    public let restitutionCombine: CombineMode

    /// Velocity threshold for static/dynamic friction transition.
    /// Below this speed, static friction applies.
    public let staticFrictionThreshold: Float

    public init(
        staticFriction: Float = 0.6,
        dynamicFriction: Float = 0.4,
        restitution: Float = 0.0,
        frictionCombine: CombineMode = .geometric,
        restitutionCombine: CombineMode = .geometric,
        staticFrictionThreshold: Float = 0.1
    ) {
        self.staticFriction = max(0, staticFriction)
        self.dynamicFriction = max(0, dynamicFriction)
        self.restitution = SimMath.clamp01(restitution)
        self.frictionCombine = frictionCombine
        self.restitutionCombine = restitutionCombine
        self.staticFrictionThreshold = max(0, staticFrictionThreshold)
    }

    /// Creates a material with equal static and dynamic friction.
    public init(
        friction: Float,
        restitution: Float = 0.0,
        frictionCombine: CombineMode = .geometric,
        restitutionCombine: CombineMode = .geometric
    ) {
        self.init(
            staticFriction: friction,
            dynamicFriction: friction,
            restitution: restitution,
            frictionCombine: frictionCombine,
            restitutionCombine: restitutionCombine
        )
    }
}

// MARK: - Material Combination

public extension PhysicsMaterial {
    /// Combines this material with another for collision response.
    ///
    /// Uses the combine modes from the first material (self).
    /// - Parameter other: The other material in the collision.
    /// - Returns: Combined material properties.
    func combined(with other: PhysicsMaterial) -> CombinedMaterial {
        CombinedMaterial(
            staticFriction: frictionCombine.combine(staticFriction, other.staticFriction),
            dynamicFriction: frictionCombine.combine(dynamicFriction, other.dynamicFriction),
            restitution: restitutionCombine.combine(restitution, other.restitution),
            staticFrictionThreshold: max(staticFrictionThreshold, other.staticFrictionThreshold)
        )
    }

    /// Returns the appropriate friction coefficient based on relative velocity.
    func friction(atVelocity velocity: Float) -> Float {
        if abs(velocity) < staticFrictionThreshold {
            return staticFriction
        }
        return dynamicFriction
    }
}

// MARK: - Combined Material

/// Result of combining two physics materials.
/// Used during collision resolution.
@frozen
public struct CombinedMaterial: Sendable {
    public let staticFriction: Float
    public let dynamicFriction: Float
    public let restitution: Float
    public let staticFrictionThreshold: Float

    public init(
        staticFriction: Float,
        dynamicFriction: Float,
        restitution: Float,
        staticFrictionThreshold: Float = 0.1
    ) {
        self.staticFriction = staticFriction
        self.dynamicFriction = dynamicFriction
        self.restitution = restitution
        self.staticFrictionThreshold = staticFrictionThreshold
    }

    /// Returns the appropriate friction coefficient based on relative velocity.
    public func friction(atVelocity velocity: Float) -> Float {
        if abs(velocity) < staticFrictionThreshold {
            return staticFriction
        }
        return dynamicFriction
    }
}

// MARK: - Predefined Materials

public extension PhysicsMaterial {
    /// Default material with moderate friction and no bounce.
    static let `default` = PhysicsMaterial(
        staticFriction: 0.6,
        dynamicFriction: 0.4,
        restitution: 0.0
    )

    /// Metal surface - low friction, medium bounce.
    /// Good for metal objects, vehicles, machinery.
    static let metal = PhysicsMaterial(
        staticFriction: 0.5,
        dynamicFriction: 0.4,
        restitution: 0.3
    )

    /// Wood surface - medium friction, low bounce.
    /// Good for furniture, crates, floors.
    static let wood = PhysicsMaterial(
        staticFriction: 0.5,
        dynamicFriction: 0.35,
        restitution: 0.15
    )

    /// Rubber surface - high friction, high bounce.
    /// Good for balls, tires, elastic objects.
    static let rubber = PhysicsMaterial(
        staticFriction: 0.9,
        dynamicFriction: 0.8,
        restitution: 0.8
    )

    /// Ice surface - very low friction, low bounce.
    /// Good for ice rinks, frozen surfaces.
    static let ice = PhysicsMaterial(
        staticFriction: 0.05,
        dynamicFriction: 0.02,
        restitution: 0.1
    )

    /// Concrete surface - high friction, low bounce.
    /// Good for floors, walls, buildings.
    static let concrete = PhysicsMaterial(
        staticFriction: 0.75,
        dynamicFriction: 0.6,
        restitution: 0.1
    )

    /// Bouncy material - low friction, very high bounce.
    /// Good for bouncy balls, trampolines.
    static let bouncy = PhysicsMaterial(
        staticFriction: 0.3,
        dynamicFriction: 0.2,
        restitution: 0.95
    )

    /// Glass surface - low friction, medium-low bounce.
    /// Good for windows, mirrors, bottles.
    static let glass = PhysicsMaterial(
        staticFriction: 0.4,
        dynamicFriction: 0.25,
        restitution: 0.2
    )

    /// Stone surface - high friction, very low bounce.
    /// Good for rocks, stone floors, boulders.
    static let stone = PhysicsMaterial(
        staticFriction: 0.7,
        dynamicFriction: 0.55,
        restitution: 0.05
    )

    /// Fabric/cloth surface - high friction, no bounce.
    /// Good for rugs, curtains, soft objects.
    static let fabric = PhysicsMaterial(
        staticFriction: 0.8,
        dynamicFriction: 0.7,
        restitution: 0.0
    )

    /// Mud/dirt surface - very high friction, no bounce.
    /// Good for terrain, mud, soft ground.
    static let mud = PhysicsMaterial(
        staticFriction: 1.0,
        dynamicFriction: 0.8,
        restitution: 0.0
    )

    /// Frictionless surface - no friction, no bounce.
    /// Good for special effects, physics puzzles.
    static let frictionless = PhysicsMaterial(
        staticFriction: 0.0,
        dynamicFriction: 0.0,
        restitution: 0.0
    )
}

// MARK: - Material Builder

public extension PhysicsMaterial {
    /// Returns a copy with different static friction.
    func withStaticFriction(_ value: Float) -> PhysicsMaterial {
        PhysicsMaterial(
            staticFriction: value,
            dynamicFriction: dynamicFriction,
            restitution: restitution,
            frictionCombine: frictionCombine,
            restitutionCombine: restitutionCombine,
            staticFrictionThreshold: staticFrictionThreshold
        )
    }

    /// Returns a copy with different dynamic friction.
    func withDynamicFriction(_ value: Float) -> PhysicsMaterial {
        PhysicsMaterial(
            staticFriction: staticFriction,
            dynamicFriction: value,
            restitution: restitution,
            frictionCombine: frictionCombine,
            restitutionCombine: restitutionCombine,
            staticFrictionThreshold: staticFrictionThreshold
        )
    }

    /// Returns a copy with different restitution.
    func withRestitution(_ value: Float) -> PhysicsMaterial {
        PhysicsMaterial(
            staticFriction: staticFriction,
            dynamicFriction: dynamicFriction,
            restitution: value,
            frictionCombine: frictionCombine,
            restitutionCombine: restitutionCombine,
            staticFrictionThreshold: staticFrictionThreshold
        )
    }

    /// Returns a copy with different friction combine mode.
    func withFrictionCombine(_ mode: CombineMode) -> PhysicsMaterial {
        PhysicsMaterial(
            staticFriction: staticFriction,
            dynamicFriction: dynamicFriction,
            restitution: restitution,
            frictionCombine: mode,
            restitutionCombine: restitutionCombine,
            staticFrictionThreshold: staticFrictionThreshold
        )
    }

    /// Returns a copy with different restitution combine mode.
    func withRestitutionCombine(_ mode: CombineMode) -> PhysicsMaterial {
        PhysicsMaterial(
            staticFriction: staticFriction,
            dynamicFriction: dynamicFriction,
            restitution: restitution,
            frictionCombine: frictionCombine,
            restitutionCombine: mode,
            staticFrictionThreshold: staticFrictionThreshold
        )
    }

    /// Returns a copy with both friction values scaled.
    func withFrictionScale(_ scale: Float) -> PhysicsMaterial {
        PhysicsMaterial(
            staticFriction: staticFriction * scale,
            dynamicFriction: dynamicFriction * scale,
            restitution: restitution,
            frictionCombine: frictionCombine,
            restitutionCombine: restitutionCombine,
            staticFrictionThreshold: staticFrictionThreshold
        )
    }
}

// MARK: - Material Helpers

public extension PhysicsMaterial {
    /// Combines two materials using the higher-priority combine modes.
    ///
    /// Priority order: maximum > minimum > multiply > average > geometric
    /// This ensures predictable behavior regardless of collision order.
    static func combine(_ a: PhysicsMaterial, _ b: PhysicsMaterial) -> CombinedMaterial {
        let frictionMode = prioritizedMode(a.frictionCombine, b.frictionCombine)
        let restitutionMode = prioritizedMode(a.restitutionCombine, b.restitutionCombine)

        return CombinedMaterial(
            staticFriction: frictionMode.combine(a.staticFriction, b.staticFriction),
            dynamicFriction: frictionMode.combine(a.dynamicFriction, b.dynamicFriction),
            restitution: restitutionMode.combine(a.restitution, b.restitution),
            staticFrictionThreshold: max(a.staticFrictionThreshold, b.staticFrictionThreshold)
        )
    }

    /// Returns the higher priority combine mode.
    private static func prioritizedMode(_ a: CombineMode, _ b: CombineMode) -> CombineMode {
        let priority: [CombineMode] = [.maximum, .minimum, .multiply, .average, .geometric]

        let aIndex = priority.firstIndex(of: a) ?? priority.count
        let bIndex = priority.firstIndex(of: b) ?? priority.count

        return aIndex < bIndex ? a : b
    }
}
