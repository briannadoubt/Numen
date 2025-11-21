import Foundation
import NumenCore
import NumenNetwork
import NumenSimulation

/// `NumenEngine` is the public-facing runtime façade that ties configuration, simulation, networking,
/// and renderer hooks together. The type is an `actor`, so lifecycle methods (`start`, `pause`,
/// `resume`, `stop`) plus callbacks execute on a single serial executor; callers should hop to the
/// main actor (or other executors) inside their hooks when coordinating UI.
public actor NumenEngine {
    public enum State: Sendable {
        case idle
        case running
        case paused
        case stopped
    }

    public enum RuntimeError: Error, Sendable, Equatable {
        case invalidTransition(from: State, to: State)
    }

    public struct Hooks: Sendable {
        public typealias LifecycleCallback = @Sendable (State, Config) -> Void
        public typealias RendererCallback = @Sendable (RendererEvent) -> Void
        public typealias ErrorCallback = @Sendable (RuntimeError) -> Void

        public var onStateChanged: LifecycleCallback?
        public var onRendererEvent: RendererCallback?
        public var onError: ErrorCallback?

        public init(
            onStateChanged: LifecycleCallback? = nil,
            onRendererEvent: RendererCallback? = nil,
            onError: ErrorCallback? = nil
        ) {
            self.onStateChanged = onStateChanged
            self.onRendererEvent = onRendererEvent
            self.onError = onError
        }
    }

    public enum RendererEvent: Sendable, Equatable {
        case endpointUpdated(RendererEndpointDescriptor)
    }

    public struct RendererEndpointDescriptor: Sendable, Equatable {
        public enum State: Sendable, Equatable {
            case inactive
            case ready
            case attached
        }

        public var configuration: RealityKitHookConfiguration
        public var state: State

        public init(configuration: RealityKitHookConfiguration, state: State) {
            self.configuration = configuration
            self.state = state
        }

        public var identifier: String? {
            configuration.hookIdentifier
        }

        public var isRendererEnabled: Bool {
            configuration.isRendererEnabled && state != .inactive
        }
    }

    public struct SubsystemStatus: Sendable, Equatable {
        public struct Simulation: Sendable, Equatable {
            public var tickRate: UInt16
            public var interpolationDelayTicks: UInt16
            public var currentTick: Tick
            public var lag: SimTime
        }

        public struct Networking: Sendable, Equatable {
            public struct Endpoint: Sendable, Equatable {
                public var role: NetworkConfiguration.EndpointRole
                public var endpoint: NetworkEndpoint?
            }

            public var authorityMode: EngineAuthorityMode
            public var autoConnect: Bool
            public var supportsPeerToPeerFallback: Bool
            public var endpoints: [Endpoint]
        }

        public struct Renderer: Sendable, Equatable {
            public var isRendererEnabled: Bool
            public var callbackDispatch: RealityKitHookConfiguration.CallbackDispatch
            public var automaticallyCreatesDefaultScene: Bool
            public var hookIdentifier: String?
            public var state: RendererEndpointDescriptor.State
        }

        public var simulation: Simulation
        public var networking: Networking
        public var renderer: Renderer
    }

    public struct RuntimeDescriptor: Sendable, Equatable {
        public var state: State
        public var authorityMode: EngineAuthorityMode
        public var rendererEnabled: Bool
        public var tickRate: UInt16
        public var predictionEnabled: Bool
        public var networkEndpoints: [String]
    }

    public typealias Config = EngineConfiguration

    public let config: Config
    public private(set) var state: State = .idle

    private var hooks: Hooks
    private var simulation: SimulationSubsystem
    private var networking: NetworkingSubsystem
    private var renderer: RendererSubsystem

    public init(config: Config = .defaultDesktop, hooks: Hooks = Hooks()) {
        self.config = config
        self.hooks = hooks
        self.simulation = SimulationSubsystem(configuration: config.simulation)
        self.networking = NetworkingSubsystem(configuration: config.networking)
        self.renderer = RendererSubsystem(configuration: config.renderer)
    }

    /// Starts (or restarts) the runtime, rebuilding subsystem handles so subsequent cards can wire
    /// real tick scheduling, networking, and renderer callbacks.
    public func start() {
        guard state == .idle || state == .stopped else {
            emitError(.invalidTransition(from: state, to: .running))
            return
        }
        simulation.prepareForRun()
        networking.refreshHandles()
        renderer.prepareForRun()
        transition(to: .running)
        emitRendererEndpointUpdate()
    }

    /// Pauses the runtime loop without tearing down subsystem state.
    public func pause() {
        guard state == .running else {
            emitError(.invalidTransition(from: state, to: .paused))
            return
        }
        transition(to: .paused)
    }

    /// Resumes work after `pause()`.
    public func resume() {
        guard state == .paused else {
            emitError(.invalidTransition(from: state, to: .running))
            return
        }
        transition(to: .running)
    }

    /// Stops the runtime loop and resets subsystem state so a subsequent `start()` boots cleanly.
    public func stop() {
        switch state {
        case .running, .paused:
            simulation.resetState()
            networking.refreshHandles()
            renderer.markStopped()
            transition(to: .stopped)
            emitRendererEndpointUpdate()
        case .stopped:
            return
        case .idle:
            emitError(.invalidTransition(from: state, to: .stopped))
        }
    }

    /// Installs new hook callbacks. Optionally replays the current lifecycle + renderer state so
    /// tooling can update immediately after swapping delegates.
    public func updateHooks(_ newHooks: Hooks, replayCurrentState: Bool = false) {
        hooks = newHooks
        guard replayCurrentState else { return }
        hooks.onStateChanged?(state, config)
        emitRendererEndpointUpdate()
    }

    /// Returns lightweight summaries of subsystem state for diagnostics dashboards or overlays.
    public func subsystemStatus() -> SubsystemStatus {
        SubsystemStatus(
            simulation: simulation.statusSnapshot(),
            networking: networking.statusSnapshot(),
            renderer: renderer.statusSnapshot()
        )
    }

    /// Current renderer endpoint descriptor, useful for integrating RealityKit shims.
    public func rendererEndpointDescriptor() -> RendererEndpointDescriptor {
        renderer.endpoint
    }

    /// Handy summary for debugging overlays and integration tests.
    public func descriptor() -> RuntimeDescriptor {
        let rendererStatus = renderer.statusSnapshot()
        let networkingStatus = networking.statusSnapshot()
        return RuntimeDescriptor(
            state: state,
            authorityMode: config.networking.authorityMode,
            rendererEnabled: rendererStatus.isRendererEnabled,
            tickRate: config.simulation.ticksPerSecond,
            predictionEnabled: config.prediction.isPredictionEnabled,
            networkEndpoints: networkingStatus.endpoints.compactMap { status in
                guard let endpoint = status.endpoint else { return nil }
                return "\(status.role.rawValue): \(endpoint.addressDescription)"
            }
        )
    }

    private func transition(to newState: State) {
        state = newState
        hooks.onStateChanged?(newState, config)
    }

    private func emitRendererEndpointUpdate() {
        hooks.onRendererEvent?(.endpointUpdated(renderer.endpoint))
    }

    private func emitError(_ error: RuntimeError) {
        hooks.onError?(error)
    }
}

private struct SimulationSubsystem {
    var configuration: SimulationConfiguration
    var world: WorldState
    var inputBuffer: SimulationInputBuffer
    var stepper: FixedTimeStepStepper
    var snapshotGenerator: SnapshotDeltaGenerator

    init(configuration: SimulationConfiguration) {
        self.configuration = configuration
        self.world = WorldState(parameters: WorldState.Parameters(simulation: configuration))
        self.inputBuffer = SimulationInputBuffer()
        self.stepper = FixedTimeStepStepper(configuration: configuration)
        self.snapshotGenerator = SnapshotDeltaGenerator()
    }

    mutating func prepareForRun() {
        resetState()
    }

    mutating func resetState() {
        world = WorldState(parameters: WorldState.Parameters(simulation: configuration))
        inputBuffer = SimulationInputBuffer()
        stepper = FixedTimeStepStepper(configuration: configuration)
        snapshotGenerator = SnapshotDeltaGenerator()
    }

    func statusSnapshot() -> NumenEngine.SubsystemStatus.Simulation {
        NumenEngine.SubsystemStatus.Simulation(
            tickRate: configuration.ticksPerSecond,
            interpolationDelayTicks: configuration.interpolationDelayTicks,
            currentTick: world.tick,
            lag: stepper.lag
        )
    }
}

private struct NetworkingSubsystem {
    var configuration: NetworkConfiguration
    private var handles: [NetworkConfiguration.EndpointRole: NetworkEndpoint?]

    init(configuration: NetworkConfiguration) {
        self.configuration = configuration
        self.handles = Self.makeHandleSnapshot(configuration: configuration)
    }

    mutating func refreshHandles() {
        handles = Self.makeHandleSnapshot(configuration: configuration)
    }

    func statusSnapshot() -> NumenEngine.SubsystemStatus.Networking {
        let endpoints = NetworkConfiguration.EndpointRole.allCases.map { role in
            NumenEngine.SubsystemStatus.Networking.Endpoint(role: role, endpoint: handles[role] ?? nil)
        }
        return NumenEngine.SubsystemStatus.Networking(
            authorityMode: configuration.authorityMode,
            autoConnect: configuration.autoConnect,
            supportsPeerToPeerFallback: configuration.supportsPeerToPeerFallback,
            endpoints: endpoints
        )
    }

    private static func makeHandleSnapshot(
        configuration: NetworkConfiguration
    ) -> [NetworkConfiguration.EndpointRole: NetworkEndpoint?] {
        var snapshot: [NetworkConfiguration.EndpointRole: NetworkEndpoint?] = [:]
        for role in NetworkConfiguration.EndpointRole.allCases {
            snapshot[role] = configuration.endpoint(for: role)
        }
        return snapshot
    }
}

private struct RendererSubsystem {
    var configuration: RealityKitHookConfiguration
    private(set) var endpoint: NumenEngine.RendererEndpointDescriptor

    init(configuration: RealityKitHookConfiguration) {
        self.configuration = configuration
        let state: NumenEngine.RendererEndpointDescriptor.State = configuration.isRendererEnabled ? .ready : .inactive
        self.endpoint = NumenEngine.RendererEndpointDescriptor(configuration: configuration, state: state)
    }

    mutating func prepareForRun() {
        endpoint = NumenEngine.RendererEndpointDescriptor(
            configuration: configuration,
            state: configuration.isRendererEnabled ? .ready : .inactive
        )
    }

    mutating func markStopped() {
        endpoint = NumenEngine.RendererEndpointDescriptor(configuration: configuration, state: .inactive)
    }

    func statusSnapshot() -> NumenEngine.SubsystemStatus.Renderer {
        NumenEngine.SubsystemStatus.Renderer(
            isRendererEnabled: endpoint.isRendererEnabled,
            callbackDispatch: configuration.callbackDispatch,
            automaticallyCreatesDefaultScene: configuration.automaticallyCreatesDefaultScene,
            hookIdentifier: configuration.hookIdentifier,
            state: endpoint.state
        )
    }
}

// MARK: - Default presets

public extension EngineConfiguration {
    /// Desktop default (macOS/iPad simulator) tuned for host-authority development sessions.
    static let defaultDesktop: EngineConfiguration = {
        var networking = NetworkConfiguration(
            authorityMode: .hostAuthority,
            autoConnect: false,
            supportsPeerToPeerFallback: true
        )
        networking.setEndpoint(
            NetworkEndpoint(host: "127.0.0.1", port: 9_000, transport: .udp),
            for: .commands
        )
        networking.setEndpoint(
            NetworkEndpoint(host: "127.0.0.1", port: 9_001, transport: .udp),
            for: .snapshots
        )
        networking.setEndpoint(
            NetworkEndpoint(host: "127.0.0.1", port: 9_002, transport: .udp),
            for: .timeSync
        )

        return EngineConfiguration(
            simulation: SimulationConfiguration(ticksPerSecond: 60, interpolationDelayTicks: 2),
            prediction: PredictionConfiguration(isPredictionEnabled: true, allowsStateReconciliation: true),
            networking: networking,
            renderer: RealityKitHookConfiguration(
                isRendererEnabled: true,
                automaticallyCreatesDefaultScene: true,
                interpolationDelayTicks: 2,
                callbackDispatch: .mainActor
            ),
            debug: DebugConfiguration(
                logVerbosity: .debug,
                enableDeterminismChecks: true,
                enableNetworkTracing: false,
                enableRuntimeMetrics: true
            )
        )
    }()

    /// Mobile/tablet default tuned for local single-player diagnostics.
    static let defaultDevice: EngineConfiguration = {
        EngineConfiguration(
            simulation: SimulationConfiguration(ticksPerSecond: 60, interpolationDelayTicks: 1),
            prediction: PredictionConfiguration(isPredictionEnabled: true, allowsStateReconciliation: false),
            networking: NetworkConfiguration(authorityMode: .singlePlayer, autoConnect: false),
            renderer: RealityKitHookConfiguration(
                isRendererEnabled: true,
                automaticallyCreatesDefaultScene: true,
                interpolationDelayTicks: 1,
                callbackDispatch: .mainActor
            ),
            debug: DebugConfiguration(
                logVerbosity: .info,
                enableDeterminismChecks: true,
                enableNetworkTracing: false,
                enableRuntimeMetrics: false
            )
        )
    }()

    /// Dedicated server default disables rendering and prediction while enabling more verbose logging.
    static let defaultDedicatedServer: EngineConfiguration = {
        var networking = NetworkConfiguration(
            authorityMode: .dedicatedServer,
            autoConnect: true,
            supportsPeerToPeerFallback: false,
            dedicatedServer: DedicatedServerOptions(
                regionHint: "iad",
                advertisesLobby: false,
                metricsEndpoint: URL(string: "https://metrics.numen.local/server")
            )
        )
        networking.setEndpoint(
            NetworkEndpoint(host: "0.0.0.0", port: 9_700, transport: .udp),
            for: .commands
        )
        networking.setEndpoint(
            NetworkEndpoint(host: "0.0.0.0", port: 9_701, transport: .udp),
            for: .snapshots
        )
        networking.setEndpoint(
            NetworkEndpoint(host: "0.0.0.0", port: 9_702, transport: .udp),
            for: .timeSync
        )
        networking.setEndpoint(
            NetworkEndpoint(host: "matchmaker.numen.local", port: 9_750, transport: .tcp, usesTLS: true, path: "/discover"),
            for: .discovery
        )

        return EngineConfiguration(
            simulation: SimulationConfiguration(ticksPerSecond: 30, interpolationDelayTicks: 0, maxStepBatchesPerFrame: 4, jitterBufferTicks: 6),
            prediction: PredictionConfiguration(isPredictionEnabled: false, allowsStateReconciliation: false, maxPredictionTicks: 0, reconciliationLookbackTicks: 0),
            networking: networking,
            renderer: RealityKitHookConfiguration(isRendererEnabled: false, automaticallyCreatesDefaultScene: false, interpolationDelayTicks: 0, callbackDispatch: .detached),
            debug: DebugConfiguration(
                logVerbosity: .info,
                enableDeterminismChecks: true,
                enableNetworkTracing: true,
                enableRuntimeMetrics: true
            )
        )
    }()
}
