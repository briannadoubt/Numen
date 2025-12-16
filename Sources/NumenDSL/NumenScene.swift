import Foundation
import NumenCore
import NumenRuntime

/// The root container for a declarative Numen game scene.
///
/// `NumenScene` collects entities and configuration via a result builder,
/// then compiles them into an `NumenEngine` configuration.
///
/// Usage:
/// ```swift
/// let scene = NumenScene {
///     Sphere(radius: 0.2, color: .blue)
///         .position(y: 1)
///     Ground(size: 10)
/// }
/// .tickRate(60)
/// .authority(.singlePlayer)
///
/// // Run the scene
/// let engine = try await scene.start()
/// ```
public struct NumenScene: Sendable {
    private let contentGroup: AnyContentGroup
    private var sceneModifiers: SceneModifiers = SceneModifiers()

    /// Network event callbacks storage (set via scene modifiers).
    internal var networkCallbacks: SceneNetworkCallbacks?

    /// Lifecycle event callbacks storage (set via scene modifiers).
    internal var lifecycleCallbacks: SceneLifecycleCallbacks?

    /// Matchmaking configuration storage (set via scene modifiers).
    internal var matchmakingConfig: MatchmakingDSLConfiguration?

    /// Matchmaking event callbacks storage (set via scene modifiers).
    internal var matchmakingCallbacks: SceneMatchmakingCallbacks?

    /// Create a scene with declarative content.
    public init(@NumenSceneBuilder content: () -> AnyContentGroup) {
        self.contentGroup = content()
    }

    /// Create a scene from pre-collected descriptors.
    public init(descriptors: [EntityDescriptor]) {
        self.contentGroup = AnyContentGroup(descriptors: descriptors)
    }

    /// Internal initializer for applying modifiers.
    private init(
        contentGroup: AnyContentGroup,
        modifiers: SceneModifiers,
        networkCallbacks: SceneNetworkCallbacks? = nil,
        lifecycleCallbacks: SceneLifecycleCallbacks? = nil,
        matchmakingConfig: MatchmakingDSLConfiguration? = nil,
        matchmakingCallbacks: SceneMatchmakingCallbacks? = nil
    ) {
        self.contentGroup = contentGroup
        self.sceneModifiers = modifiers
        self.networkCallbacks = networkCallbacks
        self.lifecycleCallbacks = lifecycleCallbacks
        self.matchmakingConfig = matchmakingConfig
        self.matchmakingCallbacks = matchmakingCallbacks
    }

    // MARK: - Scene Modifiers

    /// Set the simulation tick rate (ticks per second).
    public func tickRate(_ rate: UInt16) -> NumenScene {
        var modified = sceneModifiers
        modified.tickRate = rate
        return NumenScene(contentGroup: contentGroup, modifiers: modified, networkCallbacks: networkCallbacks, lifecycleCallbacks: lifecycleCallbacks, matchmakingConfig: matchmakingConfig, matchmakingCallbacks: matchmakingCallbacks)
    }

    /// Set the authority mode for the scene.
    public func authority(_ mode: EngineAuthorityMode) -> NumenScene {
        var modified = sceneModifiers
        modified.authority = mode
        return NumenScene(contentGroup: contentGroup, modifiers: modified, networkCallbacks: networkCallbacks, lifecycleCallbacks: lifecycleCallbacks, matchmakingConfig: matchmakingConfig, matchmakingCallbacks: matchmakingCallbacks)
    }

    /// Set the interpolation delay for rendering smoothness.
    public func interpolationDelay(_ ticks: UInt16) -> NumenScene {
        var modified = sceneModifiers
        modified.interpolationDelay = ticks
        return NumenScene(contentGroup: contentGroup, modifiers: modified, networkCallbacks: networkCallbacks, lifecycleCallbacks: lifecycleCallbacks, matchmakingConfig: matchmakingConfig, matchmakingCallbacks: matchmakingCallbacks)
    }

    /// Configure the camera behavior.
    ///
    /// Usage:
    /// ```swift
    /// NumenScene {
    ///     // Player entity...
    /// }
    /// .camera(.thirdPerson(distance: 6, height: 3))
    /// ```
    public func camera(_ configuration: CameraConfiguration) -> NumenScene {
        var modified = sceneModifiers
        modified.camera = configuration
        return NumenScene(contentGroup: contentGroup, modifiers: modified, networkCallbacks: networkCallbacks, lifecycleCallbacks: lifecycleCallbacks, matchmakingConfig: matchmakingConfig, matchmakingCallbacks: matchmakingCallbacks)
    }

    /// Register a callback to run every simulation tick for the entire scene.
    ///
    /// Usage:
    /// ```swift
    /// NumenScene {
    ///     // entities...
    /// }
    /// .onTick { context in
    ///     print("Tick \(context.tick), \(context.entityCount) entities")
    /// }
    /// ```
    public func onTick(_ callback: @escaping @Sendable (SceneTickContext) -> Void) -> NumenScene {
        let callbackID = TickCallbackRegistry.shared.registerSceneCallback(callback)
        var modified = sceneModifiers
        modified.sceneTickCallbackID = callbackID
        return NumenScene(contentGroup: contentGroup, modifiers: modified, networkCallbacks: networkCallbacks, lifecycleCallbacks: lifecycleCallbacks, matchmakingConfig: matchmakingConfig, matchmakingCallbacks: matchmakingCallbacks)
    }

    /// Set the gravity vector for the scene.
    ///
    /// Usage:
    /// ```swift
    /// NumenScene {
    ///     // entities...
    /// }
    /// .gravity(SimVec3(x: 0, y: -9.81, z: 0)) // Earth gravity (default)
    /// .gravity(.zero) // Zero gravity
    /// ```
    public func gravity(_ gravity: SimVec3) -> NumenScene {
        var modified = sceneModifiers
        modified.gravity = gravity
        return NumenScene(contentGroup: contentGroup, modifiers: modified, networkCallbacks: networkCallbacks, lifecycleCallbacks: lifecycleCallbacks, matchmakingConfig: matchmakingConfig, matchmakingCallbacks: matchmakingCallbacks)
    }

    /// Set the gravity vector for the scene using components.
    ///
    /// Usage:
    /// ```swift
    /// NumenScene {
    ///     // entities...
    /// }
    /// .gravity(y: -9.81) // Earth gravity
    /// .gravity(x: 0, y: -20, z: 0) // Strong gravity
    /// ```
    public func gravity(x: Float = 0, y: Float = -9.81, z: Float = 0) -> NumenScene {
        gravity(SimVec3(x: x, y: y, z: z))
    }

    /// Set the world bounds for collision.
    /// Entities are constrained to stay within these bounds.
    ///
    /// Usage:
    /// ```swift
    /// NumenScene {
    ///     // entities...
    /// }
    /// .worldBounds(.arena(width: 20, depth: 20)) // 20x20 arena with floor at y=0
    /// ```
    public func worldBounds(_ bounds: WorldBoundsConfiguration) -> NumenScene {
        var modified = sceneModifiers
        modified.worldBounds = bounds
        return NumenScene(contentGroup: contentGroup, modifiers: modified, networkCallbacks: networkCallbacks, lifecycleCallbacks: lifecycleCallbacks, matchmakingConfig: matchmakingConfig, matchmakingCallbacks: matchmakingCallbacks)
    }

    /// Enable or disable physics debug visualization.
    ///
    /// When enabled, renders collision bounds, velocity vectors, contact points,
    /// and ground state indicators.
    ///
    /// Usage:
    /// ```swift
    /// NumenScene {
    ///     Sphere(radius: 0.3)
    ///         .simulatable()
    ///     Ground(size: 10)
    /// }
    /// .debugPhysics(true)
    /// ```
    public func debugPhysics(_ enabled: Bool = true) -> NumenScene {
        var modified = sceneModifiers
        modified.showsPhysicsDebug = enabled
        return NumenScene(contentGroup: contentGroup, modifiers: modified, networkCallbacks: networkCallbacks, lifecycleCallbacks: lifecycleCallbacks, matchmakingConfig: matchmakingConfig, matchmakingCallbacks: matchmakingCallbacks)
    }

    /// Enable interpolation debug overlay.
    ///
    /// Shows buffer state, render delay, jitter, and correction smoothing status.
    /// Useful for diagnosing network issues and tuning interpolation parameters.
    ///
    /// Usage:
    /// ```swift
    /// NumenScene {
    ///     // entities...
    /// }
    /// .debugInterpolation(true)
    /// ```
    public func debugInterpolation(_ enabled: Bool = true) -> NumenScene {
        var modified = sceneModifiers
        modified.showsInterpolationDebug = enabled
        return NumenScene(contentGroup: contentGroup, modifiers: modified, networkCallbacks: networkCallbacks, lifecycleCallbacks: lifecycleCallbacks, matchmakingConfig: matchmakingConfig, matchmakingCallbacks: matchmakingCallbacks)
    }

    /// Configure the server endpoint for multiplayer.
    ///
    /// For **host authority** mode: This is the address clients connect to.
    /// For **dedicated server** mode: This is the server address to connect to as a client.
    ///
    /// Usage:
    /// ```swift
    /// // Host a game on localhost:9000
    /// NumenScene {
    ///     // entities...
    /// }
    /// .authority(.hostAuthority)
    /// .server(host: "0.0.0.0", port: 9000)
    ///
    /// // Connect to a server
    /// NumenScene {
    ///     // entities...
    /// }
    /// .authority(.hostAuthority)
    /// .server(host: "192.168.1.100", port: 9000)
    /// ```
    public func server(host: String, port: UInt16, transport: NetworkEndpoint.Transport = .webSocket) -> NumenScene {
        var modified = sceneModifiers
        modified.serverEndpoint = NetworkEndpoint(host: host, port: port, transport: transport)
        return NumenScene(contentGroup: contentGroup, modifiers: modified, networkCallbacks: networkCallbacks, lifecycleCallbacks: lifecycleCallbacks, matchmakingConfig: matchmakingConfig, matchmakingCallbacks: matchmakingCallbacks)
    }

    /// Configure the server endpoint for multiplayer using a NetworkEndpoint.
    public func server(_ endpoint: NetworkEndpoint) -> NumenScene {
        var modified = sceneModifiers
        modified.serverEndpoint = endpoint
        return NumenScene(contentGroup: contentGroup, modifiers: modified, networkCallbacks: networkCallbacks, lifecycleCallbacks: lifecycleCallbacks, matchmakingConfig: matchmakingConfig, matchmakingCallbacks: matchmakingCallbacks)
    }

    // MARK: - World Configuration (15.4)

    /// Set a deterministic random seed for the simulation.
    ///
    /// Same seed produces identical simulation results.
    /// Different seeds produce different (but deterministic) results.
    ///
    /// Usage:
    /// ```swift
    /// NumenScene {
    ///     // entities...
    /// }
    /// .randomSeed(12345)
    /// ```
    public func randomSeed(_ seed: UInt64) -> NumenScene {
        var modified = sceneModifiers
        modified.randomSeed = seed
        return NumenScene(contentGroup: contentGroup, modifiers: modified, networkCallbacks: networkCallbacks, lifecycleCallbacks: lifecycleCallbacks, matchmakingConfig: matchmakingConfig, matchmakingCallbacks: matchmakingCallbacks)
    }

    /// Set the maximum entity count for the world.
    ///
    /// Spawning beyond this limit will fail.
    ///
    /// Usage:
    /// ```swift
    /// NumenScene {
    ///     // entities...
    /// }
    /// .maxEntities(1000)
    /// ```
    public func maxEntities(_ count: Int) -> NumenScene {
        var modified = sceneModifiers
        modified.maxEntities = count
        return NumenScene(contentGroup: contentGroup, modifiers: modified, networkCallbacks: networkCallbacks, lifecycleCallbacks: lifecycleCallbacks, matchmakingConfig: matchmakingConfig, matchmakingCallbacks: matchmakingCallbacks)
    }

    /// Set the ground threshold cosine for slope detection.
    ///
    /// Surfaces with normal.y >= this threshold are considered walkable ground.
    /// Default is cos(45°) ≈ 0.707. Lower values allow steeper slopes.
    ///
    /// Usage:
    /// ```swift
    /// NumenScene {
    ///     // entities...
    /// }
    /// .groundThreshold(cos: 0.5)  // ~60° slopes
    /// ```
    public func groundThreshold(cos cosine: Float) -> NumenScene {
        var modified = sceneModifiers
        modified.groundThresholdCosine = cosine
        return NumenScene(contentGroup: contentGroup, modifiers: modified, networkCallbacks: networkCallbacks, lifecycleCallbacks: lifecycleCallbacks, matchmakingConfig: matchmakingConfig, matchmakingCallbacks: matchmakingCallbacks)
    }

    /// Set the physics solver quality using a preset.
    ///
    /// Usage:
    /// ```swift
    /// NumenScene { ... }
    /// .solverQuality(.highQuality)  // More iterations, stable stacking
    /// // or
    /// .solverQuality(.fast)  // Fewer iterations, better performance
    /// // or
    /// .solverQuality(.custom(velocityIterations: 8, positionIterations: 3))
    /// ```
    public func solverQuality(_ preset: SolverQualityPreset) -> NumenScene {
        var modified = sceneModifiers
        modified.solverQuality = preset
        return NumenScene(contentGroup: contentGroup, modifiers: modified, networkCallbacks: networkCallbacks, lifecycleCallbacks: lifecycleCallbacks, matchmakingConfig: matchmakingConfig, matchmakingCallbacks: matchmakingCallbacks)
    }

    /// Set custom solver iteration counts.
    ///
    /// Higher values produce more accurate physics but are more expensive.
    ///
    /// Usage:
    /// ```swift
    /// NumenScene { ... }
    /// .solverIterations(velocity: 10, position: 4)
    /// ```
    public func solverIterations(velocity: Int, position: Int) -> NumenScene {
        var modified = sceneModifiers
        modified.solverIterations = (velocity: velocity, position: position)
        return NumenScene(contentGroup: contentGroup, modifiers: modified, networkCallbacks: networkCallbacks, lifecycleCallbacks: lifecycleCallbacks, matchmakingConfig: matchmakingConfig, matchmakingCallbacks: matchmakingCallbacks)
    }

    /// Set the Baumgarte stabilization factor for position correction.
    ///
    /// Range [0, 1]: 0 = no correction, 1 = full correction per step.
    /// Typical value: 0.1-0.3
    ///
    /// Usage:
    /// ```swift
    /// NumenScene { ... }
    /// .solverStabilization(baumgarte: 0.2)
    /// ```
    public func solverStabilization(baumgarte: Float) -> NumenScene {
        var modified = sceneModifiers
        modified.solverBaumgarte = baumgarte
        return NumenScene(contentGroup: contentGroup, modifiers: modified, networkCallbacks: networkCallbacks, lifecycleCallbacks: lifecycleCallbacks, matchmakingConfig: matchmakingConfig, matchmakingCallbacks: matchmakingCallbacks)
    }

    /// Enable or disable warm starting for the solver.
    ///
    /// Warm starting significantly improves convergence for stable contacts.
    ///
    /// Usage:
    /// ```swift
    /// NumenScene { ... }
    /// .solverWarmStarting(enabled: true)
    /// ```
    public func solverWarmStarting(enabled: Bool) -> NumenScene {
        var modified = sceneModifiers
        modified.solverWarmStarting = enabled
        return NumenScene(contentGroup: contentGroup, modifiers: modified, networkCallbacks: networkCallbacks, lifecycleCallbacks: lifecycleCallbacks, matchmakingConfig: matchmakingConfig, matchmakingCallbacks: matchmakingCallbacks)
    }

    /// Set global input parameter defaults for the scene.
    ///
    /// These defaults apply to all controllable entities unless overridden.
    ///
    /// Usage:
    /// ```swift
    /// NumenScene { ... }
    /// .inputParameters(maxSpeedDefault: 10.0, dampingDefault: 0.98)
    /// ```
    public func inputParameters(maxSpeedDefault: Float = 10.0, dampingDefault: Float = 0.98) -> NumenScene {
        var modified = sceneModifiers
        modified.inputParameters = InputParameterDefaults(maxSpeed: maxSpeedDefault, damping: dampingDefault)
        return NumenScene(contentGroup: contentGroup, modifiers: modified, networkCallbacks: networkCallbacks, lifecycleCallbacks: lifecycleCallbacks, matchmakingConfig: matchmakingConfig, matchmakingCallbacks: matchmakingCallbacks)
    }

    // MARK: - Network Configuration (15.5)

    /// Set maximum bandwidth per tick.
    ///
    /// Limits how many bytes are sent to each client per tick.
    /// Default is unlimited.
    ///
    /// Usage:
    /// ```swift
    /// NumenScene { ... }
    /// .bandwidth(maxBytesPerTick: 4096)  // 4KB per tick max
    /// ```
    public func bandwidth(maxBytesPerTick: Int) -> NumenScene {
        var modified = sceneModifiers
        modified.maxBytesPerTick = maxBytesPerTick
        return NumenScene(contentGroup: contentGroup, modifiers: modified, networkCallbacks: networkCallbacks, lifecycleCallbacks: lifecycleCallbacks, matchmakingConfig: matchmakingConfig, matchmakingCallbacks: matchmakingCallbacks)
    }

    /// Set the snapshot emission rate.
    ///
    /// Controls how frequently snapshots are sent to clients.
    /// 1 = every tick, 2 = every other tick, etc.
    ///
    /// Usage:
    /// ```swift
    /// NumenScene { ... }
    /// .snapshotRate(ticksPerSnapshot: 2)  // Every other tick
    /// ```
    public func snapshotRate(ticksPerSnapshot: UInt32) -> NumenScene {
        var modified = sceneModifiers
        modified.snapshotCadenceTicks = ticksPerSnapshot
        return NumenScene(contentGroup: contentGroup, modifiers: modified, networkCallbacks: networkCallbacks, lifecycleCallbacks: lifecycleCallbacks, matchmakingConfig: matchmakingConfig, matchmakingCallbacks: matchmakingCallbacks)
    }

    /// Configure network level-of-detail for large worlds.
    ///
    /// Reduces snapshot frequency for clients that are far from the action.
    ///
    /// Usage:
    /// ```swift
    /// NumenScene { ... }
    /// .networkLOD(falloffDistance: 50.0, farTickStride: 4)  // Start LOD beyond 50 units
    /// ```
    public func networkLOD(falloffDistance: Float, farTickStride: UInt16) -> NumenScene {
        var modified = sceneModifiers
        modified.networkLOD = NetworkLODConfiguration(falloffDistance: falloffDistance, farTickStride: farTickStride)
        return NumenScene(contentGroup: contentGroup, modifiers: modified, networkCallbacks: networkCallbacks, lifecycleCallbacks: lifecycleCallbacks, matchmakingConfig: matchmakingConfig, matchmakingCallbacks: matchmakingCallbacks)
    }

    /// Enable or disable proximity-based entity prioritization.
    ///
    /// When enabled, snapshot sends prioritize entities closer to each client.
    ///
    /// Usage:
    /// ```swift
    /// NumenScene { ... }
    /// .prioritizeByProximity(true)
    /// ```
    public func prioritizeByProximity(_ enabled: Bool) -> NumenScene {
        var modified = sceneModifiers
        modified.prioritizeByProximity = enabled
        return NumenScene(contentGroup: contentGroup, modifiers: modified, networkCallbacks: networkCallbacks, lifecycleCallbacks: lifecycleCallbacks, matchmakingConfig: matchmakingConfig, matchmakingCallbacks: matchmakingCallbacks)
    }

    /// Set the idle client timeout.
    ///
    /// Clients that don't send commands for this duration are disconnected.
    ///
    /// Usage:
    /// ```swift
    /// NumenScene { ... }
    /// .sessionTimeout(seconds: 30)  // Disconnect idle clients after 30s
    /// ```
    public func sessionTimeout(seconds: TimeInterval) -> NumenScene {
        var modified = sceneModifiers
        modified.sessionTimeoutSeconds = seconds
        return NumenScene(contentGroup: contentGroup, modifiers: modified, networkCallbacks: networkCallbacks, lifecycleCallbacks: lifecycleCallbacks, matchmakingConfig: matchmakingConfig, matchmakingCallbacks: matchmakingCallbacks)
    }

    /// Set the maximum commands accepted per client per tick.
    ///
    /// Prevents clients from flooding the server with commands.
    ///
    /// Usage:
    /// ```swift
    /// NumenScene { ... }
    /// .commandThrottle(maxPerTick: 10)  // Max 10 commands per client per tick
    /// ```
    public func commandThrottle(maxPerTick: Int) -> NumenScene {
        var modified = sceneModifiers
        modified.maxCommandsPerTick = maxPerTick
        return NumenScene(contentGroup: contentGroup, modifiers: modified, networkCallbacks: networkCallbacks, lifecycleCallbacks: lifecycleCallbacks, matchmakingConfig: matchmakingConfig, matchmakingCallbacks: matchmakingCallbacks)
    }

    /// Set the compression threshold for delta compression.
    ///
    /// Delta compression is only used if it saves at least this ratio of bytes.
    /// A ratio of 0.8 means compression is only used if it saves 20%+ bytes.
    ///
    /// Usage:
    /// ```swift
    /// NumenScene { ... }
    /// .compressionThreshold(ratio: 0.8)  // Only compress if saves 20%+
    /// ```
    public func compressionThreshold(ratio: Double) -> NumenScene {
        var modified = sceneModifiers
        modified.compressionThresholdRatio = ratio
        return NumenScene(contentGroup: contentGroup, modifiers: modified, networkCallbacks: networkCallbacks, lifecycleCallbacks: lifecycleCallbacks, matchmakingConfig: matchmakingConfig, matchmakingCallbacks: matchmakingCallbacks)
    }

    // MARK: - Prediction Configuration (15.6)

    /// Enable or disable client-side prediction.
    ///
    /// When enabled (default), clients predict local player movement for responsive controls.
    /// When disabled, clients wait for server confirmation (useful for turn-based games).
    ///
    /// Usage:
    /// ```swift
    /// NumenScene { ... }
    /// .prediction(enabled: true)   // Responsive local controls
    /// .prediction(enabled: false)  // Wait for server (turn-based)
    /// ```
    public func prediction(enabled: Bool) -> NumenScene {
        var modified = sceneModifiers
        modified.predictionEnabled = enabled
        return NumenScene(contentGroup: contentGroup, modifiers: modified, networkCallbacks: networkCallbacks, lifecycleCallbacks: lifecycleCallbacks, matchmakingConfig: matchmakingConfig, matchmakingCallbacks: matchmakingCallbacks)
    }

    /// Set the maximum ticks to predict ahead.
    ///
    /// Higher values allow more aggressive prediction but increase reconciliation complexity.
    ///
    /// Usage:
    /// ```swift
    /// NumenScene { ... }
    /// .prediction(maxTicks: 8)  // Predict up to 8 ticks ahead
    /// ```
    public func prediction(maxTicks: UInt16) -> NumenScene {
        var modified = sceneModifiers
        modified.maxPredictionTicks = maxTicks
        return NumenScene(contentGroup: contentGroup, modifiers: modified, networkCallbacks: networkCallbacks, lifecycleCallbacks: lifecycleCallbacks, matchmakingConfig: matchmakingConfig, matchmakingCallbacks: matchmakingCallbacks)
    }

    /// Configure prediction with full settings.
    ///
    /// Usage:
    /// ```swift
    /// NumenScene { ... }
    /// .prediction(
    ///     enabled: true,
    ///     maxTicks: 10,
    ///     reconciliation: .init(
    ///         lookbackTicks: 20,
    ///         smoothingTicks: 5,
    ///         positionThreshold: 0.3
    ///     )
    /// )
    /// ```
    public func prediction(
        enabled: Bool = true,
        maxTicks: UInt16 = 6,
        reconciliation: ReconciliationConfiguration = .default
    ) -> NumenScene {
        var modified = sceneModifiers
        modified.predictionEnabled = enabled
        modified.maxPredictionTicks = maxTicks
        modified.reconciliationEnabled = true
        modified.reconciliationLookbackTicks = reconciliation.lookbackTicks
        modified.correctionSmoothingTicks = reconciliation.smoothingTicks
        modified.correctionPositionThreshold = reconciliation.positionThreshold
        return NumenScene(contentGroup: contentGroup, modifiers: modified, networkCallbacks: networkCallbacks, lifecycleCallbacks: lifecycleCallbacks, matchmakingConfig: matchmakingConfig, matchmakingCallbacks: matchmakingCallbacks)
    }

    /// Set the reconciliation lookback window.
    ///
    /// Determines how many ticks of history are kept for rollback correction.
    ///
    /// Usage:
    /// ```swift
    /// NumenScene { ... }
    /// .reconciliation(lookbackTicks: 16)  // Keep 16 ticks of history
    /// ```
    public func reconciliation(lookbackTicks: UInt16) -> NumenScene {
        var modified = sceneModifiers
        modified.reconciliationLookbackTicks = lookbackTicks
        return NumenScene(contentGroup: contentGroup, modifiers: modified, networkCallbacks: networkCallbacks, lifecycleCallbacks: lifecycleCallbacks, matchmakingConfig: matchmakingConfig, matchmakingCallbacks: matchmakingCallbacks)
    }

    /// Set the correction smoothing duration.
    ///
    /// Controls how many ticks corrections are blended over to mask visual pops.
    ///
    /// Usage:
    /// ```swift
    /// NumenScene { ... }
    /// .correctionSmoothing(ticks: 4)  // Blend corrections over 4 ticks
    /// ```
    public func correctionSmoothing(ticks: UInt16) -> NumenScene {
        var modified = sceneModifiers
        modified.correctionSmoothingTicks = ticks
        return NumenScene(contentGroup: contentGroup, modifiers: modified, networkCallbacks: networkCallbacks, lifecycleCallbacks: lifecycleCallbacks, matchmakingConfig: matchmakingConfig, matchmakingCallbacks: matchmakingCallbacks)
    }

    /// Set the correction position threshold.
    ///
    /// Corrections smaller than this threshold are skipped to prevent visual jitter.
    ///
    /// Usage:
    /// ```swift
    /// NumenScene { ... }
    /// .correctionThreshold(position: 0.5)  // Snap if error > 0.5 units
    /// ```
    public func correctionThreshold(position: Float) -> NumenScene {
        var modified = sceneModifiers
        modified.correctionPositionThreshold = position
        return NumenScene(contentGroup: contentGroup, modifiers: modified, networkCallbacks: networkCallbacks, lifecycleCallbacks: lifecycleCallbacks, matchmakingConfig: matchmakingConfig, matchmakingCallbacks: matchmakingCallbacks)
    }

    // MARK: - Broad Phase Configuration (15.7)

    /// Set the broad phase collision detection algorithm.
    ///
    /// Different algorithms have different performance characteristics:
    /// - `.uniformGrid(cellSize:)` — Good for uniformly distributed objects
    /// - `.dynamicBVH` — General purpose, good for clustered objects
    /// - `.sweepAndPrune(axis:)` — Good for side-scrollers
    /// - `.automatic` — Let the engine choose based on world characteristics
    ///
    /// Usage:
    /// ```swift
    /// NumenScene { ... }
    /// .broadPhase(.uniformGrid(cellSize: 2.0))  // Good for uniform density
    /// // or
    /// .broadPhase(.dynamicBVH)  // Good for clustered objects
    /// // or
    /// .broadPhase(.sweepAndPrune(axis: .x))  // Good for side-scrollers
    /// ```
    public func broadPhase(_ preset: BroadPhasePreset) -> NumenScene {
        var modified = sceneModifiers
        modified.broadPhase = preset
        return NumenScene(contentGroup: contentGroup, modifiers: modified, networkCallbacks: networkCallbacks, lifecycleCallbacks: lifecycleCallbacks, matchmakingConfig: matchmakingConfig, matchmakingCallbacks: matchmakingCallbacks)
    }

    // MARK: - Debug Configuration (15.8)

    /// Configure physics debug visualization.
    ///
    /// Usage:
    /// ```swift
    /// NumenScene { ... }
    /// .debugPhysics(showColliders: true)
    /// .debugPhysics(showColliders: true, showContacts: true, showForces: true)
    /// ```
    public func debugPhysics(
        showColliders: Bool = false,
        showContacts: Bool = false,
        showForces: Bool = false
    ) -> NumenScene {
        var modified = sceneModifiers
        var debugConfig = modified.debug ?? DebugDSLConfiguration()
        debugConfig.showColliders = showColliders
        debugConfig.showContacts = showContacts
        debugConfig.showForces = showForces
        modified.debug = debugConfig
        return NumenScene(contentGroup: contentGroup, modifiers: modified, networkCallbacks: networkCallbacks, lifecycleCallbacks: lifecycleCallbacks, matchmakingConfig: matchmakingConfig, matchmakingCallbacks: matchmakingCallbacks)
    }

    /// Configure trajectory visualization for moving entities.
    ///
    /// Usage:
    /// ```swift
    /// NumenScene { ... }
    /// .debugTrajectories(enabled: true, duration: 2.0)  // Show 2 seconds of trails
    /// ```
    public func debugTrajectories(enabled: Bool = true, duration: Float = 1.0) -> NumenScene {
        var modified = sceneModifiers
        var debugConfig = modified.debug ?? DebugDSLConfiguration()
        debugConfig.showTrajectories = enabled
        debugConfig.trajectoryDuration = duration
        modified.debug = debugConfig
        return NumenScene(contentGroup: contentGroup, modifiers: modified, networkCallbacks: networkCallbacks, lifecycleCallbacks: lifecycleCallbacks, matchmakingConfig: matchmakingConfig, matchmakingCallbacks: matchmakingCallbacks)
    }

    /// Configure selection outline color for selected entities.
    ///
    /// Usage:
    /// ```swift
    /// NumenScene { ... }
    /// .debugSelection(outlineColor: .yellow)
    /// ```
    public func debugSelection(outlineColor: PrimitiveColor) -> NumenScene {
        var modified = sceneModifiers
        var debugConfig = modified.debug ?? DebugDSLConfiguration()
        debugConfig.selectionOutlineColor = outlineColor
        modified.debug = debugConfig
        return NumenScene(contentGroup: contentGroup, modifiers: modified, networkCallbacks: networkCallbacks, lifecycleCallbacks: lifecycleCallbacks, matchmakingConfig: matchmakingConfig, matchmakingCallbacks: matchmakingCallbacks)
    }

    /// Configure hit flash effect on collisions.
    ///
    /// Usage:
    /// ```swift
    /// NumenScene { ... }
    /// .debugHitFlash(enabled: true)
    /// ```
    public func debugHitFlash(enabled: Bool) -> NumenScene {
        var modified = sceneModifiers
        var debugConfig = modified.debug ?? DebugDSLConfiguration()
        debugConfig.hitFlashEnabled = enabled
        modified.debug = debugConfig
        return NumenScene(contentGroup: contentGroup, modifiers: modified, networkCallbacks: networkCallbacks, lifecycleCallbacks: lifecycleCallbacks, matchmakingConfig: matchmakingConfig, matchmakingCallbacks: matchmakingCallbacks)
    }

    /// Configure logging verbosity level.
    ///
    /// Usage:
    /// ```swift
    /// NumenScene { ... }
    /// .debugLog(level: .debug)
    /// .debugLog(level: .trace)  // Maximum verbosity
    /// ```
    public func debugLog(level: DebugLogLevel) -> NumenScene {
        var modified = sceneModifiers
        var debugConfig = modified.debug ?? DebugDSLConfiguration()
        debugConfig.logLevel = level
        modified.debug = debugConfig
        return NumenScene(contentGroup: contentGroup, modifiers: modified, networkCallbacks: networkCallbacks, lifecycleCallbacks: lifecycleCallbacks, matchmakingConfig: matchmakingConfig, matchmakingCallbacks: matchmakingCallbacks)
    }

    /// Enable network packet tracing for debugging multiplayer.
    ///
    /// Usage:
    /// ```swift
    /// NumenScene { ... }
    /// .debugNetworkTrace(enabled: true)
    /// ```
    public func debugNetworkTrace(enabled: Bool) -> NumenScene {
        var modified = sceneModifiers
        var debugConfig = modified.debug ?? DebugDSLConfiguration()
        debugConfig.networkTraceEnabled = enabled
        modified.debug = debugConfig
        return NumenScene(contentGroup: contentGroup, modifiers: modified, networkCallbacks: networkCallbacks, lifecycleCallbacks: lifecycleCallbacks, matchmakingConfig: matchmakingConfig, matchmakingCallbacks: matchmakingCallbacks)
    }

    /// Enable determinism verification checks.
    ///
    /// Usage:
    /// ```swift
    /// NumenScene { ... }
    /// .debugDeterminism(enabled: true)
    /// ```
    public func debugDeterminism(enabled: Bool) -> NumenScene {
        var modified = sceneModifiers
        var debugConfig = modified.debug ?? DebugDSLConfiguration()
        debugConfig.determinismChecksEnabled = enabled
        modified.debug = debugConfig
        return NumenScene(contentGroup: contentGroup, modifiers: modified, networkCallbacks: networkCallbacks, lifecycleCallbacks: lifecycleCallbacks, matchmakingConfig: matchmakingConfig, matchmakingCallbacks: matchmakingCallbacks)
    }

    // MARK: - Replay Configuration (15.8)

    /// Configure replay recording.
    ///
    /// Usage:
    /// ```swift
    /// NumenScene { ... }
    /// .replay(recording: true)  // Record to default location
    /// .replay(recording: true, path: "~/replays/")  // Record to custom path
    /// ```
    public func replay(recording: Bool, path: String? = nil) -> NumenScene {
        var modified = sceneModifiers
        if recording {
            modified.replay = ReplayDSLConfiguration(mode: .recording, storagePath: path)
        } else {
            modified.replay = nil
        }
        return NumenScene(contentGroup: contentGroup, modifiers: modified, networkCallbacks: networkCallbacks, lifecycleCallbacks: lifecycleCallbacks, matchmakingConfig: matchmakingConfig, matchmakingCallbacks: matchmakingCallbacks)
    }

    /// Configure replay playback.
    ///
    /// Usage:
    /// ```swift
    /// NumenScene { ... }
    /// .replay(playback: "~/replays/match-001.replay")
    /// ```
    public func replay(playback file: String) -> NumenScene {
        var modified = sceneModifiers
        modified.replay = ReplayDSLConfiguration(mode: .playback, storagePath: file, autoPlayMostRecent: true)
        return NumenScene(contentGroup: contentGroup, modifiers: modified, networkCallbacks: networkCallbacks, lifecycleCallbacks: lifecycleCallbacks, matchmakingConfig: matchmakingConfig, matchmakingCallbacks: matchmakingCallbacks)
    }

    // MARK: - Dedicated Server Configuration (15.9)

    /// Set the server region hint for matchmaking.
    ///
    /// Usage:
    /// ```swift
    /// NumenScene { ... }
    /// .authority(.dedicatedServer)
    /// .serverRegion("us-west-2")
    /// ```
    public func serverRegion(_ region: String) -> NumenScene {
        var modified = sceneModifiers
        var serverConfig = modified.server ?? ServerDSLConfiguration()
        serverConfig.regionHint = region
        modified.server = serverConfig
        return NumenScene(contentGroup: contentGroup, modifiers: modified, networkCallbacks: networkCallbacks, lifecycleCallbacks: lifecycleCallbacks, matchmakingConfig: matchmakingConfig, matchmakingCallbacks: matchmakingCallbacks)
    }

    /// Configure server lobby advertisement.
    ///
    /// Usage:
    /// ```swift
    /// NumenScene { ... }
    /// .serverLobby(advertise: true)  // Visible in server browser
    /// .serverLobby(advertise: false) // Private server
    /// ```
    public func serverLobby(advertise: Bool) -> NumenScene {
        var modified = sceneModifiers
        var serverConfig = modified.server ?? ServerDSLConfiguration()
        serverConfig.advertisesLobby = advertise
        modified.server = serverConfig
        return NumenScene(contentGroup: contentGroup, modifiers: modified, networkCallbacks: networkCallbacks, lifecycleCallbacks: lifecycleCallbacks, matchmakingConfig: matchmakingConfig, matchmakingCallbacks: matchmakingCallbacks)
    }

    /// Configure server metrics endpoint.
    ///
    /// Usage:
    /// ```swift
    /// NumenScene { ... }
    /// .serverMetrics(endpoint: "http://metrics.example.com/ingest")
    /// ```
    public func serverMetrics(endpoint: String) -> NumenScene {
        var modified = sceneModifiers
        var serverConfig = modified.server ?? ServerDSLConfiguration()
        serverConfig.metricsEndpoint = URL(string: endpoint)
        modified.server = serverConfig
        return NumenScene(contentGroup: contentGroup, modifiers: modified, networkCallbacks: networkCallbacks, lifecycleCallbacks: lifecycleCallbacks, matchmakingConfig: matchmakingConfig, matchmakingCallbacks: matchmakingCallbacks)
    }

    /// Configure server auto-suspend for serverless deployments.
    ///
    /// Usage:
    /// ```swift
    /// NumenScene { ... }
    /// .serverAutoSuspend(afterIdleSeconds: 300)  // Suspend after 5 min idle
    /// ```
    public func serverAutoSuspend(afterIdleSeconds seconds: UInt32) -> NumenScene {
        var modified = sceneModifiers
        var serverConfig = modified.server ?? ServerDSLConfiguration()
        serverConfig.autoSuspendAfterSecondsIdle = seconds
        modified.server = serverConfig
        return NumenScene(contentGroup: contentGroup, modifiers: modified, networkCallbacks: networkCallbacks, lifecycleCallbacks: lifecycleCallbacks, matchmakingConfig: matchmakingConfig, matchmakingCallbacks: matchmakingCallbacks)
    }

    /// Configure maximum players for the server.
    ///
    /// Usage:
    /// ```swift
    /// NumenScene { ... }
    /// .serverMaxPlayers(16)
    /// ```
    public func serverMaxPlayers(_ count: Int) -> NumenScene {
        var modified = sceneModifiers
        var serverConfig = modified.server ?? ServerDSLConfiguration()
        serverConfig.maxPlayers = count
        modified.server = serverConfig
        return NumenScene(contentGroup: contentGroup, modifiers: modified, networkCallbacks: networkCallbacks, lifecycleCallbacks: lifecycleCallbacks, matchmakingConfig: matchmakingConfig, matchmakingCallbacks: matchmakingCallbacks)
    }

    // MARK: - Lag Compensation Configuration (17.6)

    /// Enable or disable lag compensation for hit detection.
    ///
    /// When enabled, hit detection raycasts and overlap queries can be performed
    /// against historical world state, matching what the shooting client saw.
    ///
    /// Usage:
    /// ```swift
    /// NumenScene { ... }
    ///     .lagCompensation(enabled: true)
    /// ```
    public func lagCompensation(enabled: Bool) -> NumenScene {
        var modified = sceneModifiers
        var lagConfig = modified.lagCompensation ?? LagCompensationDSLConfiguration()
        lagConfig.enabled = enabled
        modified.lagCompensation = lagConfig
        return NumenScene(contentGroup: contentGroup, modifiers: modified, networkCallbacks: networkCallbacks, lifecycleCallbacks: lifecycleCallbacks, matchmakingConfig: matchmakingConfig, matchmakingCallbacks: matchmakingCallbacks)
    }

    /// Set the maximum rewind window for lag compensation in ticks.
    ///
    /// Higher values accommodate higher-latency players but increase history memory.
    /// Default is 12 ticks (~200ms at 60Hz).
    ///
    /// Usage:
    /// ```swift
    /// NumenScene { ... }
    ///     .lagCompensation(maxRewindTicks: 6)  // 100ms at 60Hz
    /// ```
    public func lagCompensation(maxRewindTicks: Int) -> NumenScene {
        var modified = sceneModifiers
        var lagConfig = modified.lagCompensation ?? LagCompensationDSLConfiguration()
        lagConfig.enabled = true
        lagConfig.maxRewindTicks = maxRewindTicks
        modified.lagCompensation = lagConfig
        return NumenScene(contentGroup: contentGroup, modifiers: modified, networkCallbacks: networkCallbacks, lifecycleCallbacks: lifecycleCallbacks, matchmakingConfig: matchmakingConfig, matchmakingCallbacks: matchmakingCallbacks)
    }

    /// Set the maximum rewind window for lag compensation in milliseconds.
    ///
    /// This is an alternative to specifying ticks directly. The value is converted
    /// to ticks based on the scene's tick rate.
    ///
    /// Usage:
    /// ```swift
    /// NumenScene { ... }
    ///     .lagCompensation(maxRewindMs: 150)  // 150ms rewind window
    /// ```
    public func lagCompensation(maxRewindMs: Int) -> NumenScene {
        var modified = sceneModifiers
        var lagConfig = modified.lagCompensation ?? LagCompensationDSLConfiguration()
        lagConfig.enabled = true
        lagConfig.maxRewindMs = maxRewindMs
        modified.lagCompensation = lagConfig
        return NumenScene(contentGroup: contentGroup, modifiers: modified, networkCallbacks: networkCallbacks, lifecycleCallbacks: lifecycleCallbacks, matchmakingConfig: matchmakingConfig, matchmakingCallbacks: matchmakingCallbacks)
    }

    /// Configure lag compensation with full options.
    ///
    /// Usage:
    /// ```swift
    /// NumenScene { ... }
    ///     .lagCompensation(enabled: true, maxRewindTicks: 12)
    /// ```
    public func lagCompensation(enabled: Bool, maxRewindTicks: Int) -> NumenScene {
        var modified = sceneModifiers
        var lagConfig = modified.lagCompensation ?? LagCompensationDSLConfiguration()
        lagConfig.enabled = enabled
        lagConfig.maxRewindTicks = maxRewindTicks
        modified.lagCompensation = lagConfig
        return NumenScene(contentGroup: contentGroup, modifiers: modified, networkCallbacks: networkCallbacks, lifecycleCallbacks: lifecycleCallbacks, matchmakingConfig: matchmakingConfig, matchmakingCallbacks: matchmakingCallbacks)
    }

    /// Set a full lag compensation configuration.
    ///
    /// Usage:
    /// ```swift
    /// NumenScene { ... }
    ///     .lagCompensation(
    ///         LagCompensationDSLConfiguration(
    ///             enabled: true,
    ///             maxRewindTicks: 12,
    ///             rewindStaticGeometry: false
    ///         )
    ///     )
    /// ```
    public func lagCompensation(_ configuration: LagCompensationDSLConfiguration) -> NumenScene {
        var modified = sceneModifiers
        modified.lagCompensation = configuration
        return NumenScene(contentGroup: contentGroup, modifiers: modified, networkCallbacks: networkCallbacks, lifecycleCallbacks: lifecycleCallbacks, matchmakingConfig: matchmakingConfig, matchmakingCallbacks: matchmakingCallbacks)
    }

    /// Enable debug visualization for lag compensation.
    ///
    /// Shows rewound entity positions during hit detection. Only active in DEBUG builds.
    ///
    /// Usage:
    /// ```swift
    /// #if DEBUG
    /// NumenScene { ... }
    ///     .debugLagCompensation(enabled: true)
    /// #endif
    /// ```
    public func debugLagCompensation(enabled: Bool) -> NumenScene {
        var modified = sceneModifiers
        modified.showsLagCompensationDebug = enabled
        return NumenScene(contentGroup: contentGroup, modifiers: modified, networkCallbacks: networkCallbacks, lifecycleCallbacks: lifecycleCallbacks, matchmakingConfig: matchmakingConfig, matchmakingCallbacks: matchmakingCallbacks)
    }

    /// Configure lag compensation debug visualization with specific options.
    ///
    /// Usage:
    /// ```swift
    /// #if DEBUG
    /// NumenScene { ... }
    ///     .debugLagCompensation(showGhosts: true, showRaycasts: true)
    /// #endif
    /// ```
    ///
    /// - Parameters:
    ///   - showGhosts: Show ghost entities at historical positions.
    ///   - showCurrentPosition: Show ghost at current position for comparison.
    ///   - showRaycasts: Show raycast lines from shooter to hit point.
    ///   - hitDisplayDuration: How long hits remain visible (seconds).
    public func debugLagCompensation(
        showGhosts: Bool = true,
        showCurrentPosition: Bool = true,
        showRaycasts: Bool = true,
        hitDisplayDuration: Float = 1.0
    ) -> NumenScene {
        var modified = sceneModifiers
        modified.showsLagCompensationDebug = true
        modified.lagCompensationDebugVisualization = LagCompensationDebugVisualization(
            showGhosts: showGhosts,
            showCurrentPosition: showCurrentPosition,
            showRaycasts: showRaycasts,
            hitDisplayDuration: hitDisplayDuration
        )
        return NumenScene(contentGroup: contentGroup, modifiers: modified, networkCallbacks: networkCallbacks, lifecycleCallbacks: lifecycleCallbacks, matchmakingConfig: matchmakingConfig, matchmakingCallbacks: matchmakingCallbacks)
    }

    /// Configure lag compensation debug visualization with a preset configuration.
    ///
    /// Usage:
    /// ```swift
    /// #if DEBUG
    /// NumenScene { ... }
    ///     .debugLagCompensation(.ghostsOnly)
    /// #endif
    /// ```
    public func debugLagCompensation(_ visualization: LagCompensationDebugVisualization) -> NumenScene {
        var modified = sceneModifiers
        modified.showsLagCompensationDebug = true
        modified.lagCompensationDebugVisualization = visualization
        return NumenScene(contentGroup: contentGroup, modifiers: modified, networkCallbacks: networkCallbacks, lifecycleCallbacks: lifecycleCallbacks, matchmakingConfig: matchmakingConfig, matchmakingCallbacks: matchmakingCallbacks)
    }

    // MARK: - Compilation

    /// Compile the scene into a collected representation.
    public func compile() -> CompiledScene {
        var collector = SceneCollector()

        // Apply scene-level modifiers to configuration
        collector.configuration.tickRate = sceneModifiers.tickRate
        collector.configuration.authority = sceneModifiers.authority
        collector.configuration.interpolationDelay = sceneModifiers.interpolationDelay
        collector.configuration.camera = sceneModifiers.camera
        collector.configuration.gravity = sceneModifiers.gravity
        collector.configuration.worldBounds = sceneModifiers.worldBounds
        collector.configuration.showsPhysicsDebug = sceneModifiers.showsPhysicsDebug
        collector.configuration.showsInterpolationDebug = sceneModifiers.showsInterpolationDebug
        collector.configuration.serverEndpoint = sceneModifiers.serverEndpoint

        // World Configuration (15.4)
        collector.configuration.randomSeed = sceneModifiers.randomSeed
        collector.configuration.maxEntities = sceneModifiers.maxEntities
        collector.configuration.groundThresholdCosine = sceneModifiers.groundThresholdCosine
        collector.configuration.solverQuality = sceneModifiers.solverQuality
        collector.configuration.solverIterations = sceneModifiers.solverIterations
        collector.configuration.solverBaumgarte = sceneModifiers.solverBaumgarte
        collector.configuration.solverWarmStarting = sceneModifiers.solverWarmStarting
        collector.configuration.inputParameters = sceneModifiers.inputParameters

        // Network Configuration (15.5)
        collector.configuration.maxBytesPerTick = sceneModifiers.maxBytesPerTick
        collector.configuration.snapshotCadenceTicks = sceneModifiers.snapshotCadenceTicks
        collector.configuration.networkLOD = sceneModifiers.networkLOD
        collector.configuration.prioritizeByProximity = sceneModifiers.prioritizeByProximity
        collector.configuration.sessionTimeoutSeconds = sceneModifiers.sessionTimeoutSeconds
        collector.configuration.maxCommandsPerTick = sceneModifiers.maxCommandsPerTick
        collector.configuration.compressionThresholdRatio = sceneModifiers.compressionThresholdRatio

        // Prediction Configuration (15.6)
        collector.configuration.predictionEnabled = sceneModifiers.predictionEnabled
        collector.configuration.reconciliationEnabled = sceneModifiers.reconciliationEnabled
        collector.configuration.maxPredictionTicks = sceneModifiers.maxPredictionTicks
        collector.configuration.reconciliationLookbackTicks = sceneModifiers.reconciliationLookbackTicks
        collector.configuration.correctionSmoothingTicks = sceneModifiers.correctionSmoothingTicks
        collector.configuration.correctionPositionThreshold = sceneModifiers.correctionPositionThreshold

        // Broad Phase Configuration (15.7)
        collector.configuration.broadPhase = sceneModifiers.broadPhase

        // Debug & Replay Configuration (15.8)
        collector.configuration.debug = sceneModifiers.debug
        collector.configuration.replay = sceneModifiers.replay

        // Dedicated Server Configuration (15.9)
        collector.configuration.server = sceneModifiers.server

        // Lag Compensation Configuration (17.6)
        collector.configuration.lagCompensation = sceneModifiers.lagCompensation
        collector.configuration.showsLagCompensationDebug = sceneModifiers.showsLagCompensationDebug
        collector.configuration.lagCompensationDebugVisualization = sceneModifiers.lagCompensationDebugVisualization

        // Collect all entities from content group
        contentGroup.collect(into: &collector)

        // Extract joint descriptors from entities
        var joints: [JointDescriptor] = []
        for entity in collector.entities {
            if let jointMods = entity.modifiers.joints {
                joints.append(contentsOf: jointMods.joints)
            }
        }

        return CompiledScene(
            entities: collector.entities,
            configuration: collector.configuration,
            sceneTickCallbackID: sceneModifiers.sceneTickCallbackID,
            networkCallbacks: networkCallbacks,
            lifecycleCallbacks: lifecycleCallbacks,
            joints: joints,
            matchmakingConfig: matchmakingConfig,
            matchmakingCallbacks: matchmakingCallbacks
        )
    }

    /// Build an `EngineConfiguration` from this scene.
    public func buildConfiguration() -> EngineConfiguration {
        let compiled = compile()
        let config = compiled.configuration

        // For multiplayer modes, use the same endpoint for all channels
        let endpoint = config.serverEndpoint

        // Build solver settings from scene configuration
        let solver = buildSolverSettings(from: config)

        // Build input defaults
        let inputDefaults: InputDefaults
        if let params = config.inputParameters {
            inputDefaults = InputDefaults(maxSpeed: params.maxSpeed, damping: params.damping)
        } else {
            inputDefaults = InputDefaults()
        }

        // Build snapshot broadcast configuration (15.5)
        let snapshotBroadcast = buildSnapshotBroadcastConfiguration(from: config)

        // Build session routing configuration (15.5)
        let sessionRouting = buildSessionRoutingConfiguration(from: config)

        // Build prediction configuration (15.6)
        let prediction = buildPredictionConfiguration(from: config)

        // Build debug configuration (15.8)
        let debugConfig = buildDebugConfiguration(from: config)

        // Build replay configuration (15.8)
        let replayConfig = buildReplayConfiguration(from: config)

        // Build visual overlay configuration (15.8)
        let visuals = buildVisualOverlayConfiguration(from: config)

        // Build dedicated server options (15.9)
        let dedicatedServer = buildDedicatedServerOptions(from: config)

        // Build lag compensation configuration (17.6)
        let lagCompensationConfig = buildLagCompensationConfiguration(from: config)

        return EngineConfiguration(
            simulation: SimulationConfiguration(
                ticksPerSecond: config.tickRate,
                interpolationDelayTicks: config.interpolationDelay,
                gravity: config.gravity,
                groundThresholdCosine: config.groundThresholdCosine ?? 0.707,
                randomSeed: config.randomSeed ?? 0,
                maxEntityCount: config.maxEntities ?? 2_048,
                solver: solver,
                inputDefaults: inputDefaults,
                broadPhase: buildBroadPhaseSettings(from: config)
            ),
            prediction: prediction,
            networking: NetworkConfiguration(
                authorityMode: config.authority,
                commandEndpoint: endpoint,
                snapshotEndpoint: endpoint,
                timeSyncEndpoint: endpoint,
                dedicatedServer: dedicatedServer,
                snapshotBroadcast: snapshotBroadcast,
                sessionRouting: sessionRouting
            ),
            renderer: RealityKitHookConfiguration(
                visuals: visuals
            ),
            replay: replayConfig,
            debug: debugConfig,
            lagCompensation: lagCompensationConfig
        )
    }

    /// Build SolverSettings from scene configuration.
    private func buildSolverSettings(from config: SceneConfiguration) -> SolverSettings {
        // Start with defaults or preset
        var solver: SolverSettings

        // Apply solver quality preset if specified
        if let preset = config.solverQuality {
            switch preset {
            case .fast:
                solver = .fast
            case .balanced:
                solver = .balanced
            case .highQuality:
                solver = .highQuality
            case .custom(let velocity, let position):
                solver = SolverSettings(velocityIterations: velocity, positionIterations: position)
            }
        } else {
            solver = .balanced
        }

        // Apply explicit iteration overrides if specified
        if let iterations = config.solverIterations {
            solver = SolverSettings(
                velocityIterations: iterations.velocity,
                positionIterations: iterations.position,
                baumgarte: solver.baumgarte,
                warmStarting: solver.warmStarting
            )
        }

        // Apply individual setting overrides
        if let baumgarte = config.solverBaumgarte {
            solver = SolverSettings(
                velocityIterations: solver.velocityIterations,
                positionIterations: solver.positionIterations,
                baumgarte: baumgarte,
                warmStarting: solver.warmStarting
            )
        }

        if let warmStarting = config.solverWarmStarting {
            solver = SolverSettings(
                velocityIterations: solver.velocityIterations,
                positionIterations: solver.positionIterations,
                baumgarte: solver.baumgarte,
                warmStarting: warmStarting
            )
        }

        return solver
    }

    /// Build SnapshotBroadcastConfiguration from scene configuration.
    private func buildSnapshotBroadcastConfiguration(
        from config: SceneConfiguration
    ) -> NetworkConfiguration.SnapshotBroadcastConfiguration {
        NetworkConfiguration.SnapshotBroadcastConfiguration(
            maxBytesPerTick: config.maxBytesPerTick ?? .max,
            cadenceOverrideTicks: config.snapshotCadenceTicks,
            lodFalloffDistance: config.networkLOD?.falloffDistance ?? 0,
            farDistanceTickStride: config.networkLOD?.farTickStride ?? 1,
            prioritizeByProximity: config.prioritizeByProximity ?? true,
            minimumCompressionSavingsRatio: config.compressionThresholdRatio ?? 0
        )
    }

    /// Build SessionRoutingConfiguration from scene configuration.
    private func buildSessionRoutingConfiguration(
        from config: SceneConfiguration
    ) -> NetworkConfiguration.SessionRoutingConfiguration {
        NetworkConfiguration.SessionRoutingConfiguration(
            maxCommandsPerTick: config.maxCommandsPerTick ?? 32,
            idleTimeoutSeconds: config.sessionTimeoutSeconds ?? 15
        )
    }

    /// Build PredictionConfiguration from scene configuration.
    private func buildPredictionConfiguration(
        from config: SceneConfiguration
    ) -> PredictionConfiguration {
        PredictionConfiguration(
            isPredictionEnabled: config.predictionEnabled ?? true,
            allowsStateReconciliation: config.reconciliationEnabled ?? true,
            maxPredictionTicks: config.maxPredictionTicks ?? 6,
            reconciliationLookbackTicks: config.reconciliationLookbackTicks ?? 12,
            correctionSmoothingTicks: config.correctionSmoothingTicks ?? 2,
            correctionPositionThreshold: config.correctionPositionThreshold ?? 0.05
        )
    }

    /// Build BroadPhaseSettings from scene configuration.
    private func buildBroadPhaseSettings(
        from config: SceneConfiguration
    ) -> BroadPhaseSettings {
        guard let preset = config.broadPhase else {
            return BroadPhaseSettings()  // Default: dynamicBVH
        }

        switch preset {
        case .uniformGrid(let cellSize):
            return BroadPhaseSettings(algorithm: .uniformGrid, gridCellSize: cellSize)
        case .dynamicBVH:
            return .dynamicBVH
        case .sweepAndPrune(let axis):
            let axisIndex: Int
            switch axis {
            case .x: axisIndex = 0
            case .y: axisIndex = 1
            case .z: axisIndex = 2
            }
            return BroadPhaseSettings(algorithm: .sweepAndPrune, sweepAxis: axisIndex)
        case .automatic:
            return BroadPhaseSettings()
        }
    }

    /// Build DebugConfiguration from scene configuration.
    private func buildDebugConfiguration(from config: SceneConfiguration) -> DebugConfiguration {
        guard let debug = config.debug else {
            return DebugConfiguration()
        }

        // Convert DSL log level to core log level
        let verbosity: DebugConfiguration.Verbosity
        switch debug.logLevel {
        case .silent: verbosity = .silent
        case .error: verbosity = .error
        case .warning: verbosity = .warning
        case .info: verbosity = .info
        case .debug: verbosity = .debug
        case .trace: verbosity = .trace
        }

        return DebugConfiguration(
            logVerbosity: verbosity,
            enableDeterminismChecks: debug.determinismChecksEnabled,
            enableNetworkTracing: debug.networkTraceEnabled
        )
    }

    /// Build ReplayConfiguration from scene configuration.
    private func buildReplayConfiguration(from config: SceneConfiguration) -> ReplayConfiguration {
        guard let replay = config.replay else {
            return ReplayConfiguration()
        }

        let storageURL: URL?
        if let path = replay.storagePath {
            storageURL = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
        } else {
            storageURL = nil
        }

        return ReplayConfiguration(
            isRecordingEnabled: replay.mode == .recording,
            isPlaybackEnabled: replay.mode == .playback,
            storageURL: storageURL,
            autoReplayMostRecent: replay.autoPlayMostRecent
        )
    }

    /// Build VisualOverlayConfiguration from scene configuration.
    private func buildVisualOverlayConfiguration(from config: SceneConfiguration) -> VisualOverlayConfiguration {
        // Start with legacy showsPhysicsDebug support
        var showsPhysics = config.showsPhysicsDebug

        // Apply debug configuration if present
        let debug = config.debug

        // If debug config has any physics viz enabled, turn on physics debug
        if let d = debug, (d.showColliders || d.showContacts || d.showForces) {
            showsPhysics = true
        }

        return VisualOverlayConfiguration(
            showsSelectionOutlines: debug?.selectionOutlineColor != nil,
            showsHitFlashes: debug?.hitFlashEnabled ?? false,
            showsTrajectoryLines: debug?.showTrajectories ?? false,
            showsDebugOverlay: debug != nil,
            showsPhysicsDebug: showsPhysics,
            showsInterpolationDebug: config.showsInterpolationDebug
        )
    }

    /// Build DedicatedServerOptions from scene configuration.
    private func buildDedicatedServerOptions(from config: SceneConfiguration) -> DedicatedServerOptions? {
        guard let server = config.server else {
            return nil
        }

        return DedicatedServerOptions(
            regionHint: server.regionHint,
            advertisesLobby: server.advertisesLobby,
            metricsEndpoint: server.metricsEndpoint,
            autoSuspendAfterSecondsIdle: server.autoSuspendAfterSecondsIdle,
            maxPlayers: server.maxPlayers
        )
    }

    /// Build LagCompensationConfiguration from scene configuration.
    private func buildLagCompensationConfiguration(
        from config: SceneConfiguration
    ) -> LagCompensationConfiguration {
        guard let lagComp = config.lagCompensation else {
            // Default: enabled with 12 ticks (~200ms)
            return LagCompensationConfiguration()
        }

        let maxTicks = lagComp.resolvedMaxRewindTicks(tickRate: config.tickRate)

        return LagCompensationConfiguration(
            enabled: lagComp.enabled,
            maxRewindTicks: maxTicks,
            rewindStaticGeometry: lagComp.rewindStaticGeometry ?? false,
            showDebugVisualization: config.showsLagCompensationDebug
        )
    }
}

/// Scene-level modifiers storage.
private struct SceneModifiers: Sendable {
    var tickRate: UInt16 = 60
    var authority: EngineAuthorityMode = .singlePlayer
    var interpolationDelay: UInt16 = 2
    var camera: CameraConfiguration = .thirdPerson()
    var gravity: SimVec3 = SimVec3(x: 0, y: -9.81, z: 0)
    var worldBounds: WorldBoundsConfiguration?
    var sceneTickCallbackID: SceneTickCallbackID?
    var showsPhysicsDebug: Bool = false
    var showsInterpolationDebug: Bool = false
    var serverEndpoint: NetworkEndpoint?

    // World Configuration (15.4)
    var randomSeed: UInt64?
    var maxEntities: Int?
    var groundThresholdCosine: Float?
    var solverQuality: SolverQualityPreset?
    var solverIterations: (velocity: Int, position: Int)?
    var solverBaumgarte: Float?
    var solverWarmStarting: Bool?
    var inputParameters: InputParameterDefaults?

    // Network Configuration (15.5)
    var maxBytesPerTick: Int?
    var snapshotCadenceTicks: UInt32?
    var networkLOD: NetworkLODConfiguration?
    var prioritizeByProximity: Bool?
    var sessionTimeoutSeconds: TimeInterval?
    var maxCommandsPerTick: Int?
    var compressionThresholdRatio: Double?

    // Prediction Configuration (15.6)
    var predictionEnabled: Bool?
    var reconciliationEnabled: Bool?
    var maxPredictionTicks: UInt16?
    var reconciliationLookbackTicks: UInt16?
    var correctionSmoothingTicks: UInt16?
    var correctionPositionThreshold: Float?

    // Broad Phase Configuration (15.7)
    var broadPhase: BroadPhasePreset?

    // Debug & Replay Configuration (15.8)
    var debug: DebugDSLConfiguration?
    var replay: ReplayDSLConfiguration?

    // Dedicated Server Configuration (15.9)
    var server: ServerDSLConfiguration?

    // Lag Compensation Configuration (17.6)
    var lagCompensation: LagCompensationDSLConfiguration?
    var showsLagCompensationDebug: Bool = false

    // Lag Compensation Debug Visualization (17.8)
    var lagCompensationDebugVisualization: LagCompensationDebugVisualization?
}

/// The result of compiling a `NumenScene`.
public struct CompiledScene: Sendable {
    public let entities: [EntityDescriptor]
    public let configuration: SceneConfiguration
    public let sceneTickCallbackID: SceneTickCallbackID?
    public let networkCallbacks: SceneNetworkCallbacks?
    public let lifecycleCallbacks: SceneLifecycleCallbacks?

    /// Joint descriptors extracted from entities for constraint solving.
    public let joints: [JointDescriptor]

    /// Matchmaking configuration from DSL.
    public let matchmakingConfig: MatchmakingDSLConfiguration?

    /// Matchmaking callbacks from DSL.
    public let matchmakingCallbacks: SceneMatchmakingCallbacks?

    public init(
        entities: [EntityDescriptor],
        configuration: SceneConfiguration,
        sceneTickCallbackID: SceneTickCallbackID? = nil,
        networkCallbacks: SceneNetworkCallbacks? = nil,
        lifecycleCallbacks: SceneLifecycleCallbacks? = nil,
        joints: [JointDescriptor] = [],
        matchmakingConfig: MatchmakingDSLConfiguration? = nil,
        matchmakingCallbacks: SceneMatchmakingCallbacks? = nil
    ) {
        self.entities = entities
        self.configuration = configuration
        self.sceneTickCallbackID = sceneTickCallbackID
        self.networkCallbacks = networkCallbacks
        self.lifecycleCallbacks = lifecycleCallbacks
        self.joints = joints
        self.matchmakingConfig = matchmakingConfig
        self.matchmakingCallbacks = matchmakingCallbacks
    }
}
