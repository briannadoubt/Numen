import Foundation
import Logging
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
        public typealias ErrorCallback = @Sendable (RuntimeError) -> Void
        public typealias ReconciliationCallback = @Sendable (ReconciliationEvent) -> Void

        public var onStateChanged: LifecycleCallback?
        public var renderer: RendererCallbacks
        public var diagnostics: DiagnosticsCallbacks
        public var onError: ErrorCallback?
        public var onReconciliationEvent: ReconciliationCallback?
        public var onRendererEvent: RendererEventCallback?
        public var sessions: SessionHooks

        public init(
            onStateChanged: LifecycleCallback? = nil,
            renderer: RendererCallbacks = RendererCallbacks(),
            diagnostics: DiagnosticsCallbacks = DiagnosticsCallbacks(),
            onError: ErrorCallback? = nil,
            onReconciliationEvent: ReconciliationCallback? = nil,
            onRendererEvent: RendererEventCallback? = nil,
            sessions: SessionHooks = SessionHooks()
        ) {
            self.onStateChanged = onStateChanged
            self.renderer = renderer
            self.diagnostics = diagnostics
            self.onError = onError
            self.onReconciliationEvent = onReconciliationEvent
            self.onRendererEvent = onRendererEvent
            self.sessions = sessions
        }
    }

    public struct SessionHooks: Sendable {
        public typealias SessionEventHandler = @Sendable (PlayerSession) -> Void

        /// Callback that spawns an entity for a newly authenticated player.
        /// Return an EntityState to spawn, or nil to skip spawning.
        /// The returned entity will have its `controllingPlayer` set automatically.
        public typealias PlayerSpawnHandler = @Sendable (PlayerSession, SpawnContext) async -> EntityState?

        /// Callback that handles player disconnect cleanup.
        /// Return the EntityID to despawn, or nil to skip despawning.
        public typealias PlayerDespawnHandler = @Sendable (PlayerSession, DespawnContext) async -> EntityID?

        /// Context provided to spawn handlers.
        public struct SpawnContext: Sendable {
            /// The spawn point index (0-based, cycles through available spawn points)
            public let spawnIndex: Int
            /// Suggested spawn position based on spawn point configuration
            public let suggestedPosition: SimVec3
            /// Unique entity ID for the spawned entity
            public let entityID: EntityID

            public init(spawnIndex: Int, suggestedPosition: SimVec3, entityID: EntityID) {
                self.spawnIndex = spawnIndex
                self.suggestedPosition = suggestedPosition
                self.entityID = entityID
            }
        }

        /// Context provided to despawn handlers.
        public struct DespawnContext: Sendable {
            /// The entity currently controlled by this player, if any
            public let controlledEntityID: EntityID?

            public init(controlledEntityID: EntityID?) {
                self.controlledEntityID = controlledEntityID
            }
        }

        public var authenticator: any PlayerSessionAuthenticator
        public var onJoin: SessionEventHandler?
        public var onAuthenticated: SessionEventHandler?
        public var onDisconnect: SessionEventHandler?
        public var onTimeout: SessionEventHandler?

        /// Called when a player authenticates to spawn their entity.
        /// If set, the engine will call this and upsert the returned entity to the world.
        public var onPlayerSpawn: PlayerSpawnHandler?

        /// Called when a player disconnects to clean up their entity.
        /// If set and returns an EntityID, that entity will be removed from the world.
        public var onPlayerDespawn: PlayerDespawnHandler?

        public init(
            authenticator: any PlayerSessionAuthenticator = PassthroughSessionAuthenticator(),
            onJoin: SessionEventHandler? = nil,
            onAuthenticated: SessionEventHandler? = nil,
            onDisconnect: SessionEventHandler? = nil,
            onTimeout: SessionEventHandler? = nil,
            onPlayerSpawn: PlayerSpawnHandler? = nil,
            onPlayerDespawn: PlayerDespawnHandler? = nil
        ) {
            self.authenticator = authenticator
            self.onJoin = onJoin
            self.onAuthenticated = onAuthenticated
            self.onDisconnect = onDisconnect
            self.onTimeout = onTimeout
            self.onPlayerSpawn = onPlayerSpawn
            self.onPlayerDespawn = onPlayerDespawn
        }
    }

    public enum RendererEvent: Sendable, Equatable {
        case endpointUpdated(RendererEndpointDescriptor)
        case frame(RendererFrame)
    }

    public typealias RendererEventCallback = @Sendable (RendererEvent) -> Void

    public enum ReconciliationEvent: Sendable, Equatable {
        case baselineReset(peer: NetworkPeer, reason: DeltaBaselineTracker.DivergenceReason)
        case acknowledged(peer: NetworkPeer, tick: Tick)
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
            public struct Connection: Sendable, Equatable {
                public var role: NetworkConfiguration.EndpointRole
                public var remotePeer: NetworkPeer?
                public var playerID: PlayerID?
                public var state: NetworkConnectionState
                public var queuedCommands: Int
                public var lastAckedTick: Tick
                public var lastSnapshotTick: Tick?
                public var lastCommandSequence: UInt32?
                public var bytesSentThisTick: Int
                public var snapshotBudgetBytes: Int?
                public var lastCompressionRatio: Double?
                public var timeSyncOffsetMicros: Int64?
                public var timeSyncRTTMicros: UInt64?
                public var timeSyncDriftWarning: Bool
                public var diagnostics: NetworkConnectionDiagnostics?
            }

            public struct TimeSync: Sendable, Equatable {
                public var peer: NetworkPeer?
                public var offsetMicros: Int64?
                public var estimatedRTTMicros: UInt64?
                public var driftWarning: Bool
                public var lastAppliedAdjustmentMicros: Int64
                public var lastUpdatedAt: SimTime?
            }

            public struct Endpoint: Sendable, Equatable {
                public var role: NetworkConfiguration.EndpointRole
                public var endpoint: NetworkEndpoint?
            }

            public var authorityMode: EngineAuthorityMode
            public var autoConnect: Bool
            public var supportsPeerToPeerFallback: Bool
            public var endpoints: [Endpoint]
            public var connections: [Connection]
            public var timeSync: TimeSync?
            public var diagnosticAlerts: [NetworkDiagnosticsAlert]
        }

        public struct Renderer: Sendable, Equatable {
            public var isRendererEnabled: Bool
            public var callbackDispatch: RealityKitHookConfiguration.CallbackDispatch
            public var automaticallyCreatesDefaultScene: Bool
            public var hookIdentifier: String?
            public var despawnGraceTicks: UInt16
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
    private let timeSyncOrigin: ContinuousClock.Instant
    private var timeSyncElapsed: SimTime = .zero
    private var timeSynchronizer = TimeSynchronizer()
    private var playerRegistry: PlayerRegistry = PlayerRegistry()
    private var playerEntityMap: [PlayerID: EntityID] = [:]
    private var nextSpawnEntityID: EntityID = EntityID(rawValue: 10000)  // Start high to avoid DSL entity conflicts
    private var spawnPointIndex: Int = 0
    private var sessionManager: SessionManager
    private var logger: RuntimeLogger
    private var interpolationBuffer = TransformInterpolationBuffer()
    private var predictionReconciler: PredictionReconciler
    private var replayRecorder: ReplayRecorder?
    private var pendingRecordingTasks: [Task<Void, Never>] = []
    /// Events accumulated since the last renderer frame emission.
    private var pendingFrameEvents: [WorldState.PendingEvent] = []
    /// Tracks last tick each diagnostic alert type was logged to avoid per-frame spam
    private var lastAlertLogTick: [NetworkDiagnosticsAlertKey: Tick] = [:]

    public init(config: Config = .defaultDesktop, hooks: Hooks = Hooks()) {
        self.config = config
        self.hooks = hooks
        self.simulation = SimulationSubsystem(
            configuration: config.simulation,
            snapshotCadenceOverrideTicks: config.networking.snapshotBroadcast.cadenceOverrideTicks
        )
        self.networking = NetworkingSubsystem(configuration: config.networking)
        self.renderer = RendererSubsystem(configuration: config.renderer)
        self.logger = RuntimeLogger(configuration: config.debug)
        self.predictionReconciler = PredictionReconciler(configuration: config.prediction)
        self.sessionManager = SessionManager(
            configuration: config.networking.sessionRouting,
            authenticator: hooks.sessions.authenticator
        )
        self.timeSyncOrigin = clock.now
        self.replayRecorder = nil
    }

    /// Starts (or restarts) the runtime, rebuilding subsystem handles so subsequent cards can wire
    /// real tick scheduling, networking, and renderer callbacks.
    public func start() {
        guard state == .idle || state == .stopped else {
            emitError(.invalidTransition(from: state, to: .running))
            return
        }
        resetSessionManager()
        resetNetworkingState()
        playerRegistry = PlayerRegistry()
        playerEntityMap = [:]
        nextSpawnEntityID = EntityID(rawValue: 10000)
        spawnPointIndex = 0
        simulation.prepareForRun()
        interpolationBuffer.reset()
        predictionReconciler.reset()
        networking.refreshHandles()
        Task { await connectTransportsIfNeeded() }
        timeSyncElapsed = .zero
        timeSynchronizer.reset()
        timeSynchronizer.setElapsed(currentTimeSync())
        loopState = RuntimeLoopState()
        renderer.prepareForRun()

        if config.replay.isRecordingEnabled {
            replayRecorder = try? ReplayRecorder(
                configuration: config,
                storageURL: config.replay.storageURL,
                randomSeed: simulation.world.parameters.randomSeed
            )
        } else {
            replayRecorder = nil
        }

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
    /// For replay recording, use `stopAndAwaitRecordings()` to ensure all recordings are flushed.
    public func stop() {
        switch state {
        case .running, .paused:
            simulation.resetState()
            networking.refreshHandles()
            resetSessionManager()
            resetNetworkingState()
            playerRegistry = PlayerRegistry()
            renderer.markStopped()
            interpolationBuffer.reset()
            loopState.lastFrameInstant = nil
            transition(to: .stopped)
            emitRendererEndpointUpdate()
            loopTask?.cancel()
            loopTask = nil
            let recorderToClose = replayRecorder
            let tasksToAwait = pendingRecordingTasks
            replayRecorder = nil
            pendingRecordingTasks = []
            Task {
                // Await all pending recording tasks before finalizing the recorder
                for task in tasksToAwait {
                    _ = await task.value
                }
                _ = try? await recorderToClose?.finish()
            }
        case .stopped:
            return
        case .idle:
            emitError(.invalidTransition(from: state, to: .stopped))
        }
    }

    /// Stops the engine and waits for all pending replay recordings to complete.
    /// Use this instead of `stop()` when you need to ensure replay files are fully written.
    public func stopAndAwaitRecordings() async {
        guard state == .running || state == .paused else {
            stop()
            return
        }

        simulation.resetState()
        networking.refreshHandles()
        resetSessionManager()
        resetNetworkingState()
        playerRegistry = PlayerRegistry()
        renderer.markStopped()
        interpolationBuffer.reset()
        loopState.lastFrameInstant = nil
        transition(to: .stopped)
        emitRendererEndpointUpdate()
        loopTask?.cancel()
        loopTask = nil

        // Await all pending recording tasks before finalizing the recorder
        for task in pendingRecordingTasks {
            _ = await task.value
        }
        pendingRecordingTasks = []

        if let recorder = replayRecorder {
            _ = try? await recorder.finish()
        }
        replayRecorder = nil
    }

    /// Installs new hook callbacks. Optionally replays the current lifecycle + renderer state so
    /// tooling can update immediately after swapping delegates.
    public func updateHooks(_ newHooks: Hooks, replayCurrentState: Bool = false) {
        sessionManager.updateAuthenticator(newHooks.sessions.authenticator)
        hooks = newHooks
        guard replayCurrentState else { return }
        hooks.onStateChanged?(state, config)
        emitRendererEndpointUpdate()
    }

    /// Resolves (or allocates) the stable `PlayerID` associated with a given UUID.
    /// Useful for tooling and samples that need to seed world entities before any
    /// input has been enqueued for that player.
    public func playerID(for uuid: UUID) -> PlayerID {
        playerRegistry.resolvePlayerID(for: uuid)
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

    /// Test-only helper for mutating the simulation world directly.
    public func updateWorldForTesting(_ mutate: (inout WorldState) -> Void) {
        mutate(&simulation.world)
    }

    /// Test-only helper that queues an authoritative snapshot as if it were received from the network.
    public func injectAuthoritativeSnapshotForTesting(_ snapshot: WorldSnapshot, peerLabel: String = "test-peer") {
        networking.injectInboundSnapshot(snapshot, from: NetworkPeer(label: peerLabel))
    }

    /// Test-only helper exposing pending inbound command sequences for a peer.
    func pendingCommandSequences(for peerID: NetworkPeerID) -> [UInt32] {
        sessionManager.pendingSequences(for: peerID)
    }

    /// Registers a `NetworkTransport` that the runtime can use to exchange
    /// commands, snapshots, or time-sync packets depending on its assigned
    /// role. The engine installs its own event handler; callers should not
    /// override it after attachment.
    public func attachTransport(
        _ transport: NetworkTransport,
        role: NetworkConfiguration.EndpointRole,
        connectIfNeeded: Bool? = nil
    ) async {
        let transportID = ObjectIdentifier(transport)
        let localPlayerID = playerRegistry.resolvePlayerID(for: transport.configuration.localPeer.id.rawValue)
        networking.registerTransport(
            id: transportID,
            role: role,
            transport: transport,
            configuration: transport.configuration,
            localPlayer: localPlayerID
        )

        await transport.setEventHandler { [weak self] event in
            await self?.handleTransportEvent(event, transportID: transportID)
        }

        if let diagnosticsCapable = transport as? DiagnosticsCapableNetworkTransport {
            await diagnosticsCapable.setDiagnosticsHandler { [weak self] event in
                await self?.handleTransportDiagnosticsEvent(event, role: role, transportID)
            }
        }

        if connectIfNeeded ?? config.networking.autoConnect {
            await transport.connect()
            let state = await transport.currentState()
            networking.updateConnectionState(
                for: transportID,
                state: state,
                resolvePlayerID: { peer in
                    playerRegistry.resolvePlayerID(for: peer.id.rawValue)
                }
            )
        }
    }

    /// Connects registered transports, optionally limiting the scope to a single endpoint role.
    public func connectTransports(role: NetworkConfiguration.EndpointRole? = nil) async {
        for transport in networking.transports(for: role) {
            await transport.transport.connect()
        }
    }

    /// Disconnects transports without discarding their registrations so callers can reconnect
    /// later. Useful when peers churn or UI toggles networking state.
    public func disconnectTransports(
        role: NetworkConfiguration.EndpointRole? = nil,
        reason: NetworkTransportError? = nil
    ) async {
        for transport in networking.transports(for: role) {
            await transport.transport.disconnect(reason: reason)
        }
    }

    /// Forces the next frame to emit a renderer snapshot even if the configured interval
    /// has not elapsed. Handy for instrumentation and debug overlays.
    public func requestRendererSnapshot(label: String? = nil) {
        simulation.snapshotGenerator.requestSnapshotNow(label: label)
    }

    /// Returns lightweight summaries of subsystem state for diagnostics dashboards or overlays.
    public func subsystemStatus() -> SubsystemStatus {
        let syncStatus = timeSynchronizer.status(using: { id in networking.peer(for: id) })
        networking.recordTimeSyncStatus(syncStatus)

        var networkingStatus = networking.statusSnapshot()
        if let syncStatus {
            networkingStatus.timeSync = SubsystemStatus.Networking.TimeSync(
                peer: syncStatus.peer,
                offsetMicros: syncStatus.offsetMicros,
                estimatedRTTMicros: syncStatus.estimatedRTTMicros,
                driftWarning: syncStatus.driftWarning,
                lastAppliedAdjustmentMicros: syncStatus.lastAppliedAdjustmentMicros,
                lastUpdatedAt: syncStatus.lastUpdatedAt
            )

            networkingStatus.connections = networkingStatus.connections.map { connection in
                guard let peer = syncStatus.peer, connection.remotePeer == peer else { return connection }
                var updated = connection
                updated.timeSyncOffsetMicros = syncStatus.offsetMicros
                updated.timeSyncRTTMicros = syncStatus.estimatedRTTMicros
                updated.timeSyncDriftWarning = syncStatus.driftWarning
                return updated
            }
        }

        return SubsystemStatus(
            simulation: simulation.statusSnapshot(),
            networking: networkingStatus,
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
        renderer.normalizedEndpoint()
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
        logger.log(
            .lifecycle,
            level: .info,
            "state transitioned",
            metadata: [
                "state": .string("\(newState)"),
                "rendererEnabled": .string("\(config.renderer.isRendererEnabled)")
            ]
        )
    }

    private func emitRendererEndpointUpdate() {
        dispatchRendererCallbacks(descriptor: renderer.normalizedEndpoint())
    }

    private func emitError(_ error: RuntimeError) {
        logger.log(.lifecycle, level: .error, "runtime error: \(error)")
        hooks.onError?(error)
    }

    private func emitReconciliationEvent(_ event: ReconciliationEvent) {
        hooks.onReconciliationEvent?(event)
    }

    private func emitRendererFrame(_ frame: RendererFrame) {
        logger.log(
            .renderer,
            level: .debug,
            "emitted renderer frame",
            tick: frame.tick,
            metadata: [
                "reason": .string("\(frame.reason)"),
                "provenance": .string(frame.isAuthoritative ? "authoritative" : "predicted")
            ]
        )
        dispatchRendererCallbacks(frame: frame)
    }

    private func dispatchRendererCallbacks(
        descriptor: RendererEndpointDescriptor? = nil,
        frame: RendererFrame? = nil
    ) {
        let callbacks = hooks.renderer
        let legacy = hooks.onRendererEvent
        guard callbacks.hasHandlers || legacy != nil else { return }

        let event: RendererEvent?
        if let descriptor {
            event = .endpointUpdated(descriptor)
        } else if let frame {
            event = .frame(frame)
        } else {
            event = nil
        }

        let action: @Sendable () -> Void = {
            if let descriptor {
                callbacks.onEndpointChanged?(descriptor)
            }
            if let frame {
                callbacks.onFrame?(frame)
            }
            if let event, let legacy {
                legacy(event)
            }
        }

        dispatchRendererAction(action)
    }

    private func dispatchRendererAction(_ action: @Sendable @escaping () -> Void) {
        switch config.renderer.callbackDispatch {
        case .mainActor:
            Task { @MainActor in
                action()
            }
        case .detached:
            Task.detached(priority: .userInitiated) {
                action()
            }
        case .automatic:
            if config.renderer.automaticallyCreatesDefaultScene {
                Task { @MainActor in
                    action()
                }
            } else {
                Task.detached(priority: .userInitiated) {
                    action()
                }
            }
        }
    }

    private func resetSessionManager() {
        sessionManager = SessionManager(
            configuration: config.networking.sessionRouting,
            authenticator: hooks.sessions.authenticator
        )
    }

    private func resetNetworkingState() {
        networking.resetRuntimeState()
    }

    private func emitDiagnostics(loopSample: RuntimeLoopSample, lastTick: Tick?) {
        guard config.debug.enableRuntimeMetrics else { return }
        guard hooks.diagnostics.hasHandlers else { return }
        let snapshot = RuntimeDiagnosticsSnapshot(
            loopSample: loopSample,
            status: subsystemStatus(),
            lastTick: lastTick
        )

        // Rate-limit diagnostic alert logs to once per 60 ticks (~1 second at 60Hz)
        let alertCooldownTicks: UInt64 = 60
        let currentTick = lastTick ?? .zero
        for alert in snapshot.status.networking.diagnosticAlerts {
            let key = NetworkDiagnosticsAlertKey(alert: alert)
            if let lastLogged = lastAlertLogTick[key],
               currentTick.rawValue < lastLogged.rawValue &+ alertCooldownTicks {
                continue  // Skip this alert, still in cooldown
            }
            lastAlertLogTick[key] = currentTick
            logger.log(
                .diagnostics,
                level: .warning,
                "network diagnostics alert",
                metadata: [
                    "peer": .string(alert.peer?.label ?? "unknown"),
                    "role": .string(alert.role?.rawValue ?? "unknown"),
                    "reason": .string(String(describing: alert.reason))
                ]
            )
        }

        if config.debug.enableNetworkTracing,
           let connection = snapshot.status.networking.connections.first(where: { $0.diagnostics != nil }),
           let diagnostics = connection.diagnostics {
            let histogram = diagnostics.latencyHistogram.map { bin in
                let upper = bin.upperBoundMillis.isInfinite ? "inf" : String(format: "%.0f", bin.upperBoundMillis)
                return "<\(upper)ms:\(bin.count)>"
            }.joined(separator: ",")
            logger.log(
                .diagnostics,
                level: .info,
                "network latency histogram",
                metadata: [
                    "peer": .string(connection.remotePeer?.label ?? "unknown"),
                    "p95": .string(diagnostics.latencyP95Millis.map { String(format: "%.1f", $0) } ?? "n/a"),
                    "jitter": .string(diagnostics.jitterMillis.map { String(format: "%.1f", $0) } ?? "n/a"),
                    "loss": .string(String(format: "%.3f", diagnostics.packetLoss)),
                    "histogram": .string(histogram)
                ]
            )
        }

        dispatchDiagnostics(snapshot)
    }

    private func dispatchDiagnostics(_ snapshot: RuntimeDiagnosticsSnapshot) {
        guard let handler = hooks.diagnostics.onSnapshot else { return }
        Task.detached(priority: .utility) {
            handler(snapshot)
        }
    }

    private func handleSessionEvents(_ events: [SessionLifecycleEvent]) async {
        guard !events.isEmpty else { return }
        for event in events {
            switch event {
            case .joined(let session):
                hooks.sessions.onJoin?(session)
            case .authenticated(let session):
                hooks.sessions.onAuthenticated?(session)
                await handlePlayerSpawn(session: session)
            case .authenticationFailed(let session, let reason):
                await disconnectTransports(
                    for: session.peer.id,
                    reason: .authenticationFailed(description: reason)
                )
            case .timedOut(let session):
                hooks.sessions.onTimeout?(session)
                await handlePlayerDespawn(session: session)
                await disconnectTransports(
                    for: session.peer.id,
                    reason: .recoverable(description: "session timed out")
                )
            case .disconnected(let session):
                hooks.sessions.onDisconnect?(session)
                await handlePlayerDespawn(session: session)
            }
        }
    }

    /// Spawns a player entity when they authenticate.
    private func handlePlayerSpawn(session: PlayerSession) async {
        guard let spawnHandler = hooks.sessions.onPlayerSpawn,
              let playerID = session.playerID else { return }

        // Allocate entity ID
        let entityID = nextSpawnEntityID
        nextSpawnEntityID = nextSpawnEntityID.next()

        // Create spawn context with suggested position (can be overridden by handler)
        let spawnIndex = self.spawnPointIndex
        self.spawnPointIndex += 1

        // Default spawn positions in a circle pattern
        let angle = Float(spawnIndex) * (Float.pi * 2.0 / 8.0)
        let radius: Float = 3.0
        let suggestedPosition = SimVec3(
            x: cos(angle) * radius,
            y: 0.3,
            z: sin(angle) * radius
        )

        let context = SessionHooks.SpawnContext(
            spawnIndex: spawnIndex,
            suggestedPosition: suggestedPosition,
            entityID: entityID
        )

        // Call spawn handler
        guard var entityState = await spawnHandler(session, context) else { return }

        // Ensure entity ID and controlling player are set correctly
        entityState.id = entityID
        entityState.controllingPlayer = playerID

        // Add to world
        simulation.world.upsert(entity: WorldState.Entity(state: entityState))

        // Track player→entity mapping
        playerEntityMap[playerID] = entityID

        logger.session("Spawned entity \(entityID) for player \(playerID)")
    }

    /// Despawns a player entity when they disconnect or timeout.
    private func handlePlayerDespawn(session: PlayerSession) async {
        guard let playerID = session.playerID else { return }

        // Find entity controlled by this player
        let controlledEntityID = playerEntityMap[playerID]

        // Create despawn context
        let context = SessionHooks.DespawnContext(controlledEntityID: controlledEntityID)

        // Call despawn handler if set
        let entityToRemove: EntityID?
        if let despawnHandler = hooks.sessions.onPlayerDespawn {
            entityToRemove = await despawnHandler(session, context)
        } else {
            // Default: remove the controlled entity
            entityToRemove = controlledEntityID
        }

        // Remove entity from world
        if let entityID = entityToRemove {
            simulation.world.removeEntity(withID: entityID)
            logger.session("Despawned entity \(entityID) for player \(playerID)")
        }

        // Clean up mapping
        playerEntityMap.removeValue(forKey: playerID)
    }

    private func disconnectTransports(for peerID: NetworkPeerID, reason: NetworkTransportError?) async {
        // Use O(1) lookup instead of O(n) filter
        guard let transport = networking.commandTransport(for: peerID) else { return }
        await transport.transport.disconnect(reason: reason)
    }

    private func makeRendererFrame(from emission: SnapshotDeltaGenerator.SnapshotEmission) -> RendererFrame {
        let predictionWindow = config.prediction.isPredictionEnabled
            ? predictionWindow(for: emission.snapshot.tick)
            : nil
        let presentedSnapshot = predictionReconciler.blendedSnapshot(ifNeededFor: emission.snapshot) ?? emission.snapshot
        let provenance = predictionReconciler.provenance(
            for: emission.snapshot.tick,
            authorityMode: config.networking.authorityMode
        )
        let interpolationResult = interpolationBuffer.ingest(
            presentedSnapshot,
            fixedTimeStep: simulation.configuration.fixedTimeStep,
            delayTicks: config.renderer.interpolationDelayTicks
        )
        // Capture accumulated events and clear the buffer
        let events = pendingFrameEvents
        pendingFrameEvents.removeAll(keepingCapacity: true)

        return RendererFrame(
            snapshot: presentedSnapshot,
            delta: emission.delta,
            reason: emission.reason,
            metrics: emission.metrics,
            deltaMetrics: emission.deltaMetrics,
            predictionWindow: predictionWindow,
            provenance: provenance,
            interpolatedSnapshot: nil,  // No longer pre-encoded; use interpolatedEntities instead
            interpolation: interpolationResult.diagnostics,
            interpolatedTransforms: interpolationResult.interpolatedTransforms,
            interpolatedEntities: interpolationResult.interpolatedEntities,
            interpolationMeta: interpolationResult.interpolationMeta,
            events: events
        )
    }

    private func handleTransportEvent(_ event: NetworkTransportEvent, transportID: ObjectIdentifier) async {
        switch event {
        case .stateChanged(let state):
            let tracked = networking.transport(for: transportID)
            let previousPeerID = tracked?.remotePeer?.id
            let isCommandTransport = tracked?.role == .commands
            networking.updateConnectionState(
                for: transportID,
                state: state,
                resolvePlayerID: { peer in
                    playerRegistry.resolvePlayerID(for: peer.id.rawValue)
                }
            )
            if isCommandTransport, case .connected(let peer) = state {
                if let event = sessionManager.registerConnection(peer: peer, now: clock.now) {
                    await handleSessionEvents([event])
                }
            }

            if isCommandTransport, let peerID = previousPeerID {
                let sessionEvent: SessionLifecycleEvent?
                switch state {
                case .disconnecting(let reason), .disconnected(let reason):
                    let mappedReason: PlayerSession.DisconnectReason = reason.map { .transport($0) } ?? .remoteClosed
                    sessionEvent = sessionManager.recordDisconnect(peerID: peerID, reason: mappedReason, now: clock.now)
                default:
                    sessionEvent = nil
                }

                if let event = sessionEvent {
                    await handleSessionEvents([event])
                }
            }
            if let peerID = previousPeerID, tracked?.role == .timeSync {
                switch state {
                case .disconnecting, .disconnected:
                    timeSynchronizer.removePeer(peerID)
                default:
                    break
                }
            }
        case .packetReceived(let context):
            await handleInboundPacket(context, transportID: transportID)
        case .latencySample(let sample):
            networking.recordLatencySample(sample, transportID: transportID)
        }
    }

    private func handleTransportDiagnosticsEvent(
        _ event: TransportDiagnosticsEvent,
        role: NetworkConfiguration.EndpointRole,
        _ transportID: ObjectIdentifier
    ) async {
        networking.recordDiagnosticsEvent(event, role: role)
    }

    private func handleInboundPacket(_ context: NetworkPacketContext, transportID: ObjectIdentifier) async {
        do {
            let payload = try context.packet.decode()
            networking.applyAcknowledgement(payload.header, from: context.remotePeer)
            switch payload {
            case .commands(let packet):
                if networking.recordCommandReceipt(sequence: packet.header.sequenceNumber, from: context.remotePeer) {
                    let claimedUUID = packet.commands.first?.metadata.playerUUID ?? context.remotePeer.id.rawValue
                    let authOutcome = sessionManager.ensureAuthenticated(
                        peer: context.remotePeer,
                        claimedPlayerUUID: claimedUUID,
                        resolvePlayerID: { uuid in
                            playerRegistry.resolvePlayerID(for: uuid)
                        },
                        now: clock.now
                    )
                    await handleSessionEvents(authOutcome.events)

                    guard authOutcome.accepted else { break }
                    let canonicalUUID = authOutcome.canonicalPlayerUUID ?? claimedUUID
                    let translated = translateCommands(
                        packet,
                        from: context.remotePeer,
                        canonicalPlayerUUID: canonicalUUID
                    )
                    do {
                        _ = try translated.validate()
                    } catch {
                        logger.log(
                            .network,
                            level: .warning,
                            "dropping invalid command packet",
                            metadata: [
                                "peer": .string(context.remotePeer.label),
                                "error": .string("\(error)")
                            ]
                        )
                        break
                    }
                    let sessionEvents = sessionManager.enqueueCommands(
                        from: context.remotePeer,
                        sequence: packet.header.sequenceNumber,
                        acknowledgedSequence: packet.header.acknowledgedSequence,
                        acknowledgementMask: packet.header.acknowledgementMask,
                        commands: translated.commands,
                        now: clock.now
                    )
                    await handleSessionEvents(sessionEvents)
                }
            case .snapshots(let packet):
                networking.enqueueInbound(packet, from: context.remotePeer)
            case .deltas(let packet):
                networking.enqueueInbound(packet, from: context.remotePeer)
            case .timeSync(let packet):
                await handleTimeSyncPacket(packet, from: context.remotePeer, transportID: transportID)
            }

            networking.updateConnectionState(
                for: transportID,
                state: .connected(peer: context.remotePeer),
                resolvePlayerID: { peer in
                    playerRegistry.resolvePlayerID(for: peer.id.rawValue)
                }
            )
        } catch {
            logger.log(
                .network,
                level: .error,
                "failed to decode inbound packet",
                metadata: [
                    "channel": .string("\(context.packet.channel)"),
                    "peer": .string(context.remotePeer.label),
                    "error": .string("\(error)")
                ]
            )
        }
    }

    private func translateCommands(
        _ packet: CommandPacket,
        from peer: NetworkPeer,
        canonicalPlayerUUID: UUID? = nil
    ) -> CommandPacket {
        var translated = packet
        var translatedCommands: [PlayerCommand] = []
        translatedCommands.reserveCapacity(packet.commands.count)

        for command in packet.commands {
            let playerUUID = canonicalPlayerUUID ?? command.metadata.playerUUID ?? peer.id.rawValue
            let localPlayerID = playerRegistry.resolvePlayerID(for: playerUUID)
            var rewritten = command
            rewritten.playerID = localPlayerID
            translatedCommands.append(rewritten)
        }

        translated.commands = translatedCommands
        if let first = translatedCommands.first {
            translated.sender = first.playerID
        }
        return translated
    }

    private func connectTransportsIfNeeded() async {
        guard config.networking.autoConnect else { return }
        for transport in networking.allTransports() {
            guard !transport.state.isConnected else { continue }
            await transport.transport.connect()
        }
    }

    /// Returns the monotonic microsecond timestamp used by the time-sync layer.
    private func currentTimeSync() -> SimTime {
        let wallTime = (clock.now - timeSyncOrigin).toSimTime()
        return wallTime > timeSyncElapsed ? wallTime : timeSyncElapsed
    }

    private func applyTimeSyncAdjustment(_ delta: SimTime, adjustmentMicros: Int64) -> SimTime {
        let baseline = Int64(delta.rawValue)
        let adjusted = max(Int64(1), baseline - adjustmentMicros)
        return SimTime(rawValue: UInt64(adjusted))
    }

    private func handleTimeSyncPacket(
        _ packet: TimeSyncPacket,
        from peer: NetworkPeer,
        transportID: ObjectIdentifier
    ) async {
        do {
            _ = try packet.validate()
        } catch {
            logger.log(
                .network,
                level: .warning,
                "time sync packet failed validation",
                metadata: [
                    "peer": .string(peer.label),
                    "error": .string("\(error)")
                ]
            )
            return
        }

        timeSyncElapsed = currentTimeSync()
        timeSynchronizer.setElapsed(timeSyncElapsed)

        let isRequest = packet.latencySample.remoteReceivedAt == .zero
            && packet.latencySample.remoteSentAt == .zero

        if isRequest {
            guard let transport = networking.transport(for: transportID) else { return }
            let receiveTime = timeSyncElapsed
            let responseSample = timeSynchronizer.makeResponseSample(for: packet, receivedAt: receiveTime)
            let (ackSeq, ackMask) = networking.acknowledgementFieldsOrDefault(for: peer)
            let sequence = networking.nextSequence(for: transportID, channel: .timeSync)
            let response = TimeSyncPacket(
                sequenceNumber: sequence,
                tick: simulation.world.tick,
                requestID: packet.requestID,
                sender: networking.localAuthorityPlayerID ?? .zero,
                latencySample: responseSample,
                acknowledgedSequence: ackSeq,
                acknowledgementMask: ackMask
            )

            do {
                let networkPacket = try NetworkPacket(.timeSync(response))
                try await transport.transport.send(networkPacket)
            } catch {
                logger.log(
                    .network,
                    level: .warning,
                    "failed to send time sync response",
                    metadata: [
                        "peer": .string(peer.label),
                        "error": .string("\(error)")
                    ]
                )
            }
            return
        }

        let receiveTime = timeSyncElapsed

        if let estimate = timeSynchronizer.ingestResponse(
            from: peer.id,
            packet: packet,
            receivedAt: receiveTime
        ) {
            // Sanity check: reject extreme time adjustments (>10 seconds) to prevent corruption
            // from malformed packets or extreme network conditions
            let maxAdjustmentMicros: Double = 10_000_000 // 10 seconds
            let clampedOffset = min(max(estimate.offsetMicros, -maxAdjustmentMicros), maxAdjustmentMicros)
            let shifted = Int64(receiveTime.rawValue) + Int64(clampedOffset)
            timeSyncElapsed = SimTime(rawValue: UInt64(max(Int64(0), shifted)))
            timeSynchronizer.setElapsed(timeSyncElapsed)
            var enrichedSample = packet.latencySample
            enrichedSample.localReceivedAt = receiveTime
            networking.recordLatencySample(.init(peer: peer, sample: enrichedSample), transportID: transportID)

            let status = TimeSyncStatus(
                peer: peer,
                offsetMicros: Int64(estimate.offsetMicros.rounded()),
                estimatedRTTMicros: UInt64(estimate.rttMicros.rounded()),
                driftWarning: abs(estimate.offsetMicros) >= Double(timeSynchronizer.driftThreshold.rawValue),
                lastUpdatedAt: estimate.lastSampleAt,
                lastAppliedAdjustmentMicros: timeSynchronizer.lastAppliedAdjustmentMicros
            )
            timeSynchronizer.recordStatus(status)
        }
    }

    private func broadcastCommands(_ commands: [PlayerCommand], tick: Tick) async {
        guard config.networking.authorityMode != .singlePlayer else { return }
        let transports = networking.connectedTransports(for: .commands)
        guard !transports.isEmpty else {
            networking.recordCommandBacklog(commands.count)
            return
        }

        let grouped = Dictionary(grouping: commands, by: { $0.playerID })
        for transport in transports {
            for (playerID, batch) in grouped {
                guard let first = batch.first else { continue }
                let sequence = networking.nextSequence(for: transport.id, channel: .commands)
                let ackFields = transport.remotePeer.map { networking.acknowledgementFieldsOrDefault(for: $0) }
                let ackSequence = ackFields?.0 ?? networking.noAcknowledgementSequence
                let ackMask = ackFields?.1 ?? 0
                let packet = CommandPacket(
                    tick: first.tick,
                    sequenceNumber: sequence,
                    sender: playerID,
                    commands: batch,
                    predictionWindow: predictionWindow(for: tick),
                    acknowledgedSequence: ackSequence,
                    acknowledgementMask: ackMask
                )

                networking.updateTransport(transport.id) { tracked in
                    tracked.queuedCommands &+= batch.count
                }

                do {
                    let networkPacket = try NetworkPacket(.commands(packet))
                    networking.trackPendingCommandSend(
                        packet,
                        sequence: sequence,
                        tick: first.tick,
                        to: transport.remotePeer
                    )
                    try await transport.transport.send(networkPacket)
                    networking.recordCommandSend(for: transport.id, tick: first.tick, sentCount: batch.count)
                } catch {
                    networking.recordCommandBacklog(batch.count)
                }
            }
        }
    }

    private func broadcastSnapshotEmission(
        _ emission: SnapshotDeltaGenerator.SnapshotEmission,
        baselineTick: Tick? = nil
    ) async {
        guard config.networking.authorityMode != .singlePlayer else { return }
        let transports = networking.connectedTransports(for: .snapshots)
        guard !transports.isEmpty else { return }

        let policy = config.networking.snapshotBroadcast
        let simEntities: [EntityID: NumenSimulation.EntityState] = Dictionary(uniqueKeysWithValues: emission.snapshot.entities.map { entity in
            (entity.entity, NumenSimulation.EntityState(snapshotEntity: entity))
        })

        let changedEntities: [EntityID] = {
            if let delta = emission.delta {
                return delta.entityChanges.map { $0.entity }
            }
            return emission.snapshot.entities.map { $0.entity }
        }()

        var anchorPositions: [ObjectIdentifier: SimVec3] = [:]
        for transport in transports {
            guard let playerID = transport.remotePlayerID else { continue }
            if let anchor = simEntities.values.first(where: { $0.controllingPlayer == playerID }) {
                anchorPositions[transport.id] = anchor.transform.position
            }
        }

        let proximity: (NetworkingSubsystem.TrackedTransport) -> Float = { transport in
            guard policy.prioritizeByProximity, let anchor = anchorPositions[transport.id] else {
                return Float.greatestFiniteMagnitude
            }

            var nearest = Float.greatestFiniteMagnitude
            for entityID in changedEntities {
                guard let state = simEntities[entityID] else { continue }
                let distance = (state.transform.position - anchor).length
                if distance < nearest {
                    nearest = distance
                }
            }
            return nearest
        }

        let proximityDistances: [ObjectIdentifier: Float] = Dictionary(uniqueKeysWithValues: transports.map { transport in
            (transport.id, proximity(transport))
        })

        let prioritizedTransports: [NetworkingSubsystem.TrackedTransport]
        if policy.prioritizeByProximity {
            prioritizedTransports = transports.sorted { lhs, rhs in
                let lhsDistance = proximityDistances[lhs.id, default: Float.greatestFiniteMagnitude]
                let rhsDistance = proximityDistances[rhs.id, default: Float.greatestFiniteMagnitude]
                if lhsDistance == rhsDistance {
                    return lhs.id.hashValue < rhs.id.hashValue
                }
                return lhsDistance < rhsDistance
            }
        } else {
            prioritizedTransports = transports
        }

        for transport in prioritizedTransports {
            guard let peer = transport.remotePeer, let playerID = transport.remotePlayerID else { continue }
            let (ackSequence, ackMask) = networking.acknowledgementFieldsOrDefault(for: peer)

            let pending = networking.pendingSnapshot(for: transport.id)
            let active: NetworkingSubsystem.PendingSnapshot = pending
                ?? NetworkingSubsystem.PendingSnapshot(emission: emission, baselineTick: baselineTick)
            let isPending = pending != nil

            let distance = proximityDistances[transport.id, default: Float.greatestFiniteMagnitude]
            if !isPending,
               policy.lodFalloffDistance > 0,
               policy.farDistanceTickStride > 1,
               distance.isFinite,
               distance > policy.lodFalloffDistance {
                let stride = UInt64(policy.farDistanceTickStride)
                if stride > 1 && active.emission.snapshot.tick.rawValue % stride != 0 {
                    networking.stageSnapshot(active.emission, baselineTick: active.baselineTick, for: transport.id)
                    continue
                }
            }

            var usedDelta = false
            var fallbackDivergence: DeltaBaselineTracker.DivergenceReason? = nil

            if let delta = active.emission.delta, let baselineTick = active.baselineTick {
                switch networking.decision(for: playerID, baselineTick: baselineTick) {
                case .delta(let baseline):
                    let deltaMetrics = active.emission.deltaMetrics
                    let savings = 1.0 - (deltaMetrics?.compressionRatio ?? 1.0)
                    if savings >= policy.minimumCompressionSavingsRatio {
                        let sequence = networking.nextSequence(for: transport.id, channel: .deltas)
                        let packet = DeltaPacket(
                            delta: delta,
                            baselineTick: baseline.tick,
                            sequenceNumber: sequence,
                            acknowledgedSequence: ackSequence,
                            acknowledgementMask: ackMask,
                            predictionWindow: config.prediction.isPredictionEnabled ? predictionWindow(for: active.emission.snapshot.tick) : nil
                        )

                        do {
                            let networkPacket = try NetworkPacket(.deltas(packet))
                            guard networking.consumeSnapshotBudget(for: transport.id, packetBytes: networkPacket.byteCount) else {
                                networking.stageSnapshot(active.emission, baselineTick: baselineTick, for: transport.id)
                                continue
                            }

                            networking.updateTransport(transport.id) { tracked in
                                tracked.queuedCommands &+= 1
                            }

                            try await transport.transport.send(networkPacket)
                            networking.recordSnapshotSend(
                                for: transport.id,
                                tick: delta.tick,
                                divergence: nil,
                                byteCount: networkPacket.byteCount,
                                compressionRatio: deltaMetrics?.compressionRatio
                            )

                            let compressionMetrics = DeltaCompressionMetrics(
                                beforeBytes: deltaMetrics?.estimatedUncompressedBytes ?? deltaMetrics?.payloadBytes ?? networkPacket.byteCount,
                                afterBytes: networkPacket.byteCount
                            )
                            networking.recordCompression(compressionMetrics, for: playerID)
                            networking.acknowledgeDelta(delta, for: playerID)
                            emitReconciliationEvent(.acknowledged(peer: peer, tick: delta.tick))
                            usedDelta = true
                        } catch {
                            networking.markDivergence(.tickMismatch(expected: baseline.tick, actual: delta.tick), for: playerID)
                            logger.log(
                                .network,
                                level: .warning,
                                "failed to send delta packet",
                                tick: delta.tick,
                                metadata: [
                                    "peer": .string(peer.label),
                                    "reason": .string("\(error)"),
                                    "baseline": .string("\(baseline.tick.rawValue)")
                                ]
                            )
                        }
                    } else {
                        fallbackDivergence = nil
                    }
                case .needsBootstrap(let reason):
                    fallbackDivergence = reason
                }
            }

            if usedDelta {
                continue
            }

            let sequence = networking.nextSequence(for: transport.id, channel: .snapshots)
            let packet = SnapshotPacket(
                snapshot: active.emission.snapshot,
                sequenceNumber: sequence,
                authoritativePeer: networking.localAuthorityPlayerID ?? .zero,
                acknowledgedCommandTick: active.emission.snapshot.tick,
                acknowledgedSequence: ackSequence,
                acknowledgementMask: ackMask
            )

            do {
                let networkPacket = try NetworkPacket(.snapshots(packet))
                guard networking.consumeSnapshotBudget(for: transport.id, packetBytes: networkPacket.byteCount) else {
                    networking.stageSnapshot(active.emission, baselineTick: active.baselineTick, for: transport.id)
                    continue
                }

                networking.updateTransport(transport.id) { tracked in
                    tracked.queuedCommands &+= 1
                }

                try await transport.transport.send(networkPacket)
                networking.recordSnapshotSend(
                    for: transport.id,
                    tick: active.emission.snapshot.tick,
                    divergence: fallbackDivergence,
                    byteCount: networkPacket.byteCount,
                    compressionRatio: nil
                )
                networking.acknowledgeSnapshot(active.emission.snapshot, for: playerID)

                if let reason = fallbackDivergence ?? (active.baselineTick == nil ? .missingBaseline : nil) {
                    emitReconciliationEvent(.baselineReset(peer: peer, reason: reason))
                }
            } catch {
                logger.log(
                    .network,
                    level: .warning,
                    "failed to send snapshot",
                    tick: active.emission.snapshot.tick,
                    metadata: [
                        "peer": .string(peer.label),
                        "reason": .string("\(error)")
                    ]
                )
            }
        }
    }

    private func pumpTimeSyncPings(currentTick: Tick) async {
        guard config.networking.authorityMode != .singlePlayer else { return }
        let transports = networking.connectedTransports(for: .timeSync)
        guard !transports.isEmpty else { return }

        timeSynchronizer.setElapsed(currentTimeSync())

        for transport in transports {
            guard let peer = transport.remotePeer else { continue }
            guard timeSynchronizer.shouldSendPing(to: peer.id, role: transport.configuration.role) else { continue }

            let (ackSeq, ackMask) = networking.acknowledgementFieldsOrDefault(for: peer)
            let sequence = networking.nextSequence(for: transport.id, channel: .timeSync)
            let (requestID, sample) = timeSynchronizer.makePingSample(for: peer.id)
            let packet = TimeSyncPacket(
                sequenceNumber: sequence,
                tick: currentTick,
                requestID: requestID,
                sender: networking.localAuthorityPlayerID ?? .zero,
                latencySample: sample,
                acknowledgedSequence: ackSeq,
                acknowledgementMask: ackMask
            )

            do {
                let networkPacket = try NetworkPacket(.timeSync(packet))
                try await transport.transport.send(networkPacket)
            } catch {
                logger.log(
                    .network,
                    level: .warning,
                    "failed to send time sync ping",
                    metadata: [
                        "peer": .string(peer.label),
                        "error": .string("\(error)")
                    ]
                )
            }
        }
    }

    private func resendPendingCommands(at tick: Tick) async {
        let resends = networking.dequeueCommandResends(at: tick)
        guard !resends.isEmpty else { return }

        for resend in resends {
            do {
                try await resend.transport.send(resend.packet)
            } catch {
                logger.log(
                    .network,
                    level: .debug,
                    "failed to resend command packet",
                    tick: tick,
                    metadata: [
                        "peer": .string(resend.peer.label),
                        "reason": .string("\(error)")
                    ]
                )
            }
        }
    }

    private func predictionWindow(for tick: Tick) -> PredictionWindow {
        let horizon = max(UInt16(1), config.prediction.maxPredictionTicks == 0 ? 1 : config.prediction.maxPredictionTicks)
        let rollback = min(config.prediction.reconciliationLookbackTicks, horizon)
        return PredictionWindow(
            lastAuthoritativeTick: tick,
            predictedTick: tick,
            predictionHorizon: horizon,
            rollbackAllowance: rollback
        )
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
                // Sleep longer when not running to reduce CPU wake-ups
                // 16ms aligns with typical frame rates for efficient scheduling
                try? await Task.sleep(for: .milliseconds(16))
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
                // Use 1ms tolerance to allow timer coalescing for better power efficiency
                // Zero tolerance forces exact wake-ups which increases CPU/energy usage
                try? await clock.sleep(until: now + sleepDuration, tolerance: .milliseconds(1))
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

        let adjustmentMicros = timeSynchronizer.pacingAdjustment(
            fixedDelta: simulation.configuration.fixedTimeStep,
            isAuthoritativeHost: config.networking.authorityMode == .dedicatedServer
        )
        timeSynchronizer.recordAdjustment(adjustmentMicros)
        let adjustedDeltaTime = applyTimeSyncAdjustment(deltaTime, adjustmentMicros: adjustmentMicros)

        if let inbound = networking.dequeueLatestSnapshot() {
            let reconciliation = predictionReconciler.reconcile(
                with: inbound.snapshot,
                targetTick: localWorld.tick,
                parameters: localWorld.parameters
            )
            localWorld = reconciliation.world
            localStepper.resetLag()
            interpolationBuffer.reset()
        }

        // 1) Poll input
        let payloads = simulation.inputBuffer.drain()
        var localCommands: [PlayerCommand] = []
        localCommands.reserveCapacity(payloads.count)
        for payload in payloads {
            let playerID = playerRegistry.resolvePlayerID(for: payload.playerID)
            let command = payload.canonicalCommand(
                playerID: playerID,
                tick: localWorld.tick,
                issuedAt: localWorld.timestamp
            )
            localCommands.append(command)
        }

        let sessionDrained = sessionManager.drainCommands(upTo: localWorld.tick, now: clock.now)
        await handleSessionEvents(sessionDrained.events)
        let remoteCommands = sessionDrained.commands

        // Combine commands once to avoid repeated array allocations
        var allCommands: [PlayerCommand] = []
        allCommands.reserveCapacity(localCommands.count + remoteCommands.count)
        allCommands.append(contentsOf: localCommands)
        allCommands.append(contentsOf: remoteCommands)

        // Group commands by their intended tick so late-arriving inputs are replayed correctly
        // Pre-allocate to avoid dictionary growth during iteration
        var commandsByTick: [Tick: [PlayerCommand]] = [:]
        commandsByTick.reserveCapacity(min(allCommands.count, 16))  // Most frames span few ticks
        for command in allCommands {
            commandsByTick[command.tick, default: []].append(command)
        }

        await replayRecorder?.recordCommands(allCommands)

        for (tick, commands) in commandsByTick.sorted(by: { $0.key.rawValue < $1.key.rawValue }) {
            predictionReconciler.recordCommands(commands, for: tick)
        }

        if !localCommands.isEmpty {
            await broadcastCommands(localCommands, tick: localWorld.tick)
        }

        // 2) Apply input to the current world tick before stepping.
        phases.append(.applyInput)
        if !allCommands.isEmpty {
            InputApplication.apply(allCommands, to: &localWorld)
        }

        // 3) Advance simulation using fixed-step controller.
        if let estimate = timeSynchronizer.bestEstimate()?.1 {
            let rawCorrection = Int64(estimate.offsetMicros * 0.6)
            let limit = Int64(timeSynchronizer.maxPacingAdjustment.rawValue)
            let clamped = max(-limit, min(limit, rawCorrection))
            if clamped != 0 {
                let currentLag = Int64(localStepper.lag.rawValue)
                let updatedLag = max(Int64(0), currentLag + clamped)
                localStepper.resetLag(to: SimTime(rawValue: UInt64(updatedLag)))
            }
        }

        if timeSynchronizer.driftWarningMagnitude() != nil {
            let doubledBudget = min(Int(localStepper.configuration.maxStepBatchesPerFrame) * 2, 8)
            localStepper.configuration.maxStepBatchesPerFrame = UInt8(doubledBudget)
        }

        let stepResult = localStepper.step(worldState: &localWorld, deltaTime: adjustedDeltaTime)
        if stepResult.wasClamped {
            warnings.append(.clampedTickBudget(processed: stepResult.processedTicks))
        }

        // Drain simulation events and accumulate for the next renderer frame
        let drainedEvents = localWorld.drainPendingEvents()
        pendingFrameEvents.append(contentsOf: drainedEvents)

        var lastTick: Tick?
        for event in stepResult.tickEvents {
            phases.append(.stepSimulation(tick: event.tick))
            networking.recordPump(for: event.tick)
            await resendPendingCommands(at: event.tick)
            phases.append(.pumpNetwork(tick: event.tick))
            lastTick = event.tick
        }

        if timeSyncElapsed.rawValue < localWorld.timestamp.rawValue {
            timeSyncElapsed = localWorld.timestamp
        } else if timeSyncElapsed.rawValue > localWorld.timestamp.rawValue {
            let lagDelta = timeSyncElapsed.rawValue &- localWorld.timestamp.rawValue
            localStepper.resetLag(to: SimTime(rawValue: lagDelta))
        }
        timeSynchronizer.setElapsed(timeSyncElapsed)

        // 4) Notify renderer layer.
        phases.append(.dispatchRenderer(lastTick: lastTick))
        let rendererStateChanged = renderer.observeTick(lastTick)
        if rendererStateChanged {
            emitRendererEndpointUpdate()
        }

        if let emission = simulation.snapshotGenerator.update(world: localWorld) {
            emitRendererFrame(makeRendererFrame(from: emission))
            let baselineTick = simulation.snapshotGenerator.lastDeltaEmission?.baselineTick
            await broadcastSnapshotEmission(emission, baselineTick: baselineTick)
            // Fire-and-forget replay recording to avoid blocking the game loop.
            // The actor serializes calls so ordering is preserved.
            // We track tasks so stop() can await them before finalizing the recorder.
            if let recorder = replayRecorder {
                let task = Task.detached(priority: .utility) {
                    await recorder.recordSnapshot(emission)
                }
                pendingRecordingTasks.append(task)
                // Prune completed tasks periodically to avoid unbounded growth
                if pendingRecordingTasks.count > 100 {
                    pendingRecordingTasks.removeAll { $0.isCancelled }
                }
            }
        }

        await pumpTimeSyncPings(currentTick: localWorld.tick)

        if let drift = timeSynchronizer.driftWarningMagnitude() {
            warnings.append(.clockDrift(by: drift))
        }

        // Drift + sleep recommendations.
        let targetDelta = simulation.configuration.fixedTimeStep
        var overrunBy: SimTime?
        var suggestedSleep: SimTime?

        if adjustedDeltaTime.rawValue > targetDelta.rawValue {
            let overrun = SimTime(rawValue: adjustedDeltaTime.rawValue &- targetDelta.rawValue)
            overrunBy = overrun
            // Only warn if overrun exceeds half a tick (significant jitter, not normal variance)
            if overrun.rawValue > targetDelta.rawValue / 2 {
                warnings.append(.overrun(by: overrun))
            }
        } else if targetDelta.rawValue > adjustedDeltaTime.rawValue && applySleepStrategy {
            suggestedSleep = SimTime(rawValue: targetDelta.rawValue &- adjustedDeltaTime.rawValue)
        }

        simulation.world = localWorld
        simulation.stepper = localStepper
        predictionReconciler.recordPredictedSnapshot(localWorld.makeSnapshot())
        if config.networking.authorityMode == .singlePlayer || config.networking.authorityMode == .dedicatedServer {
            predictionReconciler.markAuthoritativeProgress(upTo: localWorld.tick)
        }

        let sample = RuntimeLoopSample(
            frameIndex: frameIndex,
            hostDelta: adjustedDeltaTime,
            targetDelta: targetDelta,
            processedTicks: stepResult.processedTicks,
            phases: phases,
            overrunBy: overrunBy,
            suggestedSleep: suggestedSleep,
            lagAfterFrame: localStepper.lag,
            warnings: warnings
        )

        loopState.latestSample = sample
        if !warnings.isEmpty {
            logger.log(
                .simulation,
                level: .warning,
                "frame emitted warnings",
                tick: lastTick,
                metadata: [
                    "frameIndex": .string("\(frameIndex)"),
                    "warnings": .array(warnings.map { .string("\($0)") })
                ]
            )
        }
        emitDiagnostics(loopSample: sample, lastTick: lastTick)
        return sample
    }
}

private struct SimulationSubsystem {
    var configuration: SimulationConfiguration
    var snapshotCadenceOverrideTicks: UInt32?
    var world: WorldState
    var inputBuffer: SimulationInputBuffer
    var stepper: FixedTimeStepStepper
    var snapshotGenerator: SnapshotDeltaGenerator

    init(configuration: SimulationConfiguration, snapshotCadenceOverrideTicks: UInt32?) {
        self.configuration = configuration
        self.snapshotCadenceOverrideTicks = snapshotCadenceOverrideTicks
        self.world = WorldState(parameters: WorldState.Parameters(simulation: configuration))
        self.inputBuffer = SimulationInputBuffer()
        self.stepper = FixedTimeStepStepper(configuration: configuration)
        self.snapshotGenerator = Self.makeSnapshotGenerator(
            for: configuration,
            cadenceOverrideTicks: snapshotCadenceOverrideTicks
        )
    }

    mutating func prepareForRun() {
        resetState()
    }

    mutating func resetState() {
        world = WorldState(parameters: WorldState.Parameters(simulation: configuration))
        inputBuffer = SimulationInputBuffer()
        stepper = FixedTimeStepStepper(configuration: configuration)
        snapshotGenerator = Self.makeSnapshotGenerator(
            for: configuration,
            cadenceOverrideTicks: snapshotCadenceOverrideTicks
        )
    }

    func statusSnapshot() -> NumenEngine.SubsystemStatus.Simulation {
        NumenEngine.SubsystemStatus.Simulation(
            tickRate: configuration.ticksPerSecond,
            interpolationDelayTicks: configuration.interpolationDelayTicks,
            currentTick: world.tick,
            lag: stepper.lag
        )
    }

    private static func makeSnapshotGenerator(
        for configuration: SimulationConfiguration,
        cadenceOverrideTicks: UInt32?
    ) -> SnapshotDeltaGenerator {
        let interval: SnapshotDeltaGenerator.Configuration.Interval
        if let cadenceOverrideTicks {
            if cadenceOverrideTicks == 0 {
                interval = .disabled
            } else {
                interval = .everyTicks(SnapshotDeltaGenerator.Tick.RawValue(cadenceOverrideTicks))
            }
        } else {
            let intervalTicks = SnapshotDeltaGenerator.Tick.RawValue(
                max(1, UInt64(max(configuration.interpolationDelayTicks, 1)))
            )
            interval = .everyTicks(intervalTicks)
        }
        return SnapshotDeltaGenerator(
            configuration: .init(interval: interval, emitsInitialSnapshot: true),
            hooks: .init()
        )
    }
}

    private struct NetworkingSubsystem {
        var configuration: NetworkConfiguration
        private var handles: [NetworkConfiguration.EndpointRole: NetworkEndpoint?]
        private var transports: [ObjectIdentifier: TrackedTransport]
        /// O(1) lookup: peer ID → transport ID (for command transports)
        private var peerToTransport: [NetworkPeerID: ObjectIdentifier] = [:]
        /// O(1) lookup: player ID → transport IDs
        private var playerToTransports: [PlayerID: Set<ObjectIdentifier>] = [:]
        private var peerDirectory: [PlayerID: NetworkPeer]
        private var baselineTracker: DeltaBaselineTracker
        private var inboundCommands: [PlayerCommand]
        private var inboundCommandAcks: [NetworkPeerID: AcknowledgementTracker]
        private var pendingCommandResends: [NetworkPeerID: [UInt32: PendingCommand]]
        private var inboundSnapshots: [InboundSnapshot]
        private var authoritativeSnapshots: [NetworkPeerID: WorldSnapshot]
        private var latestLatencySample: NetworkLatencyEvent?
        private var pendingCommandBacklog: Int
        private var pendingSnapshots: [ObjectIdentifier: PendingSnapshot]
        var localAuthorityPlayerID: PlayerID?
        private var diagnosticsTracker: NetworkDiagnosticsTracker
        private let resendBaseIntervalTicks: UInt16 = 2
        private let maxResendBackoffExponent: Int = 5
        let noAcknowledgementSequence: UInt32 = .max

    init(configuration: NetworkConfiguration) {
        self.configuration = configuration
        self.handles = Self.makeHandleSnapshot(configuration: configuration)
        self.transports = [:]
        self.peerToTransport = [:]
        self.playerToTransports = [:]
        self.peerDirectory = [:]
        self.baselineTracker = DeltaBaselineTracker()
        self.inboundCommands = []
        self.inboundCommandAcks = [:]
        self.pendingCommandResends = [:]
        self.inboundSnapshots = []
        self.authoritativeSnapshots = [:]
        self.latestLatencySample = nil
        self.pendingCommandBacklog = 0
        self.pendingSnapshots = [:]
        self.localAuthorityPlayerID = nil
        self.diagnosticsTracker = NetworkDiagnosticsTracker(configuration: configuration.diagnostics)
    }

    mutating func refreshHandles() {
        handles = Self.makeHandleSnapshot(configuration: configuration)
        diagnosticsTracker.reset()
    }

    mutating func resetRuntimeState() {
        let preservedLocalAuthority = localAuthorityPlayerID
        peerDirectory.removeAll()
        peerToTransport.removeAll()
        playerToTransports.removeAll()
        baselineTracker = DeltaBaselineTracker()
        inboundCommands.removeAll()
        inboundCommandAcks.removeAll()
        pendingCommandResends.removeAll()
        inboundSnapshots.removeAll()
        authoritativeSnapshots.removeAll()
        latestLatencySample = nil
        pendingCommandBacklog = 0
        pendingSnapshots.removeAll()
        diagnosticsTracker.reset()
        localAuthorityPlayerID = preservedLocalAuthority

        for id in transports.keys {
            updateTransport(id) { transport in
                transport.state = .idle
                transport.remotePeer = nil
                transport.remotePlayerID = nil
                transport.commandSequence = 0
                transport.snapshotSequence = 0
                transport.queuedCommands = 0
                transport.lastAckedTick = .zero
                transport.lastSnapshotTick = nil
                transport.lastDivergence = nil
                transport.bytesSentThisTick = 0
                transport.lastSnapshotBytes = nil
                transport.lastCompressionRatio = nil
            }
        }
    }

    mutating func registerTransport(
        id: ObjectIdentifier,
        role: NetworkConfiguration.EndpointRole,
        transport: NetworkTransport,
        configuration: NetworkTransportConfiguration,
        localPlayer: PlayerID
    ) {
        transports[id] = TrackedTransport(
            id: id,
            role: role,
            transport: transport,
            configuration: configuration
        )
        if localAuthorityPlayerID == nil {
            localAuthorityPlayerID = localPlayer
        }
    }

    mutating func updateConnectionState(
        for transportID: ObjectIdentifier,
        state: NetworkConnectionState,
        resolvePlayerID: (NetworkPeer) -> PlayerID
    ) {
        guard var tracked = transports[transportID] else { return }
        let previousPlayerID = tracked.remotePlayerID
        tracked.state = state
        switch state {
        case .connected(let peer):
            let playerID = resolvePlayerID(peer)
            tracked.remotePeer = peer
            tracked.remotePlayerID = playerID
            peerDirectory[playerID] = peer
            // Maintain O(1) lookup indices
            if tracked.role == .commands {
                peerToTransport[peer.id] = transportID
            }
            playerToTransports[playerID, default: []].insert(transportID)
        case .disconnecting, .disconnected:
            let previousPeer = tracked.remotePeer
            tracked.remotePeer = nil
            tracked.remotePlayerID = nil
            if let peer = previousPeer {
                inboundCommandAcks[peer.id] = nil
                pendingCommandResends[peer.id] = nil
                diagnosticsTracker.remove(peer.id)
                // Clean up O(1) lookup indices
                peerToTransport.removeValue(forKey: peer.id)
            }
            if let playerID = previousPlayerID {
                playerToTransports[playerID]?.remove(transportID)
                if playerToTransports[playerID]?.isEmpty == true {
                    playerToTransports.removeValue(forKey: playerID)
                }
            }
        default:
            break
        }
        transports[transportID] = tracked
    }

    mutating func recordCommandBacklog(_ count: Int) {
        pendingCommandBacklog &+= count
    }

    mutating func recordCommandSend(
        for transportID: ObjectIdentifier,
        tick: Tick,
        sentCount: Int
    ) {
        if pendingCommandBacklog > 0 {
            pendingCommandBacklog = max(0, pendingCommandBacklog - sentCount)
        }
        updateTransport(transportID) { transport in
            transport.queuedCommands = max(0, transport.queuedCommands - sentCount)
            transport.lastAckedTick = max(transport.lastAckedTick, tick)
        }
    }

    mutating func recordSnapshotSend(
        for transportID: ObjectIdentifier,
        tick: Tick,
        divergence: DeltaBaselineTracker.DivergenceReason?,
        byteCount: Int,
        compressionRatio: Double?
    ) {
        updateTransport(transportID) { transport in
            transport.queuedCommands = max(0, transport.queuedCommands - 1)
            transport.lastSnapshotTick = tick
            transport.lastSnapshotBytes = byteCount
            if let ratio = compressionRatio {
                transport.lastCompressionRatio = ratio
            }
            if let divergence { transport.lastDivergence = divergence }
        }
    }

    mutating func acknowledgeSnapshot(_ snapshot: WorldSnapshot, for playerID: PlayerID) {
        baselineTracker.acknowledgeSnapshot(snapshot, for: playerID)
    }

    mutating func acknowledgeDelta(_ delta: DeltaUpdate, for playerID: PlayerID) {
        try? baselineTracker.acknowledgeDelta(delta, for: playerID)
    }

    mutating func recordPump(for tick: Tick) {
        let isNewTick = metrics.recordPump(tick: tick)
        if isNewTick {
            resetTickBudgets()
        }
    }

    mutating func markDivergence(_ reason: DeltaBaselineTracker.DivergenceReason, for playerID: PlayerID) {
        baselineTracker.markDivergence(for: playerID)
        updateTransport(for: playerID) { transport in
            transport.lastDivergence = reason
        }
    }

    mutating func recordCompression(_ metrics: DeltaCompressionMetrics, for playerID: PlayerID) {
        baselineTracker.recordCompressionMetrics(metrics, for: playerID)
        updateTransport(for: playerID) { transport in
            transport.lastCompressionRatio = metrics.reductionRatio
            transport.lastSnapshotBytes = metrics.afterBytes
        }
    }

    mutating func stageSnapshot(
        _ emission: SnapshotDeltaGenerator.SnapshotEmission,
        baselineTick: Tick?,
        for transportID: ObjectIdentifier
    ) {
        pendingSnapshots[transportID] = PendingSnapshot(emission: emission, baselineTick: baselineTick)
    }

    mutating func pendingSnapshot(for transportID: ObjectIdentifier) -> PendingSnapshot? {
        pendingSnapshots.removeValue(forKey: transportID)
    }

    mutating func decision(for playerID: PlayerID, baselineTick: Tick) -> DeltaBaselineTracker.Decision {
        baselineTracker.decision(for: playerID, expectingBaselineTick: baselineTick)
    }

    mutating func recordCommandReceipt(sequence: UInt32, from peer: NetworkPeer) -> Bool {
        var tracker = inboundCommandAcks[peer.id] ?? AcknowledgementTracker()
        let isNew = tracker.record(sequence)
        inboundCommandAcks[peer.id] = tracker
        return isNew
    }

    func acknowledgementFields(for peer: NetworkPeer) -> (UInt32, UInt32)? {
        inboundCommandAcks[peer.id]?.fields()
    }

    func acknowledgementFieldsOrDefault(for peer: NetworkPeer) -> (UInt32, UInt32) {
        acknowledgementFields(for: peer) ?? (noAcknowledgementSequence, 0)
    }

    mutating func trackPendingCommandSend(
        _ packet: CommandPacket,
        sequence: UInt32,
        tick: Tick,
        to peer: NetworkPeer?
    ) {
        guard let peer else { return }
        var peerQueue = pendingCommandResends[peer.id] ?? [:]
        peerQueue[sequence] = PendingCommand(packet: packet, lastSentTick: tick, retryCount: 0)
        pendingCommandResends[peer.id] = peerQueue
    }

    mutating func applyAcknowledgement(_ header: PacketHeader, from peer: NetworkPeer) {
        guard pendingCommandResends[peer.id] != nil, !pendingCommandResends[peer.id]!.isEmpty else { return }
        let acknowledgedSequence = header.acknowledgedSequence
        let mask = header.acknowledgementMask

        // Use in-place removal to avoid creating a new dictionary each call
        for sequence in pendingCommandResends[peer.id]!.keys {
            let shouldRemove: Bool
            if Self.sequenceIsAcknowledged(sequence, by: acknowledgedSequence, mask: mask) {
                shouldRemove = true
            } else {
                // Drop stale entries that are now outside the acknowledgement window; they can no longer be
                // observed by the peer once the acknowledgement sequence has advanced beyond the tracked mask.
                let backward = acknowledgedSequence &- sequence
                shouldRemove = backward >= 32 && backward < 0x8000_0000
            }
            if shouldRemove {
                pendingCommandResends[peer.id]!.removeValue(forKey: sequence)
            }
        }
    }

    mutating func dequeueCommandResends(at tick: Tick) -> [CommandResend] {
        guard !pendingCommandResends.isEmpty else { return [] }
        var resends: [CommandResend] = []

        for (peerID, queue) in pendingCommandResends {
            guard let transport = commandTransport(for: peerID) else { continue }
            var updatedQueue = queue

            for (sequence, pending) in queue {
                let exponent = min(pending.retryCount, maxResendBackoffExponent)
                let interval = UInt64(resendBaseIntervalTicks) << exponent
                let nextAllowed = pending.lastSentTick.rawValue &+ interval
                guard tick.rawValue >= nextAllowed else { continue }

                updatedQueue[sequence]?.lastSentTick = tick
                updatedQueue[sequence]?.retryCount = min(pending.retryCount + 1, maxResendBackoffExponent)
                guard let peer = transport.remotePeer else { continue }
                let (ackSeq, ackMask) = acknowledgementFieldsOrDefault(for: peer)
                var refreshed = pending.packet
                refreshed.header.acknowledgedSequence = ackSeq
                refreshed.header.acknowledgementMask = ackMask
                if let encoded = try? NetworkPacket(.commands(refreshed)) {
                    resends.append(CommandResend(transport: transport.transport, peer: peer, packet: encoded))
                }
            }

            pendingCommandResends[peerID] = updatedQueue
        }

        return resends
    }

    func commandTransport(for peerID: NetworkPeerID) -> TrackedTransport? {
        // O(1) lookup using index instead of O(n) linear scan
        guard let transportID = peerToTransport[peerID],
              let tracked = transports[transportID],
              tracked.state.isConnected else {
            return nil
        }
        return tracked
    }

    func commandTransport(for peer: NetworkPeer) -> TrackedTransport? {
        commandTransport(for: peer.id)
    }

    private static func sequenceIsAcknowledged(_ sequence: UInt32, by acknowledged: UInt32, mask: UInt32) -> Bool {
        if sequence == acknowledged { return true }

        // distance from sequence back to acknowledged (mod 2^32)
        let backward = acknowledged &- sequence
        if backward > 0 && backward < 0x8000_0000 {
            // sequence is within previous window
            guard backward <= 32 else { return false }
            return (mask & (UInt32(1) << (backward &- 1))) != 0
        }

        return false
    }

    mutating func enqueueInbound(_ packet: CommandPacket, from peer: NetworkPeer) {
        do {
            _ = try packet.validate()
        } catch {
            return
        }
        inboundCommands.append(contentsOf: packet.commands)
    }

    mutating func enqueueInbound(_ packet: SnapshotPacket, from peer: NetworkPeer) {
        do {
            _ = try packet.validate()
        } catch {
            return
        }
        inboundSnapshots.append(InboundSnapshot(snapshot: packet.snapshot, peer: peer))
        authoritativeSnapshots[peer.id] = packet.snapshot
    }

    mutating func enqueueInbound(_ packet: DeltaPacket, from peer: NetworkPeer) {
        do {
            _ = try packet.validate()
        } catch {
            return
        }

        guard var baseline = authoritativeSnapshots[peer.id], baseline.tick == packet.baselineTick else {
            return
        }

        baseline.apply(packet.delta)
        authoritativeSnapshots[peer.id] = baseline
        inboundSnapshots.append(InboundSnapshot(snapshot: baseline, peer: peer))
    }

    mutating func injectInboundSnapshot(_ snapshot: WorldSnapshot, from peer: NetworkPeer) {
        inboundSnapshots.append(InboundSnapshot(snapshot: snapshot, peer: peer))
        authoritativeSnapshots[peer.id] = snapshot
    }

    mutating func drainInboundCommands(upTo tick: Tick) -> [PlayerCommand] {
        guard !inboundCommands.isEmpty else { return [] }
        var drained: [PlayerCommand] = []
        inboundCommands.removeAll { command in
            guard command.tick <= tick else { return false }
            drained.append(command)
            return true
        }
        return drained
    }

    mutating func dequeueLatestSnapshot() -> InboundSnapshot? {
        guard let latest = inboundSnapshots.max(by: { $0.snapshot.tick.rawValue < $1.snapshot.tick.rawValue }) else {
            return nil
        }
        inboundSnapshots.removeAll()
        return latest
    }

    mutating func recordLatencySample(_ event: NetworkLatencyEvent, transportID: ObjectIdentifier) {
        latestLatencySample = event
        guard let tracked = transports[transportID] else { return }
        diagnosticsTracker.recordLatencySample(event, role: tracked.role)
    }

    mutating func recordDiagnosticsEvent(_ event: TransportDiagnosticsEvent, role: NetworkConfiguration.EndpointRole) {
        diagnosticsTracker.record(event, role: role)
    }

    mutating func recordTimeSyncStatus(_ status: TimeSyncStatus?) {
        diagnosticsTracker.recordDrift(status)
    }

    func diagnosticsSnapshot() -> NetworkDiagnosticsSnapshot {
        diagnosticsTracker.snapshot()
    }

    var snapshotPolicy: NetworkConfiguration.SnapshotBroadcastConfiguration {
        configuration.snapshotBroadcast
    }

    mutating func consumeSnapshotBudget(for transportID: ObjectIdentifier, packetBytes: Int) -> Bool {
        var allowed = true
        let budget = configuration.snapshotBroadcast.maxBytesPerTick
        updateTransport(transportID) { transport in
            if budget == Int.max {
                transport.bytesSentThisTick &+= packetBytes
                return
            }

            if transport.bytesSentThisTick == 0 {
                transport.bytesSentThisTick &+= packetBytes
                return
            }

            if transport.bytesSentThisTick + packetBytes <= budget {
                transport.bytesSentThisTick &+= packetBytes
            } else {
                allowed = false
            }
        }
        return allowed
    }

    func peer(for playerID: PlayerID) -> NetworkPeer? {
        peerDirectory[playerID]
    }

    func peer(for peerID: NetworkPeerID) -> NetworkPeer? {
        // O(1) lookup using index instead of O(n) linear scan
        guard let transportID = peerToTransport[peerID],
              let tracked = transports[transportID] else {
            return nil
        }
        return tracked.remotePeer
    }

    func connectedTransports(for role: NetworkConfiguration.EndpointRole) -> [TrackedTransport] {
        transports.values.filter { tracked in
            tracked.role == role && tracked.state.isConnected
        }
    }

    func transports(for role: NetworkConfiguration.EndpointRole? = nil) -> [TrackedTransport] {
        guard let role else { return Array(transports.values) }
        return transports.values.filter { $0.role == role }
    }

    func allTransports() -> [TrackedTransport] {
        Array(transports.values)
    }

    func transport(for id: ObjectIdentifier) -> TrackedTransport? {
        transports[id]
    }

    private mutating func resetTickBudgets() {
        for id in transports.keys {
            updateTransport(id) { transport in
                transport.bytesSentThisTick = 0
            }
        }
    }

    mutating func updateTransport(_ id: ObjectIdentifier, _ mutate: (inout TrackedTransport) -> Void) {
        guard var transport = transports[id] else { return }
        mutate(&transport)
        transports[id] = transport
    }

    mutating func updateTransport(for playerID: PlayerID, mutate: (inout TrackedTransport) -> Void) {
        // O(1) lookup using index instead of O(n) linear scan
        guard let transportIDs = playerToTransports[playerID] else { return }
        for transportID in transportIDs {
            updateTransport(transportID, mutate)
        }
    }

    mutating func nextSequence(for transportID: ObjectIdentifier, channel: PacketHeader.Channel) -> UInt32 {
        guard var tracked = transports[transportID] else { return 0 }
        let sequence: UInt32
        switch channel {
        case .commands:
            sequence = tracked.commandSequence
            tracked.commandSequence &+= 1
        case .snapshots, .deltas:
            sequence = tracked.snapshotSequence
            tracked.snapshotSequence &+= 1
        case .timeSync:
            sequence = tracked.commandSequence
            tracked.commandSequence &+= 1
        }
        transports[transportID] = tracked
        return sequence
    }

    func statusSnapshot() -> NumenEngine.SubsystemStatus.Networking {
        let endpoints = NetworkConfiguration.EndpointRole.allCases.map { role in
            NumenEngine.SubsystemStatus.Networking.Endpoint(role: role, endpoint: handles[role] ?? nil)
        }

        let budget = configuration.snapshotBroadcast.maxBytesPerTick == Int.max
            ? nil
            : configuration.snapshotBroadcast.maxBytesPerTick

        var connections = transports.values.map { tracked in
            let lastSequence = tracked.remotePeer.flatMap { inboundCommandAcks[$0.id]?.lastSequence }
            return NumenEngine.SubsystemStatus.Networking.Connection(
                role: tracked.role,
                remotePeer: tracked.remotePeer,
                playerID: tracked.remotePlayerID,
                state: tracked.state,
                queuedCommands: tracked.queuedCommands,
                lastAckedTick: tracked.lastAckedTick,
                lastSnapshotTick: tracked.lastSnapshotTick,
                lastCommandSequence: lastSequence,
                bytesSentThisTick: tracked.bytesSentThisTick,
                snapshotBudgetBytes: budget,
                lastCompressionRatio: tracked.lastCompressionRatio,
                timeSyncOffsetMicros: nil,
                timeSyncRTTMicros: nil,
                timeSyncDriftWarning: false,
                diagnostics: nil
            )
        }

        if connections.isEmpty && pendingCommandBacklog > 0 {
            connections.append(
                NumenEngine.SubsystemStatus.Networking.Connection(
                    role: .commands,
                    remotePeer: nil,
                    playerID: nil,
                    state: .idle,
                    queuedCommands: pendingCommandBacklog,
                    lastAckedTick: .zero,
                    lastSnapshotTick: nil,
                    lastCommandSequence: nil,
                    bytesSentThisTick: 0,
                    snapshotBudgetBytes: budget,
                    lastCompressionRatio: nil,
                    timeSyncOffsetMicros: nil,
                    timeSyncRTTMicros: nil,
                    timeSyncDriftWarning: false,
                    diagnostics: nil
                )
            )
        }

        let diagnostics = diagnosticsSnapshot()
        connections = connections.map { connection in
            guard let peer = connection.remotePeer else { return connection }
            let key = NetworkDiagnosticsSnapshot.ConnectionKey(peerID: peer.id, role: connection.role)
            var updated = connection
            updated.diagnostics = diagnostics.connections[key]
            return updated
        }

        return NumenEngine.SubsystemStatus.Networking(
            authorityMode: configuration.authorityMode,
            autoConnect: configuration.autoConnect,
            supportsPeerToPeerFallback: configuration.supportsPeerToPeerFallback,
            endpoints: endpoints,
            connections: connections,
            timeSync: nil,
            diagnosticAlerts: diagnostics.alerts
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

    struct AcknowledgementTracker {
        var lastSequence: UInt32?
        var acknowledgementMask: UInt32 = 0

        mutating func record(_ sequence: UInt32) -> Bool {
            guard let last = lastSequence else {
                lastSequence = sequence
                acknowledgementMask = 0
                return true
            }
            let forward = sequence &- last // wraps naturally

            if forward > 0 && forward < 0x8000_0000 {
                // Sequence advanced (possibly after wrap).
                if forward >= 32 {
                    acknowledgementMask = 0
                } else {
                    let anchorBit = UInt32(1) << (forward &- 1)
                    acknowledgementMask = (acknowledgementMask << forward) | anchorBit
                }
                lastSequence = sequence
                return true
            }

            let backward = last &- sequence // how far behind within window
            guard backward > 0 && backward <= 32 else { return false }
            let bit: UInt32 = UInt32(1) << (backward &- 1)
            let isNew = (acknowledgementMask & bit) == 0
            acknowledgementMask |= bit
            return isNew
        }

        func fields() -> (UInt32, UInt32)? {
            guard let lastSequence else { return nil }
            return (lastSequence, acknowledgementMask)
        }
    }

    struct PendingCommand {
        var packet: CommandPacket
        var lastSentTick: Tick
        var retryCount: Int
    }

    struct CommandResend {
        var transport: NetworkTransport
        var peer: NetworkPeer
        var packet: NetworkPacket
    }

    struct TrackedTransport {
        var id: ObjectIdentifier
        var role: NetworkConfiguration.EndpointRole
        var transport: NetworkTransport
        var configuration: NetworkTransportConfiguration
        var state: NetworkConnectionState = .idle
        var remotePeer: NetworkPeer?
        var remotePlayerID: PlayerID?
        var commandSequence: UInt32 = 0
        var snapshotSequence: UInt32 = 0
        var queuedCommands: Int = 0
        var lastAckedTick: Tick = .zero
        var lastSnapshotTick: Tick?
        var lastDivergence: DeltaBaselineTracker.DivergenceReason?
        var bytesSentThisTick: Int = 0
        var lastSnapshotBytes: Int?
        var lastCompressionRatio: Double?
    }

    struct InboundSnapshot {
        var snapshot: WorldSnapshot
        var peer: NetworkPeer
    }

    struct PendingSnapshot {
        var emission: SnapshotDeltaGenerator.SnapshotEmission
        var baselineTick: Tick?
    }

    struct Metrics {
        private(set) var totalPumps: UInt64 = 0
        private(set) var lastPumpTick: Tick?

        mutating func recordPump(tick: Tick) -> Bool {
            totalPumps &+= 1
            let isNewTick = lastPumpTick != tick
            lastPumpTick = tick
            return isNewTick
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
        let descriptor = normalizedEndpoint()
        return NumenEngine.SubsystemStatus.Renderer(
            isRendererEnabled: descriptor.isRendererEnabled,
            callbackDispatch: configuration.callbackDispatch,
            automaticallyCreatesDefaultScene: configuration.automaticallyCreatesDefaultScene,
            hookIdentifier: configuration.hookIdentifier,
            despawnGraceTicks: configuration.despawnGraceTicks,
            state: descriptor.state
        )
    }

    func normalizedEndpoint() -> NumenEngine.RendererEndpointDescriptor {
        var descriptor = endpoint
        if configuration.isRendererEnabled == false {
            descriptor.state = .inactive
        }
        return descriptor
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

/// Key for rate-limiting diagnostic alert logs to avoid per-frame spam
private struct NetworkDiagnosticsAlertKey: Hashable {
    var peerID: NetworkPeerID?
    var role: NetworkConfiguration.EndpointRole?
    var reasonType: ReasonType

    enum ReasonType: Hashable {
        case latency
        case jitter
        case packetLoss
        case drift
    }

    init(alert: NetworkDiagnosticsAlert) {
        self.peerID = alert.peer?.id
        self.role = alert.role
        switch alert.reason {
        case .latency: self.reasonType = .latency
        case .jitter: self.reasonType = .jitter
        case .packetLoss: self.reasonType = .packetLoss
        case .drift: self.reasonType = .drift
        }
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
