import Foundation
import NumenCore

/// A type that can appear inside a `NumenScene`.
/// Primitives, modeled entities, and groups all conform to this protocol.
public protocol NumenContent: Sendable {
    /// Collects this content into scene elements during scene building.
    func collect(into collector: inout SceneCollector)
}

/// Generates unique entity IDs for the DSL layer.
/// Uses an atomic counter to ensure thread-safety.
private let entityIDCounter = EntityIDCounter()

private final class EntityIDCounter: @unchecked Sendable {
    private var _value: UInt64 = 1 // Start at 1, 0 is reserved
    private let lock = NSLock()

    func next() -> EntityID {
        lock.lock()
        defer { lock.unlock() }
        let id = _value
        _value += 1
        return EntityID(rawValue: id)
    }
}

/// Generate a new unique EntityID for a DSL entity.
func generateEntityID() -> EntityID {
    entityIDCounter.next()
}

/// Internal collector that accumulates entities and configuration during scene building.
public struct SceneCollector: Sendable {
    public var entities: [EntityDescriptor] = []
    public var configuration: SceneConfiguration = SceneConfiguration()

    public init() {}

    public mutating func addEntity(_ entity: EntityDescriptor) {
        entities.append(entity)
    }
}

/// Describes an entity to be created in the scene.
/// This is the intermediate representation between DSL and engine.
public struct EntityDescriptor: Sendable, Identifiable {
    public let id: EntityID
    public var primitive: PrimitiveType
    public var transform: EntityTransform
    public var modifiers: EntityModifiers

    public init(
        id: EntityID? = nil,
        primitive: PrimitiveType,
        transform: EntityTransform = EntityTransform(),
        modifiers: EntityModifiers = EntityModifiers()
    ) {
        self.id = id ?? generateEntityID()
        self.primitive = primitive
        self.transform = transform
        self.modifiers = modifiers
    }
}

/// The visual primitive type for an entity.
public enum PrimitiveType: Sendable {
    case sphere(radius: Float, color: PrimitiveColor)
    case box(size: Float, color: PrimitiveColor)
    case box3D(width: Float, height: Float, depth: Float, color: PrimitiveColor)
    case ground(size: Float)
    case model(named: String)
}

/// Simple color representation for primitives.
/// Converted to platform color during rendering.
public struct PrimitiveColor: Sendable, Equatable {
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

    public static let white = PrimitiveColor(red: 1, green: 1, blue: 1)
    public static let black = PrimitiveColor(red: 0, green: 0, blue: 0)
    public static let red = PrimitiveColor(red: 1, green: 0, blue: 0)
    public static let green = PrimitiveColor(red: 0, green: 1, blue: 0)
    public static let blue = PrimitiveColor(red: 0, green: 0, blue: 1)
    public static let yellow = PrimitiveColor(red: 1, green: 1, blue: 0)
    public static let cyan = PrimitiveColor(red: 0, green: 1, blue: 1)
    public static let magenta = PrimitiveColor(red: 1, green: 0, blue: 1)
    public static let orange = PrimitiveColor(red: 1, green: 0.5, blue: 0)
    public static let purple = PrimitiveColor(red: 0.5, green: 0, blue: 0.5)
    public static let gray = PrimitiveColor(red: 0.5, green: 0.5, blue: 0.5)
    public static let gold = PrimitiveColor(red: 1, green: 0.84, blue: 0)
}

/// Transform data for an entity.
public struct EntityTransform: Sendable {
    public var position: SimVec3
    public var rotation: SimAngle
    public var scale: SimVec3

    public init(
        position: SimVec3 = .zero,
        rotation: SimAngle = .zero,
        scale: SimVec3 = .one
    ) {
        self.position = position
        self.rotation = rotation
        self.scale = scale
    }
}

/// Collected modifiers for an entity.
/// Each modifier category is optional; missing means default/disabled.
public struct EntityModifiers: Sendable, Equatable {
    // Visual - basic
    public var material: MaterialDescriptor?
    public var opacity: Float?

    // Visual - extended (Phase 10.5)
    public var visual: VisualModifiers?

    // Simulation (Phase 10.2)
    public var simulation: SimulationModifiers?

    // Input (Phase 10.3)
    public var input: InputModifiers?

    // Network (Phase 10.4)
    public var network: NetworkModifiers?

    // Lifecycle (Phase 10.6)
    public var lifecycle: LifecycleModifiers?

    // Animation (Phase 12.5)
    public var animation: AnimationModifiers?

    // Physics Joints (Phase 15.1)
    public var joints: JointModifiers?

    // Entity Attributes (Phase 15.2)
    public var attributes: AttributeModifiersStorage?

    public init() {}
}

/// Material configuration for rendering.
public enum MaterialDescriptor: Sendable, Equatable {
    case color(PrimitiveColor)
    case grid
    // Future: .pbr, .unlit, .texture
}

/// Scene-level configuration extracted from modifiers.
public struct SceneConfiguration: Sendable {
    public var tickRate: UInt16 = 60
    public var authority: EngineAuthorityMode = .singlePlayer
    public var interpolationDelay: UInt16 = 2
    public var camera: CameraConfiguration = .thirdPerson()

    /// Global gravity vector for the scene.
    /// Default is Earth gravity: (0, -9.81, 0).
    public var gravity: SimVec3 = SimVec3(x: 0, y: -9.81, z: 0)

    /// World bounds for collision. Entities are constrained within these bounds.
    public var worldBounds: WorldBoundsConfiguration?

    /// Whether to show physics debug visualization (collision bounds, velocity arrows, etc.).
    public var showsPhysicsDebug: Bool = false

    /// Whether to show interpolation debug overlay (buffer state, render delay, jitter, corrections).
    public var showsInterpolationDebug: Bool = false

    /// Network endpoint for multiplayer (server address for clients, or bind address for hosts).
    public var serverEndpoint: NetworkEndpoint?

    // MARK: - World Configuration (15.4)

    /// Deterministic random seed for the simulation.
    /// Same seed produces identical simulation results.
    public var randomSeed: UInt64?

    /// Maximum entity count for the world.
    public var maxEntities: Int?

    /// Cosine of the maximum angle (from vertical) that counts as "ground".
    /// Default is cos(45°) ≈ 0.707. Surfaces with normal.y >= this threshold
    /// are considered walkable ground. Lower values allow steeper slopes.
    public var groundThresholdCosine: Float?

    /// Physics solver quality preset.
    public var solverQuality: SolverQualityPreset?

    /// Custom solver iterations (overrides solverQuality preset if set).
    public var solverIterations: (velocity: Int, position: Int)?

    /// Baumgarte stabilization factor for position correction.
    public var solverBaumgarte: Float?

    /// Whether warm starting is enabled for the solver.
    public var solverWarmStarting: Bool?

    /// Global input parameters (max speed, damping).
    public var inputParameters: InputParameterDefaults?

    // MARK: - Network Configuration (15.5)

    /// Maximum bytes to send per tick (bandwidth throttling).
    public var maxBytesPerTick: Int?

    /// Snapshot emission cadence in ticks (1 = every tick, 2 = every other tick).
    public var snapshotCadenceTicks: UInt32?

    /// Network LOD configuration for distance-based decimation.
    public var networkLOD: NetworkLODConfiguration?

    /// Whether to prioritize snapshot sends by proximity.
    public var prioritizeByProximity: Bool?

    /// Idle client timeout in seconds.
    public var sessionTimeoutSeconds: TimeInterval?

    /// Maximum commands per client per tick.
    public var maxCommandsPerTick: Int?

    /// Minimum compression savings ratio (0-1) to use delta compression.
    public var compressionThresholdRatio: Double?

    // MARK: - Prediction Configuration (15.6)

    /// Whether client-side prediction is enabled.
    public var predictionEnabled: Bool?

    /// Whether state reconciliation is allowed.
    public var reconciliationEnabled: Bool?

    /// Maximum ticks to predict ahead.
    public var maxPredictionTicks: UInt16?

    /// Number of ticks of history to keep for reconciliation.
    public var reconciliationLookbackTicks: UInt16?

    /// Number of ticks to blend corrections over.
    public var correctionSmoothingTicks: UInt16?

    /// Position threshold (world units) below which corrections are skipped.
    public var correctionPositionThreshold: Float?

    // MARK: - Broad Phase Configuration (15.7)

    /// Broad phase algorithm selection for collision detection.
    public var broadPhase: BroadPhasePreset?

    // MARK: - Debug Configuration (15.8)

    /// Debug visualization configuration.
    public var debug: DebugDSLConfiguration?

    /// Replay recording/playback configuration.
    public var replay: ReplayDSLConfiguration?

    // MARK: - Dedicated Server Configuration (15.9)

    /// Dedicated server configuration.
    public var server: ServerDSLConfiguration?

    // MARK: - Lag Compensation Configuration (17.6)

    /// Lag compensation configuration for hit detection rewind.
    public var lagCompensation: LagCompensationDSLConfiguration?

    /// Whether to show debug visualization of lag-compensated hit detection.
    /// Shows rewound entity positions when performing hit detection.
    public var showsLagCompensationDebug: Bool = false

    /// Configuration for lag compensation debug visualization elements.
    public var lagCompensationDebugVisualization: LagCompensationDebugVisualization?

    public init() {}
}

/// Broad phase algorithm presets for collision detection.
public enum BroadPhasePreset: Sendable, Equatable {
    /// Uniform spatial grid - good for uniformly distributed objects.
    case uniformGrid(cellSize: Float)

    /// Dynamic bounding volume hierarchy - general purpose, good for clustered objects.
    case dynamicBVH

    /// Sweep and prune along a specific axis - good for side-scrollers.
    case sweepAndPrune(axis: SimAxis)

    /// Use default broad phase algorithm.
    case automatic
}

// MARK: - Debug & Replay Configuration (15.8)

/// Debug visualization and logging configuration for the DSL.
public struct DebugDSLConfiguration: Sendable, Equatable {
    // MARK: - Physics Visualization

    /// Show collision shapes (bounding boxes, spheres, capsules).
    public var showColliders: Bool

    /// Show contact points during collisions.
    public var showContacts: Bool

    /// Show force vectors applied to entities.
    public var showForces: Bool

    // MARK: - Visual Feedback

    /// Show trajectory trails behind moving entities.
    public var showTrajectories: Bool

    /// Duration in seconds to display trajectory trails.
    public var trajectoryDuration: Float

    /// Color for selection outlines. Nil disables selection outlines.
    public var selectionOutlineColor: PrimitiveColor?

    /// Enable hit flash effect when collisions occur.
    public var hitFlashEnabled: Bool

    // MARK: - Logging

    /// Log verbosity level.
    public var logLevel: DebugLogLevel

    /// Enable network packet tracing.
    public var networkTraceEnabled: Bool

    /// Enable determinism verification checks.
    public var determinismChecksEnabled: Bool

    public init(
        showColliders: Bool = false,
        showContacts: Bool = false,
        showForces: Bool = false,
        showTrajectories: Bool = false,
        trajectoryDuration: Float = 1.0,
        selectionOutlineColor: PrimitiveColor? = nil,
        hitFlashEnabled: Bool = true,
        logLevel: DebugLogLevel = .info,
        networkTraceEnabled: Bool = false,
        determinismChecksEnabled: Bool = true
    ) {
        self.showColliders = showColliders
        self.showContacts = showContacts
        self.showForces = showForces
        self.showTrajectories = showTrajectories
        self.trajectoryDuration = trajectoryDuration
        self.selectionOutlineColor = selectionOutlineColor
        self.hitFlashEnabled = hitFlashEnabled
        self.logLevel = logLevel
        self.networkTraceEnabled = networkTraceEnabled
        self.determinismChecksEnabled = determinismChecksEnabled
    }

    /// Default configuration with physics debug enabled.
    public static let physicsDebug = DebugDSLConfiguration(
        showColliders: true,
        showContacts: true,
        showForces: true
    )
}

/// Log verbosity levels for debug configuration.
public enum DebugLogLevel: String, Sendable, Equatable {
    /// No logging output.
    case silent
    /// Only error messages.
    case error
    /// Errors and warnings.
    case warning
    /// Errors, warnings, and informational messages.
    case info
    /// Detailed debugging information.
    case debug
    /// Maximum verbosity with trace-level details.
    case trace
}

/// Replay recording and playback configuration for the DSL.
public struct ReplayDSLConfiguration: Sendable, Equatable {
    /// Replay mode.
    public var mode: ReplayMode

    /// Storage path for replay files.
    /// If nil, uses a default location.
    public var storagePath: String?

    /// Whether to automatically play the most recent replay on startup (playback mode only).
    public var autoPlayMostRecent: Bool

    public init(
        mode: ReplayMode = .disabled,
        storagePath: String? = nil,
        autoPlayMostRecent: Bool = false
    ) {
        self.mode = mode
        self.storagePath = storagePath
        self.autoPlayMostRecent = autoPlayMostRecent
    }

    /// Configuration for recording replays to a directory.
    public static func recording(path: String? = nil) -> ReplayDSLConfiguration {
        ReplayDSLConfiguration(mode: .recording, storagePath: path)
    }

    /// Configuration for playing back a specific replay file.
    public static func playback(_ file: String, autoPlay: Bool = true) -> ReplayDSLConfiguration {
        ReplayDSLConfiguration(mode: .playback, storagePath: file, autoPlayMostRecent: autoPlay)
    }
}

/// Replay operational mode.
public enum ReplayMode: String, Sendable, Equatable {
    /// Replay is disabled.
    case disabled
    /// Recording inputs and state for later playback.
    case recording
    /// Playing back a previously recorded replay.
    case playback
}

// MARK: - Dedicated Server Configuration (15.9)

/// Dedicated server configuration for the DSL.
/// These options are only used when the scene is running in dedicated server mode.
public struct ServerDSLConfiguration: Sendable, Equatable {
    /// Region hint for matchmaking (e.g., "us-west-2", "eu-central-1").
    /// This is informational and helps clients find nearby servers.
    public var regionHint: String?

    /// Whether this server should be visible in the server browser.
    public var advertisesLobby: Bool

    /// URL endpoint for sending server metrics.
    public var metricsEndpoint: URL?

    /// Number of seconds of idle time after which the server will auto-suspend.
    /// Used for serverless deployments to reduce costs.
    public var autoSuspendAfterSecondsIdle: UInt32?

    /// Maximum number of players allowed on this server.
    public var maxPlayers: Int?

    public init(
        regionHint: String? = nil,
        advertisesLobby: Bool = false,
        metricsEndpoint: URL? = nil,
        autoSuspendAfterSecondsIdle: UInt32? = nil,
        maxPlayers: Int? = nil
    ) {
        self.regionHint = regionHint
        self.advertisesLobby = advertisesLobby
        self.metricsEndpoint = metricsEndpoint
        self.autoSuspendAfterSecondsIdle = autoSuspendAfterSecondsIdle
        self.maxPlayers = maxPlayers
    }

    /// Create a basic server configuration with a region.
    public static func region(_ region: String) -> ServerDSLConfiguration {
        ServerDSLConfiguration(regionHint: region)
    }

    /// Create a public server configuration visible in server browser.
    public static func publicServer(region: String, maxPlayers: Int) -> ServerDSLConfiguration {
        ServerDSLConfiguration(
            regionHint: region,
            advertisesLobby: true,
            maxPlayers: maxPlayers
        )
    }
}

/// Physics solver quality presets.
public enum SolverQualityPreset: Sendable, Equatable {
    /// Fast configuration for mobile/performance-constrained scenarios.
    /// 4 velocity iterations, 2 position iterations.
    case fast

    /// Balanced configuration for most games.
    /// 6 velocity iterations, 3 position iterations.
    case balanced

    /// High quality configuration for precise simulations.
    /// 10 velocity iterations, 4 position iterations.
    case highQuality

    /// Custom configuration with explicit iteration counts.
    case custom(velocityIterations: Int, positionIterations: Int)
}

/// Global input parameter defaults for the scene.
public struct InputParameterDefaults: Sendable, Equatable {
    /// Default maximum movement speed.
    public var maxSpeed: Float

    /// Default damping factor for velocity.
    public var damping: Float

    public init(maxSpeed: Float = 10.0, damping: Float = 0.98) {
        self.maxSpeed = maxSpeed
        self.damping = damping
    }
}

/// Network LOD configuration for distance-based snapshot decimation.
public struct NetworkLODConfiguration: Sendable, Equatable {
    /// Distance (in world units) after which a client is considered "far"
    /// and snapshot sends may be decimated.
    public var falloffDistance: Float

    /// How many ticks to skip for far clients (1 = no decimation).
    public var farTickStride: UInt16

    public init(falloffDistance: Float = 100.0, farTickStride: UInt16 = 3) {
        self.falloffDistance = falloffDistance
        self.farTickStride = farTickStride
    }
}

/// Reconciliation configuration for client-side prediction correction.
public struct ReconciliationConfiguration: Sendable, Equatable {
    /// Number of ticks of history to keep for reconciliation rollback.
    public var lookbackTicks: UInt16

    /// Number of ticks to blend corrections over.
    public var smoothingTicks: UInt16

    /// Position threshold (world units) below which corrections are skipped.
    public var positionThreshold: Float

    public init(
        lookbackTicks: UInt16 = 12,
        smoothingTicks: UInt16 = 2,
        positionThreshold: Float = 0.05
    ) {
        self.lookbackTicks = lookbackTicks
        self.smoothingTicks = smoothingTicks
        self.positionThreshold = positionThreshold
    }

    public static let `default` = ReconciliationConfiguration()
}

/// Configuration for world collision bounds.
public struct WorldBoundsConfiguration: Sendable, Equatable {
    /// Center of the world bounds.
    public var center: SimVec3

    /// Half-extents of the world bounds (distance from center to edge).
    public var halfExtents: SimVec3

    public init(center: SimVec3 = .zero, halfExtents: SimVec3) {
        self.center = center
        self.halfExtents = halfExtents
    }

    /// Create world bounds as a box centered at origin.
    public static func box(size: Float) -> WorldBoundsConfiguration {
        WorldBoundsConfiguration(
            center: .zero,
            halfExtents: SimVec3(x: size / 2, y: size / 2, z: size / 2)
        )
    }

    /// Create world bounds as a play area with floor at y=0.
    /// Entities cannot fall below the floor or leave the arena.
    public static func arena(width: Float, depth: Float, height: Float = 100) -> WorldBoundsConfiguration {
        WorldBoundsConfiguration(
            center: SimVec3(x: 0, y: height / 2, z: 0),
            halfExtents: SimVec3(x: width / 2, y: height / 2, z: depth / 2)
        )
    }
}

// MARK: - Camera Configuration

/// Camera mode presets for common game camera behaviors.
public enum CameraMode: Sendable, Equatable {
    /// Third-person camera that orbits the player. Camera yaw controls player direction.
    /// Default for most action games.
    case thirdPerson(distance: Float = 5.0, height: Float = 2.0)

    /// First-person camera attached to the player's head position.
    case firstPerson(eyeHeight: Float = 1.6)

    /// Orbit camera that circles around a target. Good for inspection/editor views.
    case orbit(distance: Float = 3.0, elevation: Float = 1.0)

    /// Free-flying camera not attached to any entity. Good for spectator mode.
    case freeFly

    /// Fixed camera at a specific position looking at a target.
    case fixed(position: SimVec3, lookAt: SimVec3)

    /// Side-scrolling 2D-style camera that follows player on X/Y plane.
    case sideScroll(distance: Float = 10.0, offset: SimVec3 = .zero)
}

// MARK: - Lag Compensation Configuration (17.6)

/// Lag compensation configuration for the DSL.
/// Controls server-side hit detection rewind.
public struct LagCompensationDSLConfiguration: Sendable, Equatable {
    /// Whether lag compensation is enabled.
    public var enabled: Bool

    /// Maximum number of ticks the server will rewind for hit detection.
    public var maxRewindTicks: Int?

    /// Maximum rewind window in milliseconds (alternative to ticks).
    /// Converted to ticks based on tick rate.
    public var maxRewindMs: Int?

    /// Whether to rewind static geometry (usually false).
    public var rewindStaticGeometry: Bool?

    public init(
        enabled: Bool = true,
        maxRewindTicks: Int? = nil,
        maxRewindMs: Int? = nil,
        rewindStaticGeometry: Bool? = nil
    ) {
        self.enabled = enabled
        self.maxRewindTicks = maxRewindTicks
        self.maxRewindMs = maxRewindMs
        self.rewindStaticGeometry = rewindStaticGeometry
    }

    /// Convert milliseconds to ticks at a given tick rate.
    public func resolvedMaxRewindTicks(tickRate: UInt16) -> Int {
        if let ticks = maxRewindTicks {
            return ticks
        }
        if let ms = maxRewindMs {
            return ms * Int(tickRate) / 1000
        }
        return 12  // Default: ~200ms at 60Hz
    }
}

/// Debug visualization configuration for lag compensation.
/// Controls what visual elements are shown when debugging is enabled.
public struct LagCompensationDebugVisualization: Sendable, Equatable {
    /// Show ghost entities at historical (rewound) positions.
    public var showGhosts: Bool

    /// Show ghost at current position for comparison.
    public var showCurrentPosition: Bool

    /// Show raycast lines from shooter to hit point.
    public var showRaycasts: Bool

    /// How long hit visualization remains visible (seconds).
    public var hitDisplayDuration: Float

    public init(
        showGhosts: Bool = true,
        showCurrentPosition: Bool = true,
        showRaycasts: Bool = true,
        hitDisplayDuration: Float = 1.0
    ) {
        self.showGhosts = showGhosts
        self.showCurrentPosition = showCurrentPosition
        self.showRaycasts = showRaycasts
        self.hitDisplayDuration = hitDisplayDuration
    }

    /// Default configuration showing all visualization elements.
    public static let all = LagCompensationDebugVisualization()

    /// Show only ghost entities, no raycasts.
    public static let ghostsOnly = LagCompensationDebugVisualization(showRaycasts: false)

    /// Show only raycasts, no ghosts.
    public static let raycastsOnly = LagCompensationDebugVisualization(showGhosts: false, showCurrentPosition: false)
}

/// Configuration for camera behavior and controls.
public struct CameraConfiguration: Sendable, Equatable {
    /// The camera mode preset.
    public var mode: CameraMode

    /// How quickly the camera catches up to target (0 = instant, 1 = very slow).
    public var smoothing: Float

    /// Whether player movement is relative to camera direction.
    /// When true (default for thirdPerson), WASD moves relative to where camera faces.
    public var cameraRelativeMovement: Bool

    /// Sensitivity for look input (mouse/right stick).
    public var lookSensitivity: Float

    /// Whether to invert Y-axis for look input.
    public var invertY: Bool

    /// Pitch limits in radians (min, max). Prevents camera from flipping.
    public var pitchLimits: (min: Float, max: Float)

    public init(
        mode: CameraMode = .thirdPerson(),
        smoothing: Float = 0.15,
        cameraRelativeMovement: Bool = true,
        lookSensitivity: Float = 0.003,
        invertY: Bool = false,
        pitchLimits: (min: Float, max: Float) = (-1.4, 0.2)
    ) {
        self.mode = mode
        self.smoothing = smoothing
        self.cameraRelativeMovement = cameraRelativeMovement
        self.lookSensitivity = lookSensitivity
        self.invertY = invertY
        self.pitchLimits = pitchLimits
    }

    // MARK: - Convenience Constructors

    /// Standard third-person camera setup. Camera yaw affects player movement direction.
    public static func thirdPerson(
        distance: Float = 5.0,
        height: Float = 2.0,
        smoothing: Float = 0.15
    ) -> CameraConfiguration {
        CameraConfiguration(
            mode: .thirdPerson(distance: distance, height: height),
            smoothing: smoothing,
            cameraRelativeMovement: true
        )
    }

    /// First-person camera attached to player.
    public static func firstPerson(
        eyeHeight: Float = 1.6,
        lookSensitivity: Float = 0.002
    ) -> CameraConfiguration {
        CameraConfiguration(
            mode: .firstPerson(eyeHeight: eyeHeight),
            smoothing: 0,
            cameraRelativeMovement: true,
            lookSensitivity: lookSensitivity
        )
    }

    /// Orbit camera for inspection/editor views.
    public static func orbit(
        distance: Float = 3.0,
        elevation: Float = 1.0
    ) -> CameraConfiguration {
        CameraConfiguration(
            mode: .orbit(distance: distance, elevation: elevation),
            smoothing: 0.18,
            cameraRelativeMovement: false
        )
    }

    /// Free-flying spectator camera.
    public static func freeFly() -> CameraConfiguration {
        CameraConfiguration(
            mode: .freeFly,
            smoothing: 0.1,
            cameraRelativeMovement: false
        )
    }

    /// Side-scrolling 2D camera.
    public static func sideScroll(
        distance: Float = 10.0,
        offset: SimVec3 = .zero
    ) -> CameraConfiguration {
        CameraConfiguration(
            mode: .sideScroll(distance: distance, offset: offset),
            smoothing: 0.12,
            cameraRelativeMovement: false
        )
    }

    // MARK: - Equatable

    public static func == (lhs: CameraConfiguration, rhs: CameraConfiguration) -> Bool {
        lhs.mode == rhs.mode &&
        lhs.smoothing == rhs.smoothing &&
        lhs.cameraRelativeMovement == rhs.cameraRelativeMovement &&
        lhs.lookSensitivity == rhs.lookSensitivity &&
        lhs.invertY == rhs.invertY &&
        lhs.pitchLimits.min == rhs.pitchLimits.min &&
        lhs.pitchLimits.max == rhs.pitchLimits.max
    }
}
