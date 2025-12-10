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
        lifecycleCallbacks: SceneLifecycleCallbacks? = nil
    ) {
        self.contentGroup = contentGroup
        self.sceneModifiers = modifiers
        self.networkCallbacks = networkCallbacks
        self.lifecycleCallbacks = lifecycleCallbacks
    }

    // MARK: - Scene Modifiers

    /// Set the simulation tick rate (ticks per second).
    public func tickRate(_ rate: UInt16) -> NumenScene {
        var modified = sceneModifiers
        modified.tickRate = rate
        return NumenScene(contentGroup: contentGroup, modifiers: modified, networkCallbacks: networkCallbacks, lifecycleCallbacks: lifecycleCallbacks)
    }

    /// Set the authority mode for the scene.
    public func authority(_ mode: EngineAuthorityMode) -> NumenScene {
        var modified = sceneModifiers
        modified.authority = mode
        return NumenScene(contentGroup: contentGroup, modifiers: modified, networkCallbacks: networkCallbacks, lifecycleCallbacks: lifecycleCallbacks)
    }

    /// Set the interpolation delay for rendering smoothness.
    public func interpolationDelay(_ ticks: UInt16) -> NumenScene {
        var modified = sceneModifiers
        modified.interpolationDelay = ticks
        return NumenScene(contentGroup: contentGroup, modifiers: modified, networkCallbacks: networkCallbacks, lifecycleCallbacks: lifecycleCallbacks)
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
        return NumenScene(contentGroup: contentGroup, modifiers: modified, networkCallbacks: networkCallbacks, lifecycleCallbacks: lifecycleCallbacks)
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
        return NumenScene(contentGroup: contentGroup, modifiers: modified, networkCallbacks: networkCallbacks, lifecycleCallbacks: lifecycleCallbacks)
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
        return NumenScene(contentGroup: contentGroup, modifiers: modified, networkCallbacks: networkCallbacks, lifecycleCallbacks: lifecycleCallbacks)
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
        return NumenScene(contentGroup: contentGroup, modifiers: modified, networkCallbacks: networkCallbacks, lifecycleCallbacks: lifecycleCallbacks)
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
        return NumenScene(contentGroup: contentGroup, modifiers: modified, networkCallbacks: networkCallbacks, lifecycleCallbacks: lifecycleCallbacks)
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
        return NumenScene(contentGroup: contentGroup, modifiers: modified, networkCallbacks: networkCallbacks, lifecycleCallbacks: lifecycleCallbacks)
    }

    /// Configure the server endpoint for multiplayer using a NetworkEndpoint.
    public func server(_ endpoint: NetworkEndpoint) -> NumenScene {
        var modified = sceneModifiers
        modified.serverEndpoint = endpoint
        return NumenScene(contentGroup: contentGroup, modifiers: modified, networkCallbacks: networkCallbacks, lifecycleCallbacks: lifecycleCallbacks)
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
        collector.configuration.serverEndpoint = sceneModifiers.serverEndpoint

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
            joints: joints
        )
    }

    /// Build an `EngineConfiguration` from this scene.
    public func buildConfiguration() -> EngineConfiguration {
        let compiled = compile()

        // For multiplayer modes, use the same endpoint for all channels
        let endpoint = compiled.configuration.serverEndpoint

        return EngineConfiguration(
            simulation: SimulationConfiguration(
                ticksPerSecond: compiled.configuration.tickRate,
                interpolationDelayTicks: compiled.configuration.interpolationDelay,
                gravity: compiled.configuration.gravity
            ),
            networking: NetworkConfiguration(
                authorityMode: compiled.configuration.authority,
                commandEndpoint: endpoint,
                snapshotEndpoint: endpoint,
                timeSyncEndpoint: endpoint
            ),
            renderer: RealityKitHookConfiguration(
                visuals: VisualOverlayConfiguration(
                    showsPhysicsDebug: compiled.configuration.showsPhysicsDebug
                )
            )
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
    var serverEndpoint: NetworkEndpoint?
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

    public init(
        entities: [EntityDescriptor],
        configuration: SceneConfiguration,
        sceneTickCallbackID: SceneTickCallbackID? = nil,
        networkCallbacks: SceneNetworkCallbacks? = nil,
        lifecycleCallbacks: SceneLifecycleCallbacks? = nil,
        joints: [JointDescriptor] = []
    ) {
        self.entities = entities
        self.configuration = configuration
        self.sceneTickCallbackID = sceneTickCallbackID
        self.networkCallbacks = networkCallbacks
        self.lifecycleCallbacks = lifecycleCallbacks
        self.joints = joints
    }
}
