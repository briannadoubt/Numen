import Foundation

// MARK: - Debris Color

/// Color for debris configuration.
public struct DebrisSpawnColor: Sendable, Equatable {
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

    // Preset colors
    public static let gray = DebrisSpawnColor(red: 0.6, green: 0.6, blue: 0.6)
    public static let gold = DebrisSpawnColor(red: 1.0, green: 0.84, blue: 0.0)
    public static let orange = DebrisSpawnColor(red: 1.0, green: 0.5, blue: 0.0)
    public static let white = DebrisSpawnColor(red: 1.0, green: 1.0, blue: 1.0)
    public static let brown = DebrisSpawnColor(red: 0.6, green: 0.4, blue: 0.2)
    public static let stone = DebrisSpawnColor(red: 0.5, green: 0.5, blue: 0.5)
}

// MARK: - Debris Configuration

/// Configuration for spawning visual debris.
/// This is used by the renderer to configure debris appearance and behavior.
public struct DSLDebrisConfiguration: Sendable {
    /// Mesh type for debris pieces.
    public enum MeshType: Sendable {
        case box(size: Float)
        case sphere(radius: Float)
        case random(minSize: Float, maxSize: Float)
    }

    /// The mesh type for debris pieces.
    public var meshType: MeshType

    /// Color tint for debris.
    public var color: DebrisSpawnColor

    /// Mass of each debris piece.
    public var mass: Float

    /// Bounciness of debris.
    public var restitution: Float

    /// Friction of debris.
    public var friction: Float

    /// Initial velocity magnitude range.
    public var velocityRange: ClosedRange<Float>

    /// Upward bias for initial velocity (0 = horizontal, 1 = fully upward).
    public var upwardBias: Float

    /// Angular velocity range (radians per second).
    public var angularVelocityRange: ClosedRange<Float>

    /// How long debris persists before despawning (seconds).
    public var lifetime: Float

    /// Whether debris should fade out before despawning.
    public var fadeOut: Bool

    public init(
        meshType: MeshType = .random(minSize: 0.05, maxSize: 0.15),
        color: DebrisSpawnColor = .gray,
        mass: Float = 0.1,
        restitution: Float = 0.3,
        friction: Float = 0.5,
        velocityRange: ClosedRange<Float> = 2.0...8.0,
        upwardBias: Float = 0.5,
        angularVelocityRange: ClosedRange<Float> = 1.0...5.0,
        lifetime: Float = 3.0,
        fadeOut: Bool = true
    ) {
        self.meshType = meshType
        self.color = color
        self.mass = max(0.001, mass)
        self.restitution = max(0, min(1, restitution))
        self.friction = max(0, min(1, friction))
        self.velocityRange = velocityRange
        self.upwardBias = max(0, min(1, upwardBias))
        self.angularVelocityRange = angularVelocityRange
        self.lifetime = max(0.1, lifetime)
        self.fadeOut = fadeOut
    }

    // MARK: - Presets

    /// Default debris configuration.
    public static let `default` = DSLDebrisConfiguration()

    /// Small, fast debris for explosions.
    public static let explosion = DSLDebrisConfiguration(
        meshType: .random(minSize: 0.03, maxSize: 0.1),
        color: .orange,
        mass: 0.05,
        restitution: 0.4,
        velocityRange: 5.0...15.0,
        upwardBias: 0.6,
        angularVelocityRange: 3.0...10.0,
        lifetime: 2.0
    )

    /// Heavier debris for destruction.
    public static let destruction = DSLDebrisConfiguration(
        meshType: .random(minSize: 0.1, maxSize: 0.3),
        mass: 0.5,
        restitution: 0.2,
        friction: 0.7,
        velocityRange: 2.0...6.0,
        upwardBias: 0.3,
        angularVelocityRange: 1.0...4.0,
        lifetime: 5.0
    )

    /// Shiny coin/collectible debris.
    public static let coins = DSLDebrisConfiguration(
        meshType: .box(size: 0.08),
        color: .gold,
        mass: 0.02,
        restitution: 0.5,
        velocityRange: 3.0...8.0,
        upwardBias: 0.7,
        angularVelocityRange: 5.0...15.0,
        lifetime: 1.5
    )

    /// Stone/rock debris.
    public static let stone = DSLDebrisConfiguration(
        meshType: .random(minSize: 0.05, maxSize: 0.2),
        color: .stone,
        mass: 0.3,
        restitution: 0.3,
        friction: 0.6,
        velocityRange: 2.0...5.0,
        upwardBias: 0.4,
        angularVelocityRange: 1.0...3.0,
        lifetime: 4.0
    )

    /// Lightweight sparkle particles.
    public static let sparkles = DSLDebrisConfiguration(
        meshType: .sphere(radius: 0.02),
        color: .white,
        mass: 0.01,
        restitution: 0.6,
        velocityRange: 1.0...4.0,
        upwardBias: 0.8,
        angularVelocityRange: 0.5...2.0,
        lifetime: 1.0
    )
}

// MARK: - Debris Spawn Request

/// A request to spawn debris, queued for the renderer.
public struct DebrisSpawnRequest: Sendable {
    /// Position to spawn debris.
    public let position: SimVec3

    /// Optional direction bias for debris velocity.
    public let direction: SimVec3?

    /// Spread factor around direction (0-1).
    public let spread: Float

    /// Number of debris pieces to spawn.
    public let count: Int

    /// Debris configuration.
    public let configuration: DSLDebrisConfiguration

    public init(
        position: SimVec3,
        direction: SimVec3? = nil,
        spread: Float = 0.5,
        count: Int,
        configuration: DSLDebrisConfiguration = .default
    ) {
        self.position = position
        self.direction = direction
        self.spread = spread
        self.count = count
        self.configuration = configuration
    }
}

// MARK: - Debris Spawner Registry

/// Registry for debris spawn handlers.
/// The renderer registers a handler, DSL code queues spawn requests.
public final class DebrisSpawnerRegistry: @unchecked Sendable {
    public static let shared = DebrisSpawnerRegistry()

    private var handler: (@Sendable (DebrisSpawnRequest) -> Void)?
    private var pendingRequests: [DebrisSpawnRequest] = []
    private let lock = NSLock()

    private init() {}

    /// Register a debris spawn handler (called by renderer).
    public func registerHandler(_ handler: @escaping @Sendable (DebrisSpawnRequest) -> Void) {
        lock.lock()
        defer { lock.unlock() }
        self.handler = handler

        // Process any pending requests
        for request in pendingRequests {
            handler(request)
        }
        pendingRequests.removeAll()
    }

    /// Unregister the handler.
    public func unregisterHandler() {
        lock.lock()
        defer { lock.unlock() }
        handler = nil
    }

    /// Queue a debris spawn request (called by DSL callbacks).
    public func spawn(_ request: DebrisSpawnRequest) {
        lock.lock()
        defer { lock.unlock() }

        if let handler = handler {
            handler(request)
        } else {
            // Queue for later if no handler registered yet
            pendingRequests.append(request)
        }
    }

    /// Clear all pending requests.
    public func clearPending() {
        lock.lock()
        defer { lock.unlock() }
        pendingRequests.removeAll()
    }
}

// MARK: - Global Debris Spawning Functions

/// Spawn debris at a position.
///
/// Usage:
/// ```swift
/// .onDespawn { context in
///     spawnDebris(at: context.position, count: 10, configuration: .coins)
/// }
/// ```
public func spawnDebris(
    at position: SimVec3,
    count: Int,
    configuration: DSLDebrisConfiguration = .default
) {
    let request = DebrisSpawnRequest(
        position: position,
        count: count,
        configuration: configuration
    )
    DebrisSpawnerRegistry.shared.spawn(request)
}

/// Spawn debris at a position with a direction bias.
///
/// Usage:
/// ```swift
/// .onCollision { context, info in
///     spawnDebris(
///         at: info.contactPoint,
///         direction: info.normal,
///         count: 15,
///         configuration: .stone
///     )
/// }
/// ```
public func spawnDebris(
    at position: SimVec3,
    direction: SimVec3,
    spread: Float = 0.5,
    count: Int,
    configuration: DSLDebrisConfiguration = .default
) {
    let request = DebrisSpawnRequest(
        position: position,
        direction: direction,
        spread: spread,
        count: count,
        configuration: configuration
    )
    DebrisSpawnerRegistry.shared.spawn(request)
}
