import Foundation
import NumenCore
import NumenNetwork
import NumenSimulation

public struct RendererFrame: Sendable, Equatable {
    public enum Provenance: Sendable, Equatable {
        case authoritative
        case predicted

        public var isAuthoritative: Bool {
            self == .authoritative
        }
    }

    public var snapshot: WorldSnapshot
    public var delta: DeltaUpdate?
    public var reason: SnapshotDeltaGenerator.TriggerReason
    public var metrics: SnapshotDeltaGenerator.SnapshotMetrics
    public var deltaMetrics: SnapshotDeltaGenerator.DeltaMetrics?
    public var predictionWindow: PredictionWindow?
    public var provenance: Provenance
    /// Interpolated snapshot ready for rendering; falls back to `snapshot` when smoothing is disabled.
    /// Note: This field is now only populated on-demand. Prefer using `interpolatedEntities` directly.
    public var interpolatedSnapshot: WorldSnapshot?
    /// Diagnostics describing how the interpolation buffer produced the snapshot.
    public var interpolation: TransformInterpolationDiagnostics?
    /// Pre-decoded transforms from interpolation to avoid redundant JSON decoding in renderers.
    public var interpolatedTransforms: [EntityID: SimTransform]?
    /// Pre-decoded interpolated entities - use this instead of interpolatedSnapshot to avoid JSON overhead.
    public var interpolatedEntities: [EntityID: EntityState]?
    /// Metadata for lazy WorldSnapshot construction if needed.
    public var interpolationMeta: InterpolationMetadata?
    /// Simulation events generated this frame (collisions, triggers, grounded, airborne).
    public var events: [WorldState.PendingEvent]

    public init(
        snapshot: WorldSnapshot,
        delta: DeltaUpdate?,
        reason: SnapshotDeltaGenerator.TriggerReason,
        metrics: SnapshotDeltaGenerator.SnapshotMetrics,
        deltaMetrics: SnapshotDeltaGenerator.DeltaMetrics?,
        predictionWindow: PredictionWindow?,
        provenance: Provenance,
        interpolatedSnapshot: WorldSnapshot? = nil,
        interpolation: TransformInterpolationDiagnostics? = nil,
        interpolatedTransforms: [EntityID: SimTransform]? = nil,
        interpolatedEntities: [EntityID: EntityState]? = nil,
        interpolationMeta: InterpolationMetadata? = nil,
        events: [WorldState.PendingEvent] = []
    ) {
        self.snapshot = snapshot
        self.delta = delta
        self.reason = reason
        self.metrics = metrics
        self.deltaMetrics = deltaMetrics
        self.predictionWindow = predictionWindow
        self.provenance = provenance
        self.interpolatedSnapshot = interpolatedSnapshot
        self.interpolation = interpolation
        self.interpolatedTransforms = interpolatedTransforms
        self.interpolatedEntities = interpolatedEntities
        self.interpolationMeta = interpolationMeta
        self.events = events
    }

    public var tick: Tick {
        snapshot.tick
    }

    public var timestamp: SimTime {
        snapshot.timestamp
    }

    public var isAuthoritative: Bool {
        provenance.isAuthoritative
    }

    /// Returns an interpolated snapshot, building it from entities if needed.
    /// Note: This performs JSON encoding - prefer using `interpolatedEntities` and `interpolatedTransforms` directly.
    public func buildInterpolatedSnapshot() -> WorldSnapshot? {
        // Return cached snapshot if available
        if let cached = interpolatedSnapshot {
            return cached
        }

        // Build from entities if we have them
        guard let entities = interpolatedEntities, let meta = interpolationMeta else {
            return nil
        }

        // Sort entities by ID for deterministic ordering
        let sortedEntities = entities.keys.sorted(by: { $0.rawValue < $1.rawValue })
        let snapshotEntities = sortedEntities.compactMap { entityID -> WorldSnapshot.EntityState? in
            guard let state = entities[entityID] else { return nil }
            return WorldSnapshot.EntityState(entity: entityID, components: state.makeSnapshotComponents())
        }

        return WorldSnapshot(
            tick: meta.tick,
            timestamp: meta.timestamp,
            version: meta.version,
            entities: snapshotEntities
        )
    }
}

public extension RendererFrame {
    /// Backward-compatible initializer for callers that don't consume interpolation metadata.
    init(
        snapshot: WorldSnapshot,
        delta: DeltaUpdate?,
        reason: SnapshotDeltaGenerator.TriggerReason,
        metrics: SnapshotDeltaGenerator.SnapshotMetrics,
        deltaMetrics: SnapshotDeltaGenerator.DeltaMetrics?,
        predictionWindow: PredictionWindow?,
        provenance: Provenance
    ) {
        self.init(
            snapshot: snapshot,
            delta: delta,
            reason: reason,
            metrics: metrics,
            deltaMetrics: deltaMetrics,
            predictionWindow: predictionWindow,
            provenance: provenance,
            interpolatedSnapshot: nil,
            interpolation: nil
        )
    }
}

/// Metadata for lazy WorldSnapshot construction from interpolated entities.
public struct InterpolationMetadata: Sendable, Equatable {
    public var tick: Tick
    public var timestamp: SimTime
    public var version: UInt32

    public init(tick: Tick, timestamp: SimTime, version: UInt32) {
        self.tick = tick
        self.timestamp = timestamp
        self.version = version
    }
}

/// Lightweight diagnostics attached to renderer frames so visualization tooling can expose the
/// interpolation window and whether corrections rewound the buffer.
public struct TransformInterpolationDiagnostics: Sendable, Equatable {
    public var appliedDelayTicks: UInt16
    public var sourceRange: ClosedRange<Tick>?
    public var rewoundAfterTick: Tick?

    public init(
        appliedDelayTicks: UInt16,
        sourceRange: ClosedRange<Tick>? = nil,
        rewoundAfterTick: Tick? = nil
    ) {
        self.appliedDelayTicks = appliedDelayTicks
        self.sourceRange = sourceRange
        self.rewoundAfterTick = rewoundAfterTick
    }
}

public protocol RendererDelegate: AnyObject, Sendable {
    func rendererEndpointDidChange(_ descriptor: NumenEngine.RendererEndpointDescriptor)
    func rendererDidEmitFrame(_ frame: RendererFrame)
}

public struct RendererCallbacks: Sendable {
    public typealias EndpointHandler = @Sendable (NumenEngine.RendererEndpointDescriptor) -> Void
    public typealias FrameHandler = @Sendable (RendererFrame) -> Void

    public var onEndpointChanged: EndpointHandler?
    public var onFrame: FrameHandler?

    public init(onEndpointChanged: EndpointHandler? = nil, onFrame: FrameHandler? = nil) {
        self.onEndpointChanged = onEndpointChanged
        self.onFrame = onFrame
    }

    /// Observes a delegate without extending its lifetime. Keep a strong reference for as long
    /// as the callbacks are needed; invocations after the delegate is released do nothing.
    public init(delegate: any RendererDelegate) {
        let box = RendererDelegateBox(delegate: delegate)
        self.onEndpointChanged = { [box] descriptor in
            box.delegate?.rendererEndpointDidChange(descriptor)
        }
        self.onFrame = { [box] frame in
            box.delegate?.rendererDidEmitFrame(frame)
        }
    }

    var hasHandlers: Bool {
        onEndpointChanged != nil || onFrame != nil
    }
}

private final class RendererDelegateBox: @unchecked Sendable {
    weak var delegate: (any RendererDelegate)?

    init(delegate: any RendererDelegate) {
        self.delegate = delegate
    }
}

/// Logging stub used by the Phase 4 sample app until RealityKit wiring arrives. The logger prints
/// renderer callbacks so developers can verify cadence and payloads without a visual renderer.
public final class LoggingRenderer: RendererDelegate, @unchecked Sendable {
    private let label: String
    private let log: @Sendable (String) -> Void

    public init(label: String = "RendererStub", log: @escaping @Sendable (String) -> Void = { message in
        print(message)
    }) {
        self.label = label
        self.log = log
    }

    public func rendererEndpointDidChange(_ descriptor: NumenEngine.RendererEndpointDescriptor) {
        let identifier = descriptor.identifier ?? "none"
        log("[\(label)] endpoint state=\(descriptor.state) dispatch=\(descriptor.configuration.callbackDispatch) hook=\(identifier)")
    }

    public func rendererDidEmitFrame(_ frame: RendererFrame) {
        let deltaLabel = frame.delta == nil ? "snapshot" : "snapshot+delta"
        let authority = frame.isAuthoritative ? "authoritative" : "predicted"
        log("[\(label)] tick=\(frame.tick.rawValue) \(deltaLabel) \(authority) reason=\(frame.reason)")
    }
}

public extension RendererCallbacks {
    /// Creates logging callbacks that print renderer events. Unlike the delegate-based initializer,
    /// this uses closure captures to avoid requiring a retained delegate instance.
    static func logging(label: String = "RendererStub", log: @escaping @Sendable (String) -> Void = { message in
        print(message)
    }) -> RendererCallbacks {
        RendererCallbacks(
            onEndpointChanged: { descriptor in
                let identifier = descriptor.identifier ?? "none"
                log("[\(label)] endpoint state=\(descriptor.state) dispatch=\(descriptor.configuration.callbackDispatch) hook=\(identifier)")
            },
            onFrame: { frame in
                let deltaLabel = frame.delta == nil ? "snapshot" : "snapshot+delta"
                let authority = frame.isAuthoritative ? "authoritative" : "predicted"
                log("[\(label)] tick=\(frame.tick.rawValue) \(deltaLabel) \(authority) reason=\(frame.reason)")
            }
        )
    }
}
