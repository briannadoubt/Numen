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
        case snapshotEmitted(SnapshotDeltaGenerator.SnapshotEmission)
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
    private var loopState: RuntimeLoopState = RuntimeLoopState()
    private var loopTask: Task<Void, Never>?
    private let clock = ContinuousClock()
    private var playerRegistry: PlayerRegistry = PlayerRegistry()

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
        loopState = RuntimeLoopState()
        renderer.prepareForRun()
        transition(to: .running)
        emitRendererEndpointUpdate()
        startLoopTaskIfNeeded()
    }

    /// Pauses the runtime loop without tearing down subsystem state.
    public func pause() {
        guard state == .running else {
            emitError(.invalidTransition(from: state, to: .paused))
            return
        }
        loopState.lastFrameInstant = nil
        transition(to: .paused)
    }

    /// Resumes work after `pause()`.
    public func resume() {
        guard state == .paused else {
            emitError(.invalidTransition(from: state, to: .running))
            return
        }
        loopState.lastFrameInstant = nil
        transition(to: .running)
        startLoopTaskIfNeeded()
    }

    /// Stops the runtime loop and resets subsystem state so a subsequent `start()` boots cleanly.
    public func stop() {
        switch state {
        case .running, .paused:
            simulation.resetState()
            networking.refreshHandles()
            renderer.markStopped()
            loopState.lastFrameInstant = nil
            transition(to: .stopped)
            emitRendererEndpointUpdate()
            loopTask?.cancel()
            loopTask = nil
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

    /// Queues a raw Axis payload (or stub) to be consumed on the next runtime frame.
    public func enqueueInput(_ payload: PlayerCommandPayload) {
        simulation.inputBuffer.enqueue(payload)
    }

    /// Convenience wrapper for batching multiple payloads in a single hop.
    public func enqueueInputs(_ payloads: [PlayerCommandPayload]) {
        for payload in payloads {
            simulation.inputBuffer.enqueue(payload)
        }
    }

    /// Forces the next frame to emit a renderer snapshot even if the configured interval
    /// has not elapsed. Handy for instrumentation and debug overlays.
    public func requestRendererSnapshot(label: String? = nil) {
        simulation.snapshotGenerator.requestSnapshotNow(label: label)
    }

    /// Returns lightweight summaries of subsystem state for diagnostics dashboards or overlays.
    public func subsystemStatus() -> SubsystemStatus {
        SubsystemStatus(
            simulation: simulation.statusSnapshot(),
            networking: networking.statusSnapshot(),
            renderer: renderer.statusSnapshot()
        )
    }

    /// Returns the most recent runtime loop sample produced by either the live scheduler or the
    /// test helper `runTestFrames`. Useful for diagnostics overlays.
    public func latestLoopSample() -> RuntimeLoopSample? {
        loopState.latestSample
    }

    /// Advances the runtime loop deterministically for the provided number of frames. This helper
    /// is intended for tests and tooling; it bypasses wall-clock waiting while exercising the same
    /// scheduling path as the live loop.
    @discardableResult
    public func runTestFrames(
        _ frameCount: Int,
        delta: SimTime? = nil,
        applySleepStrategy: Bool = false
    ) async -> [RuntimeLoopSample] {
        guard frameCount > 0 else { return [] }
        var samples: [RuntimeLoopSample] = []
        samples.reserveCapacity(max(0, frameCount))
        for _ in 0..<frameCount {
            let frameDelta = delta ?? simulation.configuration.fixedTimeStep
            let sample = await performFrame(deltaTime: frameDelta, applySleepStrategy: applySleepStrategy)
            samples.append(sample)
        }
        return samples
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

    private func startLoopTaskIfNeeded() {
        guard loopTask == nil else { return }
        loopTask = Task { [weak self] in
            await self?.runLoop()
        }
    }

    private func runLoop() async {
        let targetDuration = simulation.configuration.fixedTimeStep.duration
        loopState.lastFrameInstant = clock.now

        while !Task.isCancelled {
            guard state == .running else {
                try? await Task.sleep(for: .milliseconds(2))
                continue
            }

            let frameStart = clock.now
            let deltaDuration: ContinuousClock.Duration
            if let last = loopState.lastFrameInstant {
                deltaDuration = frameStart - last
            } else {
                deltaDuration = targetDuration
            }

            loopState.lastFrameInstant = frameStart
            let deltaTime = deltaDuration.toSimTime()
            _ = await performFrame(deltaTime: deltaTime, applySleepStrategy: true)

            let nextDeadline = frameStart + targetDuration
            let now = clock.now
            if nextDeadline > now {
                let sleepDuration = nextDeadline - now
                try? await clock.sleep(until: now + sleepDuration, tolerance: .zero)
            }

            // Always yield once per iteration so actor-isolated callers (pause/stop/hooks) can run
            // even when frames overrun and skip the scheduled sleep.
            await Task.yield()
        }
    }

    @discardableResult
    private func performFrame(deltaTime: SimTime, applySleepStrategy: Bool) async -> RuntimeLoopSample {
        let frameIndex = loopState.nextFrameIndex()
        var phases: [RuntimeLoopSample.Phase] = [.pollInput]
        var warnings: [RuntimeLoopSample.Warning] = []
        var localWorld = simulation.world
        var localStepper = simulation.stepper

        // 1) Poll input
        let payloads = simulation.inputBuffer.drain()
        var commands: [PlayerCommand] = []
        commands.reserveCapacity(payloads.count)
        for payload in payloads {
            let playerID = playerRegistry.resolvePlayerID(for: payload.playerID)
            let command = payload.canonicalCommand(
                playerID: playerID,
                tick: localWorld.tick,
                issuedAt: localWorld.timestamp
            )
            commands.append(command)
        }

        // 2) Apply input to the current world tick before stepping.
        phases.append(.applyInput)
        if !commands.isEmpty {
            InputApplication.apply(commands, to: &localWorld)
        }

        // 3) Advance simulation using fixed-step controller.
        let stepResult = localStepper.step(worldState: &localWorld, deltaTime: deltaTime)
        if stepResult.wasClamped {
            warnings.append(.clampedTickBudget(processed: stepResult.processedTicks))
        }

        var lastTick: Tick?
        for event in stepResult.tickEvents {
            phases.append(.stepSimulation(tick: event.tick))
            networking.recordPump(for: event.tick)
            phases.append(.pumpNetwork(tick: event.tick))
            lastTick = event.tick
        }

        // 4) Notify renderer layer.
        phases.append(.dispatchRenderer(lastTick: lastTick))
        let rendererStateChanged = renderer.observeTick(lastTick)
        if rendererStateChanged {
            emitRendererEndpointUpdate()
        }

        if let emission = simulation.snapshotGenerator.update(world: localWorld) {
            hooks.onRendererEvent?(.snapshotEmitted(emission))
        }

        // Drift + sleep recommendations.
        let targetDelta = simulation.configuration.fixedTimeStep
        var overrunBy: SimTime?
        var suggestedSleep: SimTime?

        if deltaTime.rawValue > targetDelta.rawValue {
            overrunBy = SimTime(rawValue: deltaTime.rawValue &- targetDelta.rawValue)
            if let overrun = overrunBy {
                warnings.append(.overrun(by: overrun))
            }
        } else if targetDelta.rawValue > deltaTime.rawValue && applySleepStrategy {
            suggestedSleep = SimTime(rawValue: targetDelta.rawValue &- deltaTime.rawValue)
        }

        simulation.world = localWorld
        simulation.stepper = localStepper

        let sample = RuntimeLoopSample(
            frameIndex: frameIndex,
            hostDelta: deltaTime,
            targetDelta: targetDelta,
            processedTicks: stepResult.processedTicks,
            phases: phases,
            overrunBy: overrunBy,
            suggestedSleep: suggestedSleep,
            lagAfterFrame: localStepper.lag,
            warnings: warnings
        )

        loopState.latestSample = sample
        return sample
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
        self.snapshotGenerator = Self.makeSnapshotGenerator(for: configuration)
    }

    mutating func prepareForRun() {
        resetState()
    }

    mutating func resetState() {
        world = WorldState(parameters: WorldState.Parameters(simulation: configuration))
        inputBuffer = SimulationInputBuffer()
        stepper = FixedTimeStepStepper(configuration: configuration)
        snapshotGenerator = Self.makeSnapshotGenerator(for: configuration)
    }

    func statusSnapshot() -> NumenEngine.SubsystemStatus.Simulation {
        NumenEngine.SubsystemStatus.Simulation(
            tickRate: configuration.ticksPerSecond,
            interpolationDelayTicks: configuration.interpolationDelayTicks,
            currentTick: world.tick,
            lag: stepper.lag
        )
    }

    private static func makeSnapshotGenerator(for configuration: SimulationConfiguration) -> SnapshotDeltaGenerator {
        let intervalTicks = SnapshotDeltaGenerator.Tick.RawValue(
            max(1, UInt64(max(configuration.interpolationDelayTicks, 1)))
        )
        return SnapshotDeltaGenerator(
            configuration: .init(interval: .everyTicks(intervalTicks), emitsInitialSnapshot: true),
            hooks: .init()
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

    mutating func recordPump(for tick: Tick) {
        metrics.recordPump(tick: tick)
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

    struct Metrics {
        private(set) var totalPumps: UInt64 = 0
        private(set) var lastPumpTick: Tick?

        mutating func recordPump(tick: Tick) {
            totalPumps &+= 1
            lastPumpTick = tick
        }
    }

    private var metrics: Metrics = Metrics()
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

    @discardableResult
    mutating func observeTick(_ tick: Tick?) -> Bool {
        guard configuration.isRendererEnabled else { return false }
        guard tick != nil else { return false }
        let previous = endpoint.state
        endpoint = NumenEngine.RendererEndpointDescriptor(configuration: configuration, state: .attached)
        return previous != endpoint.state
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

private struct PlayerRegistry {
    private var mapping: [UUID: PlayerID] = [:]
    private var nextID: PlayerID = .zero

    mutating func resolvePlayerID(for uuid: UUID) -> PlayerID {
        if let existing = mapping[uuid] {
            return existing
        }
        let assigned = nextID
        mapping[uuid] = assigned
        nextID = assigned.next()
        return assigned
    }
}

// MARK: - Default presets

public extension EngineConfiguration {
    /// Local single-player preset that keeps everything on-device with networking disabled.
    /// Useful for deterministic regression testing and CLI samples.
    static let singlePlayer: EngineConfiguration = {
        EngineConfiguration(
            simulation: SimulationConfiguration(ticksPerSecond: 60, interpolationDelayTicks: 1, maxStepBatchesPerFrame: 2, jitterBufferTicks: 0),
            prediction: PredictionConfiguration(isPredictionEnabled: false, allowsStateReconciliation: false, maxPredictionTicks: 0, reconciliationLookbackTicks: 0),
            networking: NetworkConfiguration(
                authorityMode: .singlePlayer,
                commandEndpoint: nil,
                snapshotEndpoint: nil,
                timeSyncEndpoint: nil,
                discoveryEndpoint: nil,
                autoConnect: false,
                supportsPeerToPeerFallback: false,
                dedicatedServer: nil
            ),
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
                enableRuntimeMetrics: true
            )
        )
    }()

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
