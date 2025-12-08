#if canImport(RealityKit)
import Foundation
import RealityKit
import NumenCore

// MARK: - Debris Color

/// Simple color type for debris configuration.
public struct DebrisColor: Sendable, Equatable {
    public var red: Float
    public var green: Float
    public var blue: Float
    public var alpha: Float

    public init(red: Float, green: Float, blue: Float, alpha: Float = 1.0) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }

    /// Gray color.
    public static let gray = DebrisColor(red: 0.5, green: 0.5, blue: 0.5)

    /// White color.
    public static let white = DebrisColor(red: 1.0, green: 1.0, blue: 1.0)

    /// Orange color (for fire/explosion effects).
    public static let orange = DebrisColor(red: 1.0, green: 0.5, blue: 0.0)

    /// Brown color (for dirt/debris).
    public static let brown = DebrisColor(red: 0.6, green: 0.4, blue: 0.2)
}

// MARK: - Debris Configuration

/// Configuration for spawning visual debris.
public struct DebrisConfiguration: Sendable {
    /// Mesh resource type for debris pieces.
    public enum MeshType: Sendable {
        case box(size: Float)
        case sphere(radius: Float)
        case random(minSize: Float, maxSize: Float)
    }

    /// The mesh type for debris pieces.
    public var meshType: MeshType

    /// Color tint for debris material.
    public var color: DebrisColor

    /// Whether debris should use unlit material.
    public var isUnlit: Bool

    /// Mass of each debris piece (affects physics behavior).
    public var mass: Float

    /// Bounciness of debris.
    public var restitution: Float

    /// Friction of debris.
    public var friction: Float

    /// Initial velocity magnitude range (random within range).
    public var velocityRange: ClosedRange<Float>

    /// Upward bias for initial velocity (0 = horizontal, 1 = fully upward).
    public var upwardBias: Float

    /// Angular velocity range (radians per second).
    public var angularVelocityRange: ClosedRange<Float>

    /// How long debris persists before despawning (seconds).
    public var lifetime: Float

    /// Whether debris should fade out before despawning.
    public var fadeOut: Bool

    /// Fade duration (seconds) before despawn.
    public var fadeDuration: Float

    public init(
        meshType: MeshType = .random(minSize: 0.05, maxSize: 0.15),
        color: DebrisColor = DebrisColor(red: 0.6, green: 0.6, blue: 0.6, alpha: 1.0),
        isUnlit: Bool = false,
        mass: Float = 0.1,
        restitution: Float = 0.3,
        friction: Float = 0.5,
        velocityRange: ClosedRange<Float> = 2.0...8.0,
        upwardBias: Float = 0.5,
        angularVelocityRange: ClosedRange<Float> = 1.0...5.0,
        lifetime: Float = 3.0,
        fadeOut: Bool = true,
        fadeDuration: Float = 0.5
    ) {
        self.meshType = meshType
        self.color = color
        self.isUnlit = isUnlit
        self.mass = max(0.001, mass)
        self.restitution = max(0, min(1, restitution))
        self.friction = max(0, min(1, friction))
        self.velocityRange = velocityRange
        self.upwardBias = max(0, min(1, upwardBias))
        self.angularVelocityRange = angularVelocityRange
        self.lifetime = max(0.1, lifetime)
        self.fadeOut = fadeOut
        self.fadeDuration = max(0, fadeDuration)
    }

    // MARK: - Presets

    public static let `default` = DebrisConfiguration()

    /// Small, fast debris for explosions.
    public static let explosion = DebrisConfiguration(
        meshType: MeshType.random(minSize: 0.03, maxSize: 0.1),
        mass: 0.05,
        restitution: 0.4,
        velocityRange: 5.0...15.0,
        upwardBias: 0.6,
        angularVelocityRange: 3.0...10.0,
        lifetime: 2.0
    )

    /// Heavier debris for destruction.
    public static let destruction = DebrisConfiguration(
        meshType: MeshType.random(minSize: 0.1, maxSize: 0.3),
        mass: 0.5,
        restitution: 0.2,
        friction: 0.7,
        velocityRange: 2.0...6.0,
        upwardBias: 0.3,
        angularVelocityRange: 1.0...4.0,
        lifetime: 5.0
    )

    /// Lightweight particles.
    public static let particles = DebrisConfiguration(
        meshType: MeshType.sphere(radius: 0.02),
        mass: 0.01,
        restitution: 0.6,
        velocityRange: 1.0...4.0,
        upwardBias: 0.8,
        angularVelocityRange: 0.5...2.0,
        lifetime: 2.0
    )
}

// MARK: - Tracked Debris

/// A piece of debris being tracked by the system.
private struct TrackedDebris {
    let entity: ModelEntity
    let spawnTime: Date
    let lifetime: Float
    let fadeOut: Bool
    let fadeDuration: Float
    var isMarkedForRemoval: Bool = false
}

// MARK: - Visual Debris System

/// Manages visual-only debris using RealityKit physics.
///
/// Debris is spawned in response to simulation events (explosions, breaks, impacts)
/// and handled entirely by RealityKit physics. This provides visually rich effects
/// without affecting the authoritative simulation.
///
/// Features:
/// - Automatic lifetime management and despawning
/// - Optional fade-out before despawn
/// - Collision with authoritative bodies
/// - Entity pooling for performance
@MainActor
public final class VisualDebrisSystem {
    /// Collision group for debris.
    public let collisionGroup: CollisionGroup

    /// Currently active debris pieces.
    private var activeDebris: [TrackedDebris] = []

    /// Pool of reusable debris entities.
    private var debrisPool: [ModelEntity] = []

    /// Maximum number of debris pieces allowed.
    public var maxDebrisCount: Int = 200

    /// Root anchor for spawning debris.
    private weak var rootAnchor: Entity?

    /// Material cache for performance.
    private var materialCache: [String: RealityKit.Material] = [:]

    public init(collisionGroup: CollisionGroup = CollisionGroup(rawValue: 1 << 1)) {
        self.collisionGroup = collisionGroup
    }

    /// Attach to a root anchor for spawning debris.
    public func attach(to anchor: Entity) {
        rootAnchor = anchor
    }

    /// Spawn debris at a position with the given configuration.
    ///
    /// - Parameters:
    ///   - position: World position to spawn debris.
    ///   - count: Number of debris pieces to spawn.
    ///   - configuration: Debris configuration (size, velocity, lifetime, etc.).
    public func spawn(
        at position: SimVec3,
        count: Int,
        configuration: DebrisConfiguration = .default
    ) {
        guard let anchor = rootAnchor else { return }

        // Limit debris count
        let spawnCount = min(count, maxDebrisCount - activeDebris.count)
        guard spawnCount > 0 else { return }

        for _ in 0..<spawnCount {
            let entity = obtainDebrisEntity(configuration: configuration)

            // Position at spawn point
            entity.position = SIMD3<Float>(position.x, position.y, position.z)

            // Random velocity
            let speed = Float.random(in: configuration.velocityRange)
            let direction = randomDirection(upwardBias: configuration.upwardBias)
            let velocity = direction * speed

            // Random angular velocity
            let angularSpeed = Float.random(in: configuration.angularVelocityRange)
            let angularAxis = randomUnitVector()
            let angularVelocity = angularAxis * angularSpeed

            // Apply physics motion
            entity.physicsMotion = PhysicsMotionComponent(
                linearVelocity: velocity,
                angularVelocity: angularVelocity
            )

            // Add to scene
            anchor.addChild(entity)
            entity.isEnabled = true

            // Track for lifetime management
            activeDebris.append(TrackedDebris(
                entity: entity,
                spawnTime: Date(),
                lifetime: configuration.lifetime,
                fadeOut: configuration.fadeOut,
                fadeDuration: configuration.fadeDuration
            ))
        }
    }

    /// Spawn debris with an initial velocity direction.
    ///
    /// - Parameters:
    ///   - position: World position to spawn debris.
    ///   - direction: Primary direction for debris (will be randomized slightly).
    ///   - spread: How much to randomize around the direction (0-1).
    ///   - count: Number of debris pieces.
    ///   - configuration: Debris configuration.
    public func spawn(
        at position: SimVec3,
        direction: SimVec3,
        spread: Float = 0.5,
        count: Int,
        configuration: DebrisConfiguration = .default
    ) {
        guard let anchor = rootAnchor else { return }

        let spawnCount = min(count, maxDebrisCount - activeDebris.count)
        guard spawnCount > 0 else { return }

        let normalizedDir = normalize(direction)

        for _ in 0..<spawnCount {
            let entity = obtainDebrisEntity(configuration: configuration)
            entity.position = SIMD3<Float>(position.x, position.y, position.z)

            // Randomize around direction
            let randomOffset = randomUnitVector() * spread
            let finalDir = normalize(SIMD3<Float>(
                normalizedDir.x + randomOffset.x,
                normalizedDir.y + randomOffset.y,
                normalizedDir.z + randomOffset.z
            ))

            let speed = Float.random(in: configuration.velocityRange)
            let velocity = finalDir * speed

            let angularSpeed = Float.random(in: configuration.angularVelocityRange)
            let angularVelocity = randomUnitVector() * angularSpeed

            entity.physicsMotion = PhysicsMotionComponent(
                linearVelocity: velocity,
                angularVelocity: angularVelocity
            )

            anchor.addChild(entity)
            entity.isEnabled = true

            activeDebris.append(TrackedDebris(
                entity: entity,
                spawnTime: Date(),
                lifetime: configuration.lifetime,
                fadeOut: configuration.fadeOut,
                fadeDuration: configuration.fadeDuration
            ))
        }
    }

    /// Update the debris system. Call every frame.
    public func update() {
        let now = Date()

        for i in activeDebris.indices.reversed() {
            let debris = activeDebris[i]
            let age = Float(now.timeIntervalSince(debris.spawnTime))

            if age >= debris.lifetime {
                // Remove debris
                debris.entity.removeFromParent()
                debris.entity.isEnabled = false
                debrisPool.append(debris.entity)
                activeDebris.remove(at: i)
            } else if debris.fadeOut && age >= (debris.lifetime - debris.fadeDuration) {
                // Fade out
                let fadeProgress = (age - (debris.lifetime - debris.fadeDuration)) / debris.fadeDuration
                let alpha = 1.0 - fadeProgress

                // Scale down as a visual fade effect
                let scale = max(0.1, alpha)
                debris.entity.scale = SIMD3<Float>(repeating: scale)
            }
        }
    }

    /// Remove all active debris immediately.
    public func reset() {
        for debris in activeDebris {
            debris.entity.removeFromParent()
            debris.entity.isEnabled = false
            debrisPool.append(debris.entity)
        }
        activeDebris.removeAll()
    }

    /// Current number of active debris pieces.
    public var activeCount: Int { activeDebris.count }

    // MARK: - Entity Pool

    private func obtainDebrisEntity(configuration: DebrisConfiguration) -> ModelEntity {
        if let pooled = debrisPool.popLast() {
            // Reconfigure pooled entity
            configureDebris(pooled, configuration: configuration)
            return pooled
        }

        // Create new entity
        let entity = ModelEntity()
        configureDebris(entity, configuration: configuration)
        return entity
    }

    private func configureDebris(_ entity: ModelEntity, configuration: DebrisConfiguration) {
        // Generate mesh
        let mesh: MeshResource
        var size: Float = 0.1

        switch configuration.meshType {
        case .box(let s):
            mesh = MeshResource.generateBox(size: s)
            size = s
        case .sphere(let radius):
            mesh = MeshResource.generateSphere(radius: radius)
            size = radius * 2
        case .random(let minSize, let maxSize):
            size = Float.random(in: minSize...maxSize)
            if Bool.random() {
                mesh = MeshResource.generateBox(size: size)
            } else {
                mesh = MeshResource.generateSphere(radius: size / 2)
            }
        }

        // Material
        let material = getMaterial(for: configuration)
        entity.model = ModelComponent(mesh: mesh, materials: [material])

        // Physics
        let shape = ShapeResource.generateSphere(radius: size / 2)
        entity.physicsBody = PhysicsBodyComponent(
            shapes: [shape],
            mass: configuration.mass,
            material: PhysicsMaterialResource.generate(
                friction: configuration.friction,
                restitution: configuration.restitution
            ),
            mode: .dynamic
        )

        // Collision - collide with authoritative bodies but not other debris
        entity.collision = CollisionComponent(
            shapes: [shape],
            filter: CollisionFilter(
                group: collisionGroup,
                mask: CollisionGroup.default  // Collide with authoritative
            )
        )

        entity.name = "VisualDebris"
        entity.scale = SIMD3<Float>(repeating: 1.0)
    }

    private func getMaterial(for configuration: DebrisConfiguration) -> RealityKit.Material {
        let key = "\(configuration.color.red)-\(configuration.color.green)-\(configuration.color.blue)-\(configuration.isUnlit)"

        if let cached = materialCache[key] {
            return cached
        }

        let color = PlatformColor(
            red: CGFloat(configuration.color.red),
            green: CGFloat(configuration.color.green),
            blue: CGFloat(configuration.color.blue),
            alpha: CGFloat(configuration.color.alpha)
        )

        let material: RealityKit.Material
        if configuration.isUnlit {
            if #available(iOS 15.0, macOS 12.0, visionOS 1.0, *) {
                material = UnlitMaterial(color: color)
            } else {
                material = SimpleMaterial(color: color, isMetallic: false)
            }
        } else {
            material = SimpleMaterial(color: color, isMetallic: false)
        }

        materialCache[key] = material
        return material
    }

    // MARK: - Random Helpers

    private func randomDirection(upwardBias: Float) -> SIMD3<Float> {
        // Generate random direction with upward bias
        let horizontal = randomUnitVector()

        // Mix horizontal with upward based on bias
        let upward = SIMD3<Float>(0, 1, 0)
        let mixed = normalize(horizontal * (1 - upwardBias) + upward * upwardBias)

        // Add some randomness to the final direction
        return normalize(mixed + randomUnitVector() * 0.3)
    }

    private func randomUnitVector() -> SIMD3<Float> {
        // Generate random point on unit sphere
        let theta = Float.random(in: 0...(2 * .pi))
        let phi = acos(Float.random(in: -1...1))

        return SIMD3<Float>(
            sin(phi) * cos(theta),
            sin(phi) * sin(theta),
            cos(phi)
        )
    }

    private func normalize(_ v: SIMD3<Float>) -> SIMD3<Float> {
        let length = sqrt(v.x * v.x + v.y * v.y + v.z * v.z)
        guard length > 0.0001 else { return SIMD3<Float>(0, 1, 0) }
        return v / length
    }

    private func normalize(_ v: SimVec3) -> SIMD3<Float> {
        let length = sqrt(v.x * v.x + v.y * v.y + v.z * v.z)
        guard length > 0.0001 else { return SIMD3<Float>(0, 1, 0) }
        return SIMD3<Float>(v.x / length, v.y / length, v.z / length)
    }
}
#endif
