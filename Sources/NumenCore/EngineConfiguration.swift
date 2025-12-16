import Foundation

/// Physics solver settings for SimulationConfiguration.
/// Controls constraint solver behavior and quality.
@frozen
public struct SolverSettings: Sendable, Codable, Equatable {
    /// Number of velocity constraint iterations.
    public var velocityIterations: Int

    /// Number of position correction iterations.
    public var positionIterations: Int

    /// Baumgarte stabilization factor for position correction.
    /// Range [0, 1]: 0 = no correction, 1 = full correction per step.
    public var baumgarte: Float

    /// Whether to use warm starting from previous frame.
    public var warmStarting: Bool

    public init(
        velocityIterations: Int = 8,
        positionIterations: Int = 3,
        baumgarte: Float = 0.2,
        warmStarting: Bool = true
    ) {
        self.velocityIterations = velocityIterations
        self.positionIterations = positionIterations
        self.baumgarte = baumgarte
        self.warmStarting = warmStarting
    }

    /// Fast configuration for mobile/performance-constrained scenarios.
    public static let fast = SolverSettings(velocityIterations: 4, positionIterations: 2, baumgarte: 0.15)

    /// Balanced configuration for most games.
    public static let balanced = SolverSettings()

    /// High quality configuration for precise simulations.
    public static let highQuality = SolverSettings(velocityIterations: 10, positionIterations: 4, baumgarte: 0.3)
}

/// Global input parameter defaults.
@frozen
public struct InputDefaults: Sendable, Codable, Equatable {
    /// Default maximum movement speed.
    public var maxSpeed: Float

    /// Default damping factor for velocity.
    public var damping: Float

    public init(maxSpeed: Float = 10.0, damping: Float = 0.98) {
        self.maxSpeed = maxSpeed
        self.damping = damping
    }
}

/// Broad phase collision detection algorithm settings.
@frozen
public struct BroadPhaseSettings: Sendable, Codable, Equatable {
    /// The algorithm type to use.
    public enum Algorithm: String, Sendable, Codable, Equatable {
        /// Brute force O(N²) - only for very small numbers of objects.
        case bruteForce
        /// Uniform spatial grid - good for uniformly distributed objects.
        case uniformGrid
        /// Dynamic bounding volume hierarchy - general purpose.
        case dynamicBVH
        /// Sweep and prune along a specific axis - good for side-scrollers.
        case sweepAndPrune
    }

    /// The algorithm to use.
    public var algorithm: Algorithm

    /// Cell size for uniform grid algorithm.
    public var gridCellSize: Float

    /// Axis for sweep-and-prune algorithm (0 = x, 1 = y, 2 = z).
    public var sweepAxis: Int

    public init(
        algorithm: Algorithm = .dynamicBVH,
        gridCellSize: Float = 2.0,
        sweepAxis: Int = 0
    ) {
        self.algorithm = algorithm
        self.gridCellSize = max(0.1, gridCellSize)
        self.sweepAxis = sweepAxis.clamped(to: 0...2)
    }

    public static let uniformGrid = BroadPhaseSettings(algorithm: .uniformGrid)
    public static let dynamicBVH = BroadPhaseSettings(algorithm: .dynamicBVH)
    public static let sweepAndPrune = BroadPhaseSettings(algorithm: .sweepAndPrune)
}

private extension Int {
    func clamped(to range: ClosedRange<Int>) -> Int {
        Swift.min(Swift.max(self, range.lowerBound), range.upperBound)
    }
}

/// Describes who is authoritative for the current simulation session. The runtime selects
/// scheduling and networking policies based on this mode per project/ARCHITECTURE.md §6.
public enum EngineAuthorityMode: String, Codable, Sendable {
    case singlePlayer
    case hostAuthority
    case dedicatedServer
}

/// Controls the cadence of the deterministic simulation step. The values map directly to the
/// scheduler described in project/ROADMAP.md Phase 1.
@frozen
public struct SimulationConfiguration: Sendable, Codable, Equatable {
    public var ticksPerSecond: UInt16
    public var interpolationDelayTicks: UInt16
    public var maxStepBatchesPerFrame: UInt8
    public var jitterBufferTicks: UInt8

    /// Global gravity vector applied to all dynamic entities.
    /// Default is Earth gravity: (0, -9.81, 0).
    /// Set to .zero for zero-gravity environments.
    public var gravity: SimVec3

    /// Cosine of the maximum angle (from vertical) that counts as "ground".
    /// Default is cos(45°) ≈ 0.707. Surfaces with normal.y >= this threshold
    /// are considered walkable ground. Lower values allow steeper slopes.
    public var groundThresholdCosine: Float

    // MARK: - World Configuration (15.4)

    /// Deterministic random seed for the simulation.
    /// Same seed produces identical simulation results.
    public var randomSeed: UInt64

    /// Maximum entity count for the world.
    public var maxEntityCount: Int

    /// Physics solver configuration.
    public var solver: SolverSettings

    /// Global input parameter defaults.
    public var inputDefaults: InputDefaults

    // MARK: - Broad Phase Configuration (15.7)

    /// Broad phase collision detection algorithm configuration.
    public var broadPhase: BroadPhaseSettings

    public init(
        ticksPerSecond: UInt16 = 60,
        interpolationDelayTicks: UInt16 = 2,
        maxStepBatchesPerFrame: UInt8 = 2,
        jitterBufferTicks: UInt8 = 4,
        gravity: SimVec3 = SimVec3(x: 0, y: -9.81, z: 0),
        groundThresholdCosine: Float = 0.707,
        randomSeed: UInt64 = 0,
        maxEntityCount: Int = 2_048,
        solver: SolverSettings = SolverSettings(),
        inputDefaults: InputDefaults = InputDefaults(),
        broadPhase: BroadPhaseSettings = BroadPhaseSettings()
    ) {
        precondition(ticksPerSecond > 0, "ticksPerSecond must be greater than zero")
        self.ticksPerSecond = ticksPerSecond
        self.interpolationDelayTicks = interpolationDelayTicks
        self.maxStepBatchesPerFrame = maxStepBatchesPerFrame
        self.jitterBufferTicks = jitterBufferTicks
        self.gravity = gravity
        self.groundThresholdCosine = groundThresholdCosine
        self.randomSeed = randomSeed
        self.maxEntityCount = maxEntityCount
        self.solver = solver
        self.inputDefaults = inputDefaults
        self.broadPhase = broadPhase
    }

    /// Duration of a single deterministic simulation step expressed in microseconds.
    public var fixedTimeStep: SimTime {
        SimTime.seconds(1.0 / Double(ticksPerSecond))
    }

    private enum CodingKeys: String, CodingKey {
        case ticksPerSecond
        case interpolationDelayTicks
        case maxStepBatchesPerFrame
        case jitterBufferTicks
        case gravity
        case groundThresholdCosine
        case randomSeed
        case maxEntityCount
        case solver
        case inputDefaults
        case broadPhase
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        ticksPerSecond = try container.decode(UInt16.self, forKey: .ticksPerSecond)
        interpolationDelayTicks = try container.decode(UInt16.self, forKey: .interpolationDelayTicks)
        maxStepBatchesPerFrame = try container.decode(UInt8.self, forKey: .maxStepBatchesPerFrame)
        jitterBufferTicks = try container.decode(UInt8.self, forKey: .jitterBufferTicks)
        gravity = try container.decodeIfPresent(SimVec3.self, forKey: .gravity) ?? SimVec3(x: 0, y: -9.81, z: 0)
        groundThresholdCosine = try container.decodeIfPresent(Float.self, forKey: .groundThresholdCosine) ?? 0.707
        randomSeed = try container.decodeIfPresent(UInt64.self, forKey: .randomSeed) ?? 0
        maxEntityCount = try container.decodeIfPresent(Int.self, forKey: .maxEntityCount) ?? 2_048
        solver = try container.decodeIfPresent(SolverSettings.self, forKey: .solver) ?? SolverSettings()
        inputDefaults = try container.decodeIfPresent(InputDefaults.self, forKey: .inputDefaults) ?? InputDefaults()
        broadPhase = try container.decodeIfPresent(BroadPhaseSettings.self, forKey: .broadPhase) ?? BroadPhaseSettings()
    }
}

/// Governs how aggressive the runtime should be when predicting local player movement and applying
/// reconciliations when authoritative snapshots arrive from the network.
@frozen
public struct PredictionConfiguration: Sendable, Codable, Equatable {
    public var isPredictionEnabled: Bool
    public var allowsStateReconciliation: Bool
    public var maxPredictionTicks: UInt16
    public var reconciliationLookbackTicks: UInt16
    /// Number of ticks to blend corrected snapshots against the previous prediction to mask pops.
    public var correctionSmoothingTicks: UInt16
    /// Threshold (world units) before a correction triggers smoothing; smaller deltas skip blending.
    public var correctionPositionThreshold: Float

    public init(
        isPredictionEnabled: Bool = true,
        allowsStateReconciliation: Bool = true,
        maxPredictionTicks: UInt16 = 6,
        reconciliationLookbackTicks: UInt16 = 12,
        correctionSmoothingTicks: UInt16 = 2,
        correctionPositionThreshold: Float = 0.05
    ) {
        self.isPredictionEnabled = isPredictionEnabled
        self.allowsStateReconciliation = allowsStateReconciliation
        self.maxPredictionTicks = maxPredictionTicks
        self.reconciliationLookbackTicks = reconciliationLookbackTicks
        self.correctionSmoothingTicks = correctionSmoothingTicks
        self.correctionPositionThreshold = correctionPositionThreshold
    }
}

/// Represents a concrete network endpoint that the runtime can use to exchange commands, snapshots,
/// or time-synchronization packets. `NetworkConfiguration.EndpointRole` assigns semantic meaning.
@frozen
public struct NetworkEndpoint: Sendable, Codable, Equatable {
    public enum Transport: String, Codable, Sendable {
        case localLoopback
        case udp
        case tcp
        case webSocket
    }

    public var host: String
    public var port: UInt16
    public var transport: Transport
    public var usesTLS: Bool
    public var path: String?

    public init(
        host: String,
        port: UInt16,
        transport: Transport = .udp,
        usesTLS: Bool = false,
        path: String? = nil
    ) {
        self.host = host
        self.port = port
        self.transport = transport
        self.usesTLS = usesTLS
        self.path = path
    }

    /// Human-readable representation handy for logs and debug overlays.
    public var addressDescription: String {
        var description = "\(host):\(port)"
        if usesTLS {
            description.append(" (tls)")
        }
        return description
    }
}

/// Future dedicated-server toggles (Phase 7) live here so the config format remains stable while the
/// runtime is still headless/testing only. `nil` means the options don't apply to the current build.
@frozen
public struct DedicatedServerOptions: Sendable, Codable, Equatable {
    public var regionHint: String?
    public var advertisesLobby: Bool
    public var metricsEndpoint: URL?
    public var autoSuspendAfterSecondsIdle: UInt32?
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
}

/// Network policies and endpoints that let the runtime coordinate between clients, hosts, and servers.
@frozen
public struct NetworkConfiguration: Sendable, Codable, Equatable {
    public enum EndpointRole: String, Codable, Sendable, CaseIterable {
        case commands
        case snapshots
        case timeSync
        case discovery
    }

    /// Controls how snapshot + delta packets are scheduled and capped per client.
    @frozen
    public struct SnapshotBroadcastConfiguration: Sendable, Codable, Equatable {
        /// Maximum bytes the runtime will attempt to send to a single client per tick.
        /// `Int.max` disables the cap. The first packet each tick is always allowed
        /// to avoid stalling when payloads exceed the configured ceiling.
        public var maxBytesPerTick: Int

        /// Optional override for the snapshot emission cadence expressed in ticks.
        /// When `nil`, the simulation configuration chooses the interval.
        /// A value of `0` disables snapshot emissions.
        public var cadenceOverrideTicks: UInt32?

        /// Distance (in world units) after which a client is considered “far” and
        /// snapshot sends may be decimated using `farDistanceTickStride`.
        public var lodFalloffDistance: Float

        /// How many ticks to skip for far clients based on `lodFalloffDistance`.
        /// A value of `1` disables the decimation behavior.
        public var farDistanceTickStride: UInt16

        /// Whether to prioritize snapshot sends for clients whose controlled entity
        /// is closest to the entities touched by the current delta.
        public var prioritizeByProximity: Bool

        /// Minimum reduction ratio (0-1) required to keep a delta; otherwise the
        /// runtime falls back to a full snapshot for that client.
        public var minimumCompressionSavingsRatio: Double

        public init(
            maxBytesPerTick: Int = .max,
            cadenceOverrideTicks: UInt32? = nil,
            lodFalloffDistance: Float = 0,
            farDistanceTickStride: UInt16 = 1,
            prioritizeByProximity: Bool = true,
            minimumCompressionSavingsRatio: Double = 0
        ) {
            self.maxBytesPerTick = max(0, maxBytesPerTick)
            if let cadenceOverrideTicks {
                self.cadenceOverrideTicks = cadenceOverrideTicks == 0 ? 0 : cadenceOverrideTicks
            } else {
                self.cadenceOverrideTicks = nil
            }
            self.lodFalloffDistance = max(0, lodFalloffDistance)
            self.farDistanceTickStride = max(1, farDistanceTickStride)
            self.prioritizeByProximity = prioritizeByProximity
            self.minimumCompressionSavingsRatio = min(max(minimumCompressionSavingsRatio, 0), 1)
        }
    }

    /// Thresholds and rolling windows for runtime network diagnostics. These values drive
    /// histogram buckets, alerting, and smoothing within the runtime layer.
    @frozen
    public struct DiagnosticsConfiguration: Sendable, Codable, Equatable {
        /// Number of recent latency samples to keep per connection when computing percentiles.
        public var historyDepth: Int

        /// Upper-bound bucket edges (in milliseconds) used to build latency histograms.
        public var histogramBucketsMillis: [Double]

        /// P95 latency threshold (in milliseconds) that will raise a warning alert.
        public var latencyWarningMillis: Double

        /// Jitter threshold (in milliseconds) computed as the average absolute delta between
        /// consecutive latency samples.
        public var jitterWarningMillis: Double

        /// Packet loss ratio (0-1) after which a warning alert is emitted.
        public var packetLossWarning: Double

        /// Tick drift magnitude (in microseconds) that should trigger a warning.
        public var driftWarningMicros: Int64

        public init(
            historyDepth: Int = 64,
            histogramBucketsMillis: [Double] = [5, 10, 20, 40, 80, 160],
            latencyWarningMillis: Double = 80,
            jitterWarningMillis: Double = 20,
            packetLossWarning: Double = 0.05,
            driftWarningMicros: Int64 = 30_000
        ) {
            self.historyDepth = max(1, historyDepth)
            self.histogramBucketsMillis = histogramBucketsMillis.sorted()
            self.latencyWarningMillis = max(0, latencyWarningMillis)
            self.jitterWarningMillis = max(0, jitterWarningMillis)
            self.packetLossWarning = min(max(packetLossWarning, 0), 1)
            self.driftWarningMicros = max(0, driftWarningMicros)
        }
    }

    /// Server-side session routing policies. Dedicated servers enforce these limits to
    /// protect the simulation from abusive clients while keeping per-player behavior
    /// predictable. Defaults remain permissive for host-authority development.
    @frozen
    public struct SessionRoutingConfiguration: Sendable, Codable, Equatable {
        /// Maximum commands the server will process from a single player each tick.
        public var maxCommandsPerTick: Int

        /// Seconds of inactivity before a session is considered timed out and cleaned up.
        public var idleTimeoutSeconds: TimeInterval

        public init(maxCommandsPerTick: Int = 32, idleTimeoutSeconds: TimeInterval = 15) {
            self.maxCommandsPerTick = max(1, maxCommandsPerTick)
            self.idleTimeoutSeconds = max(1, idleTimeoutSeconds)
        }
    }

    public var authorityMode: EngineAuthorityMode
    public var commandEndpoint: NetworkEndpoint?
    public var snapshotEndpoint: NetworkEndpoint?
    public var timeSyncEndpoint: NetworkEndpoint?
    public var discoveryEndpoint: NetworkEndpoint?
    public var autoConnect: Bool
    public var supportsPeerToPeerFallback: Bool
    public var dedicatedServer: DedicatedServerOptions?
    public var snapshotBroadcast: SnapshotBroadcastConfiguration
    public var sessionRouting: SessionRoutingConfiguration
    public var diagnostics: DiagnosticsConfiguration

    public init(
        authorityMode: EngineAuthorityMode = .singlePlayer,
        commandEndpoint: NetworkEndpoint? = nil,
        snapshotEndpoint: NetworkEndpoint? = nil,
        timeSyncEndpoint: NetworkEndpoint? = nil,
        discoveryEndpoint: NetworkEndpoint? = nil,
        autoConnect: Bool = true,
        supportsPeerToPeerFallback: Bool = true,
        dedicatedServer: DedicatedServerOptions? = nil,
        snapshotBroadcast: SnapshotBroadcastConfiguration = SnapshotBroadcastConfiguration(),
        sessionRouting: SessionRoutingConfiguration = SessionRoutingConfiguration(),
        diagnostics: DiagnosticsConfiguration = DiagnosticsConfiguration()
    ) {
        self.authorityMode = authorityMode
        self.commandEndpoint = commandEndpoint
        self.snapshotEndpoint = snapshotEndpoint
        self.timeSyncEndpoint = timeSyncEndpoint
        self.discoveryEndpoint = discoveryEndpoint
        self.autoConnect = autoConnect
        self.supportsPeerToPeerFallback = supportsPeerToPeerFallback
        self.dedicatedServer = dedicatedServer
        self.snapshotBroadcast = snapshotBroadcast
        self.sessionRouting = sessionRouting
        self.diagnostics = diagnostics
    }

    public func endpoint(for role: EndpointRole) -> NetworkEndpoint? {
        switch role {
        case .commands: return commandEndpoint
        case .snapshots: return snapshotEndpoint
        case .timeSync: return timeSyncEndpoint
        case .discovery: return discoveryEndpoint
        }
    }

    private enum CodingKeys: String, CodingKey {
        case authorityMode
        case commandEndpoint
        case snapshotEndpoint
        case timeSyncEndpoint
        case discoveryEndpoint
        case autoConnect
        case supportsPeerToPeerFallback
        case dedicatedServer
        case snapshotBroadcast
        case sessionRouting
        case diagnostics
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        authorityMode = try container.decode(EngineAuthorityMode.self, forKey: .authorityMode)
        commandEndpoint = try container.decodeIfPresent(NetworkEndpoint.self, forKey: .commandEndpoint)
        snapshotEndpoint = try container.decodeIfPresent(NetworkEndpoint.self, forKey: .snapshotEndpoint)
        timeSyncEndpoint = try container.decodeIfPresent(NetworkEndpoint.self, forKey: .timeSyncEndpoint)
        discoveryEndpoint = try container.decodeIfPresent(NetworkEndpoint.self, forKey: .discoveryEndpoint)
        autoConnect = try container.decode(Bool.self, forKey: .autoConnect)
        supportsPeerToPeerFallback = try container.decode(Bool.self, forKey: .supportsPeerToPeerFallback)
        dedicatedServer = try container.decodeIfPresent(DedicatedServerOptions.self, forKey: .dedicatedServer)
        snapshotBroadcast = try container.decodeIfPresent(SnapshotBroadcastConfiguration.self, forKey: .snapshotBroadcast) ?? SnapshotBroadcastConfiguration()
        sessionRouting = try container.decodeIfPresent(SessionRoutingConfiguration.self, forKey: .sessionRouting) ?? SessionRoutingConfiguration()
        diagnostics = try container.decodeIfPresent(DiagnosticsConfiguration.self, forKey: .diagnostics) ?? DiagnosticsConfiguration()
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(authorityMode, forKey: .authorityMode)
        try container.encodeIfPresent(commandEndpoint, forKey: .commandEndpoint)
        try container.encodeIfPresent(snapshotEndpoint, forKey: .snapshotEndpoint)
        try container.encodeIfPresent(timeSyncEndpoint, forKey: .timeSyncEndpoint)
        try container.encodeIfPresent(discoveryEndpoint, forKey: .discoveryEndpoint)
        try container.encode(autoConnect, forKey: .autoConnect)
        try container.encode(supportsPeerToPeerFallback, forKey: .supportsPeerToPeerFallback)
        try container.encodeIfPresent(dedicatedServer, forKey: .dedicatedServer)
        try container.encode(snapshotBroadcast, forKey: .snapshotBroadcast)
        try container.encode(sessionRouting, forKey: .sessionRouting)
        try container.encode(diagnostics, forKey: .diagnostics)
    }

    public mutating func setEndpoint(_ endpoint: NetworkEndpoint?, for role: EndpointRole) {
        switch role {
        case .commands: commandEndpoint = endpoint
        case .snapshots: snapshotEndpoint = endpoint
        case .timeSync: timeSyncEndpoint = endpoint
        case .discovery: discoveryEndpoint = endpoint
        }
    }
}

/// Renderer toggle flags used by the RealityKit layer (`Sources/NumenRealityKit`). Keeping them inside
/// NumenCore means the runtime can configure the renderer without taking on UIKit/RealityKit imports.
@frozen
public struct RealityKitHookConfiguration: Sendable, Codable, Equatable {
    public enum CallbackDispatch: String, Codable, Sendable {
        case automatic
        case mainActor
        case detached
    }

    public var isRendererEnabled: Bool
    public var automaticallyCreatesDefaultScene: Bool
    public var interpolationDelayTicks: UInt16
    public var callbackDispatch: CallbackDispatch
    public var hookIdentifier: String?
    public var despawnGraceTicks: UInt16
    public var visuals: VisualOverlayConfiguration

    public init(
        isRendererEnabled: Bool = true,
        automaticallyCreatesDefaultScene: Bool = true,
        interpolationDelayTicks: UInt16 = 2,
        callbackDispatch: CallbackDispatch = .automatic,
        hookIdentifier: String? = nil,
        despawnGraceTicks: UInt16 = 2,
        visuals: VisualOverlayConfiguration = VisualOverlayConfiguration()
    ) {
        self.isRendererEnabled = isRendererEnabled
        self.automaticallyCreatesDefaultScene = automaticallyCreatesDefaultScene
        self.interpolationDelayTicks = interpolationDelayTicks
        self.callbackDispatch = callbackDispatch
        self.hookIdentifier = hookIdentifier
        self.despawnGraceTicks = despawnGraceTicks
        self.visuals = visuals
    }
}

/// Toggles that gate visual-only RealityKit affordances. The renderer reads these values to decide
/// which overlays to attach; they intentionally live in NumenCore so runtime/diagnostics layers can
/// flip them without importing RealityKit.
@frozen
public struct VisualOverlayConfiguration: Sendable, Codable, Equatable {
    public var showsSelectionOutlines: Bool
    public var showsHitFlashes: Bool
    public var showsTrajectoryLines: Bool
    public var showsDebugOverlay: Bool
    /// When true, renders physics debug visuals: collision bounds, velocity vectors,
    /// contact points, and ground state indicators.
    public var showsPhysicsDebug: Bool
    /// When true, displays interpolation debug overlay showing buffer state,
    /// render delay, jitter, and correction smoothing status.
    public var showsInterpolationDebug: Bool

    public init(
        showsSelectionOutlines: Bool = false,
        showsHitFlashes: Bool = false,
        showsTrajectoryLines: Bool = false,
        showsDebugOverlay: Bool = false,
        showsPhysicsDebug: Bool = false,
        showsInterpolationDebug: Bool = false
    ) {
        self.showsSelectionOutlines = showsSelectionOutlines
        self.showsHitFlashes = showsHitFlashes
        self.showsTrajectoryLines = showsTrajectoryLines
        self.showsDebugOverlay = showsDebugOverlay
        self.showsPhysicsDebug = showsPhysicsDebug
        self.showsInterpolationDebug = showsInterpolationDebug
    }

    private enum CodingKeys: String, CodingKey {
        case showsSelectionOutlines
        case showsHitFlashes
        case showsTrajectoryLines
        case showsDebugOverlay
        case showsPhysicsDebug
        case showsInterpolationDebug
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        showsSelectionOutlines = try container.decodeIfPresent(Bool.self, forKey: .showsSelectionOutlines) ?? false
        showsHitFlashes = try container.decodeIfPresent(Bool.self, forKey: .showsHitFlashes) ?? false
        showsTrajectoryLines = try container.decodeIfPresent(Bool.self, forKey: .showsTrajectoryLines) ?? false
        showsDebugOverlay = try container.decodeIfPresent(Bool.self, forKey: .showsDebugOverlay) ?? false
        showsPhysicsDebug = try container.decodeIfPresent(Bool.self, forKey: .showsPhysicsDebug) ?? false
        showsInterpolationDebug = try container.decodeIfPresent(Bool.self, forKey: .showsInterpolationDebug) ?? false
    }
}

// MARK: - Lag Compensation Configuration (Phase 17)

/// Configuration for server-side lag compensation (hit detection rewind).
///
/// Lag compensation allows the server to "rewind" world state to what a client
/// was seeing when they fired, making hit detection feel responsive even with latency.
@frozen
public struct LagCompensationConfiguration: Sendable, Codable, Equatable {
    /// Whether lag compensation is enabled.
    public var enabled: Bool

    /// Maximum number of ticks the server will rewind for hit detection.
    /// Higher values accommodate higher-latency players but increase history memory.
    /// Default is 12 ticks (~200ms at 60Hz).
    public var maxRewindTicks: Int

    /// Whether to rewind static geometry (usually false).
    /// Static geometry typically doesn't move, so rewinding it is unnecessary.
    public var rewindStaticGeometry: Bool

    /// Whether to show debug visualization of rewound positions.
    /// Only active in DEBUG builds.
    public var showDebugVisualization: Bool

    public init(
        enabled: Bool = true,
        maxRewindTicks: Int = 12,
        rewindStaticGeometry: Bool = false,
        showDebugVisualization: Bool = false
    ) {
        self.enabled = enabled
        self.maxRewindTicks = max(1, maxRewindTicks)
        self.rewindStaticGeometry = rewindStaticGeometry
        self.showDebugVisualization = showDebugVisualization
    }

    /// Computed property: maximum rewind window in milliseconds at 60Hz.
    public var maxRewindMilliseconds: Int {
        maxRewindTicks * 1000 / 60
    }

    /// Default configuration suitable for competitive games.
    /// 12 ticks (~200ms) rewind window, enabled.
    public static let `default` = LagCompensationConfiguration()

    /// Aggressive configuration for high-latency tolerance.
    /// 18 ticks (~300ms) rewind window.
    public static let highLatency = LagCompensationConfiguration(maxRewindTicks: 18)

    /// Minimal configuration for low-latency LAN games.
    /// 6 ticks (~100ms) rewind window.
    public static let lowLatency = LagCompensationConfiguration(maxRewindTicks: 6)

    /// Disabled lag compensation (real-time hit detection only).
    public static let disabled = LagCompensationConfiguration(enabled: false)
}

/// Replay/recording options that let tooling persist deterministic sessions to disk.
@frozen
public struct ReplayConfiguration: Sendable, Codable, Equatable {
    public var isRecordingEnabled: Bool
    public var isPlaybackEnabled: Bool
    public var storageURL: URL?
    public var autoReplayMostRecent: Bool

    public init(
        isRecordingEnabled: Bool = false,
        isPlaybackEnabled: Bool = false,
        storageURL: URL? = nil,
        autoReplayMostRecent: Bool = false
    ) {
        self.isRecordingEnabled = isRecordingEnabled
        self.isPlaybackEnabled = isPlaybackEnabled
        self.storageURL = storageURL
        self.autoReplayMostRecent = autoReplayMostRecent
    }
}

/// Debug toggles intentionally live next to the runtime config so tools can diff/persist them.
@frozen
public struct DebugConfiguration: Sendable, Codable, Equatable {
    public enum Verbosity: String, Codable, Sendable {
        case silent
        case error
        case warning
        case info
        case debug
        case trace
    }

    public var logVerbosity: Verbosity
    public var enableDeterminismChecks: Bool
    public var enableNetworkTracing: Bool
    public var enableRuntimeMetrics: Bool

    public init(
        logVerbosity: Verbosity = .info,
        enableDeterminismChecks: Bool = true,
        enableNetworkTracing: Bool = false,
        enableRuntimeMetrics: Bool = true
    ) {
        self.logVerbosity = logVerbosity
        self.enableDeterminismChecks = enableDeterminismChecks
        self.enableNetworkTracing = enableNetworkTracing
        self.enableRuntimeMetrics = enableRuntimeMetrics
    }
}

/// Aggregate container consumed by `NumenEngine` and higher level app/tooling code. Sub-configs are
/// intentionally value types so they can be diffed or serialized during tooling workflows.
@frozen
public struct EngineConfiguration: Sendable, Codable, Equatable {
    public var simulation: SimulationConfiguration
    public var prediction: PredictionConfiguration
    public var networking: NetworkConfiguration
    public var renderer: RealityKitHookConfiguration
    public var replay: ReplayConfiguration
    public var debug: DebugConfiguration
    public var lagCompensation: LagCompensationConfiguration

    public init(
        simulation: SimulationConfiguration = SimulationConfiguration(),
        prediction: PredictionConfiguration = PredictionConfiguration(),
        networking: NetworkConfiguration = NetworkConfiguration(),
        renderer: RealityKitHookConfiguration = RealityKitHookConfiguration(),
        replay: ReplayConfiguration = ReplayConfiguration(),
        debug: DebugConfiguration = DebugConfiguration(),
        lagCompensation: LagCompensationConfiguration = LagCompensationConfiguration()
    ) {
        self.simulation = simulation
        self.prediction = prediction
        self.networking = networking
        self.renderer = renderer
        self.replay = replay
        self.debug = debug
        self.lagCompensation = lagCompensation
    }

    private enum CodingKeys: String, CodingKey {
        case simulation
        case prediction
        case networking
        case renderer
        case replay
        case debug
        case lagCompensation
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        simulation = try container.decodeIfPresent(SimulationConfiguration.self, forKey: .simulation) ?? SimulationConfiguration()
        prediction = try container.decodeIfPresent(PredictionConfiguration.self, forKey: .prediction) ?? PredictionConfiguration()
        networking = try container.decodeIfPresent(NetworkConfiguration.self, forKey: .networking) ?? NetworkConfiguration()
        renderer = try container.decodeIfPresent(RealityKitHookConfiguration.self, forKey: .renderer) ?? RealityKitHookConfiguration()
        replay = try container.decodeIfPresent(ReplayConfiguration.self, forKey: .replay) ?? ReplayConfiguration()
        debug = try container.decodeIfPresent(DebugConfiguration.self, forKey: .debug) ?? DebugConfiguration()
        lagCompensation = try container.decodeIfPresent(LagCompensationConfiguration.self, forKey: .lagCompensation) ?? LagCompensationConfiguration()
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(simulation, forKey: .simulation)
        try container.encode(prediction, forKey: .prediction)
        try container.encode(networking, forKey: .networking)
        try container.encode(renderer, forKey: .renderer)
        try container.encode(replay, forKey: .replay)
        try container.encode(debug, forKey: .debug)
        try container.encode(lagCompensation, forKey: .lagCompensation)
    }
}
