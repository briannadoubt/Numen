import Foundation
import NumenCore
import NumenNetwork
import NumenSimulation

/// Encapsulates runtime + renderer diagnostics suitable for debug dashboards or headless export.
public struct DebugDashboardState: Sendable, Equatable {
    public struct EntityRow: Sendable, Equatable {
        public var id: EntityID
        public var componentCount: Int
        public var componentIdentifiers: [ComponentIdentifier]
        public var lastUpdatedTick: Tick
        public var hasDebugOverlay: Bool
    }

    public struct SnapshotRow: Sendable, Equatable {
        public var tick: Tick
        public var timestamp: SimTime
        public var reason: String
        public var entityCount: Int
        public var componentCount: Int
        public var payloadBytes: Int
        public var deltaBytes: Int?
        public var provenance: RendererFrame.Provenance
    }

    public struct NetworkRow: Sendable, Equatable {
        public var role: NetworkConfiguration.EndpointRole
        public var peerLabel: String
        public var state: NetworkConnectionState
        public var lastAckedTick: Tick?
        public var latencyP95Millis: Double?
        public var jitterMillis: Double?
        public var packetLoss: Double?
        public var timeSyncOffsetMicros: Int64?
        public var timeSyncRTTMicros: UInt64?
    }

    public struct TickTimelineSample: Sendable, Equatable {
        public var frameIndex: UInt64
        public var processedTicks: Int
        public var lagMicros: UInt64
        public var warnings: [RuntimeLoopSample.Warning]
    }

    public var entities: [EntityRow]
    public var snapshots: [SnapshotRow]
    public var network: [NetworkRow]
    public var timeline: [TickTimelineSample]
    public var lastTick: Tick?
    public var lastUpdatedAt: Date

    public init(
        entities: [EntityRow] = [],
        snapshots: [SnapshotRow] = [],
        network: [NetworkRow] = [],
        timeline: [TickTimelineSample] = [],
        lastTick: Tick? = nil,
        lastUpdatedAt: Date = Date()
    ) {
        self.entities = entities
        self.snapshots = snapshots
        self.network = network
        self.timeline = timeline
        self.lastTick = lastTick
        self.lastUpdatedAt = lastUpdatedAt
    }

    public static var empty: DebugDashboardState { DebugDashboardState() }
}

/// Lightweight aggregator that listens to renderer + diagnostics hooks without requiring RealityKit.
public actor DebugDashboardRecorder {
    private let maxSnapshots: Int
    private let maxTimelineSamples: Int
    private var state: DebugDashboardState = .empty
    private var listeners: [UUID: AsyncStream<DebugDashboardState>.Continuation] = [:]
    private var enabled: Bool

    public init(isEnabled: Bool = false, maxSnapshots: Int = 64, maxTimelineSamples: Int = 256) {
        self.enabled = isEnabled
        self.maxSnapshots = maxSnapshots
        self.maxTimelineSamples = maxTimelineSamples
    }

    // MARK: - Control

    public func setEnabled(_ isEnabled: Bool) {
        enabled = isEnabled
    }

    public func isEnabled() -> Bool { enabled }

    public func latestState() -> DebugDashboardState { state }

    public func waitForState(
        timeout: Duration = .milliseconds(500),
        predicate: @Sendable (DebugDashboardState) -> Bool
    ) async -> DebugDashboardState? {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        while clock.now < deadline {
            let snapshot = state
            if predicate(snapshot) {
                return snapshot
            }
            try? await Task.sleep(for: .milliseconds(5))
        }
        let snapshot = state
        return predicate(snapshot) ? snapshot : nil
    }

    public func stream() -> AsyncStream<DebugDashboardState> {
        AsyncStream { continuation in
            let id = UUID()
            listeners[id] = continuation
            continuation.yield(state)
            continuation.onTermination = { [weak self] _ in
                Task { await self?.removeListener(id) }
            }
        }
    }

    public func latestStateJSON(prettyPrinted: Bool = false) throws -> Data {
        struct EncodableState: Encodable {
            struct Entity: Encodable {
                var id: EntityID.RawValue
                var componentIdentifiers: [String]
                var componentCount: Int
                var lastUpdatedTick: Tick.RawValue
                var hasDebugOverlay: Bool
            }

            struct Snapshot: Encodable {
                var tick: Tick.RawValue
                var timestampMicros: UInt64
                var reason: String
                var entityCount: Int
                var componentCount: Int
                var payloadBytes: Int
                var deltaBytes: Int?
                var provenance: String
            }

            struct Network: Encodable {
                var role: String
                var peerLabel: String
                var state: String
                var lastAckedTick: Tick.RawValue?
                var latencyP95Millis: Double?
                var jitterMillis: Double?
                var packetLoss: Double?
                var timeSyncOffsetMicros: Int64?
                var timeSyncRTTMicros: UInt64?
            }

            struct Timeline: Encodable {
                var frameIndex: UInt64
                var processedTicks: Int
                var lagMicros: UInt64
                var warnings: [String]
            }

            var entities: [Entity]
            var snapshots: [Snapshot]
            var network: [Network]
            var timeline: [Timeline]
            var lastTick: Tick.RawValue?
            var lastUpdatedAt: Date
        }

        let encodable = EncodableState(
            entities: state.entities.map { entity in
                EncodableState.Entity(
                    id: entity.id.rawValue,
                    componentIdentifiers: entity.componentIdentifiers.map { $0.rawValue },
                    componentCount: entity.componentCount,
                    lastUpdatedTick: entity.lastUpdatedTick.rawValue,
                    hasDebugOverlay: entity.hasDebugOverlay
                )
            },
            snapshots: state.snapshots.map { snapshot in
                EncodableState.Snapshot(
                    tick: snapshot.tick.rawValue,
                    timestampMicros: snapshot.timestamp.rawValue,
                    reason: snapshot.reason,
                    entityCount: snapshot.entityCount,
                    componentCount: snapshot.componentCount,
                    payloadBytes: snapshot.payloadBytes,
                    deltaBytes: snapshot.deltaBytes,
                    provenance: snapshot.provenance.isAuthoritative ? "authoritative" : "predicted"
                )
            },
            network: state.network.map { row in
                EncodableState.Network(
                    role: row.role.rawValue,
                    peerLabel: row.peerLabel,
                    state: row.state.description,
                    lastAckedTick: row.lastAckedTick?.rawValue,
                    latencyP95Millis: row.latencyP95Millis,
                    jitterMillis: row.jitterMillis,
                    packetLoss: row.packetLoss,
                    timeSyncOffsetMicros: row.timeSyncOffsetMicros,
                    timeSyncRTTMicros: row.timeSyncRTTMicros
                )
            },
            timeline: state.timeline.map { sample in
                EncodableState.Timeline(
                    frameIndex: sample.frameIndex,
                    processedTicks: sample.processedTicks,
                    lagMicros: sample.lagMicros,
                    warnings: sample.warnings.map { $0.label }
                )
            },
            lastTick: state.lastTick?.rawValue,
            lastUpdatedAt: state.lastUpdatedAt
        )

        let encoder = JSONEncoder()
        if prettyPrinted {
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        }
        return try encoder.encode(encodable)
    }

    // MARK: - Hook wiring

    public func mergedHooks(with hooks: NumenEngine.Hooks = NumenEngine.Hooks()) -> NumenEngine.Hooks {
        var updated = hooks
        let dashboardRenderer = rendererCallbacks()
        let dashboardDiagnostics = diagnosticsCallbacks()

        updated.renderer = RendererCallbacks(
            onEndpointChanged: { descriptor in
                hooks.renderer.onEndpointChanged?(descriptor)
                dashboardRenderer.onEndpointChanged?(descriptor)
            },
            onFrame: { frame in
                hooks.renderer.onFrame?(frame)
                dashboardRenderer.onFrame?(frame)
            }
        )

        updated.diagnostics = DiagnosticsCallbacks(
            onSnapshot: { snapshot in
                hooks.diagnostics.onSnapshot?(snapshot)
                dashboardDiagnostics.onSnapshot?(snapshot)
            }
        )
        return updated
    }

    public func rendererCallbacks() -> RendererCallbacks {
        RendererCallbacks(onFrame: { [weak self] frame in
            guard let self else { return }
            Task { await self.ingest(frame: frame) }
        })
    }

    public func diagnosticsCallbacks() -> DiagnosticsCallbacks {
        DiagnosticsCallbacks(onSnapshot: { [weak self] snapshot in
            guard let self else { return }
            Task { await self.ingest(snapshot: snapshot) }
        })
    }

    // MARK: - Ingestion

    func ingest(frame: RendererFrame) {
        guard enabled else { return }
        var newState = state
        newState.lastTick = frame.tick
        let debugIdentifier = ComponentIdentifier(rawValue: "visual.debug")
        newState.entities = frame.snapshot.entities.map { entity in
            DebugDashboardState.EntityRow(
                id: entity.entity,
                componentCount: entity.components.count,
                componentIdentifiers: entity.components.map { $0.identifier },
                lastUpdatedTick: frame.tick,
                hasDebugOverlay: entity.components.contains { $0.identifier == debugIdentifier }
            )
        }.sorted { lhs, rhs in lhs.id.rawValue < rhs.id.rawValue }

        let snapshotRow = DebugDashboardState.SnapshotRow(
            tick: frame.tick,
            timestamp: frame.timestamp,
            reason: frame.reason.label,
            entityCount: frame.metrics.entityCount,
            componentCount: frame.metrics.componentCount,
            payloadBytes: frame.metrics.payloadBytes,
            deltaBytes: frame.deltaMetrics?.payloadBytes,
            provenance: frame.provenance
        )

        newState.snapshots.append(snapshotRow)
        if newState.snapshots.count > maxSnapshots {
            newState.snapshots.removeFirst(newState.snapshots.count - maxSnapshots)
        }
        newState.lastUpdatedAt = Date()
        state = newState
        publish()
    }

    func ingest(snapshot diagnostics: RuntimeDiagnosticsSnapshot) {
        guard enabled else { return }
        var newState = state
        newState.lastTick = diagnostics.lastTick ?? state.lastTick

        let networkRows: [DebugDashboardState.NetworkRow] = diagnostics.status.networking.connections.map { connection in
            DebugDashboardState.NetworkRow(
                role: connection.role,
                peerLabel: connection.remotePeer?.label ?? "unknown",
                state: connection.state,
                lastAckedTick: connection.lastAckedTick,
                latencyP95Millis: connection.diagnostics?.latencyP95Millis,
                jitterMillis: connection.diagnostics?.jitterMillis,
                packetLoss: connection.diagnostics?.packetLoss,
                timeSyncOffsetMicros: connection.timeSyncOffsetMicros,
                timeSyncRTTMicros: connection.timeSyncRTTMicros
            )
        }
        newState.network = networkRows

        let sample = diagnostics.loopSample
        let timelineEntry = DebugDashboardState.TickTimelineSample(
            frameIndex: sample.frameIndex,
            processedTicks: sample.processedTicks,
            lagMicros: sample.lagAfterFrame.rawValue,
            warnings: sample.warnings
        )
        newState.timeline.append(timelineEntry)
        if newState.timeline.count > maxTimelineSamples {
            newState.timeline.removeFirst(newState.timeline.count - maxTimelineSamples)
        }
        newState.lastUpdatedAt = Date()
        state = newState
        publish()
    }

    // MARK: - Helpers

    private func removeListener(_ id: UUID) {
        listeners.removeValue(forKey: id)
    }

    private func publish() {
        var terminated: [UUID] = []
        for (id, continuation) in listeners {
            if case .terminated = continuation.yield(state) {
                terminated.append(id)
            }
        }

        for id in terminated {
            listeners.removeValue(forKey: id)
        }
    }
}

private extension SnapshotDeltaGenerator.TriggerReason {
    var label: String {
        switch self {
        case .bootstrapping:
            return "bootstrapping"
        case .forced:
            return "forced"
        case let .interval(ticks):
            return "interval@\(ticks)"
        case let .manual(label?):
            return label
        case .manual:
            return "manual"
        }
    }
}

private extension RuntimeLoopSample.Warning {
    var label: String {
        switch self {
        case let .overrun(by): return "overrun +\(by.rawValue)µs"
        case let .clampedTickBudget(processed): return "clamped x\(processed)"
        case let .clockDrift(by): return "drift \(by.rawValue)µs"
        }
    }
}

private extension NetworkConnectionState {
    var description: String {
        switch self {
        case .idle: return "idle"
        case .connecting: return "connecting"
        case .connected: return "connected"
        case .disconnecting: return "disconnecting"
        case .disconnected: return "disconnected"
        }
    }
}
