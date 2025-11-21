import NumenCore

/// Coordinates snapshot + delta emission for a running `WorldState`.
///
/// The generator keeps the most recent `WorldSnapshot` cached so callers can
/// request deterministic diffs at configurable tick intervals or on demand.
/// Runtime and networking layers install hooks to ship these payloads without
/// coupling to the simulation's internal `WorldState` storage.
public struct SnapshotDeltaGenerator: Sendable {
    public typealias Tick = NumenCore.Tick

    public var configuration: Configuration
    public var hooks: Hooks

    public private(set) var lastEmission: SnapshotEmission?
    public private(set) var lastDeltaEmission: DeltaEmission?

    private var cachedSnapshot: WorldSnapshot?
    private var lastEmissionTick: Tick?
    private var pendingManualReason: TriggerReason?

    public init(configuration: Configuration = .init(), hooks: Hooks = Hooks()) {
        self.configuration = configuration
        self.hooks = hooks
        self.lastEmission = nil
        self.lastDeltaEmission = nil
        self.cachedSnapshot = nil
        self.lastEmissionTick = nil
        self.pendingManualReason = nil
    }

    /// Suggests that the next call to `update(world:)` should emit a snapshot
    /// even if the configured interval has not elapsed.
    public mutating func requestSnapshotNow(label: String? = nil) {
        pendingManualReason = .manual(label)
    }

    /// Processes the supplied world and, when thresholds are met, produces a
    /// new snapshot (and optional delta) for downstream consumers.
    @discardableResult
    public mutating func update(
        world: WorldState,
        forceFullSnapshot: Bool = false
    ) -> SnapshotEmission? {
        guard let reason = nextEmissionReason(
            currentTick: world.tick,
            forceFullSnapshot: forceFullSnapshot
        ) else {
            return nil
        }

        let snapshot = world.makeSnapshot()
        let snapshotMetrics = SnapshotMetrics(snapshot: snapshot)
        let deltaPayload: DeltaPayload?

        if let previous = cachedSnapshot {
            let delta = Self.buildDelta(current: snapshot, baseline: previous)
            let deltaMetrics = DeltaMetrics(delta: delta, currentSnapshot: snapshot)
            let emission = DeltaEmission(
                delta: delta,
                metrics: deltaMetrics,
                reason: reason,
                baselineTick: previous.tick
            )
            lastDeltaEmission = emission
            hooks.onDelta?(emission)
            deltaPayload = DeltaPayload(delta: delta, metrics: deltaMetrics)
        } else {
            lastDeltaEmission = nil
            deltaPayload = nil
        }

        let emission = SnapshotEmission(
            snapshot: snapshot,
            delta: deltaPayload?.delta,
            reason: reason,
            metrics: snapshotMetrics,
            deltaMetrics: deltaPayload?.metrics
        )

        cachedSnapshot = snapshot
        lastEmission = emission
        lastEmissionTick = snapshot.tick
        hooks.onSnapshot?(emission)
        return emission
    }
}

// MARK: - Configuration & Hooks

public extension SnapshotDeltaGenerator {
    struct Configuration: Sendable, Equatable {
        public enum Interval: Sendable, Equatable {
            case disabled
            case everyTicks(Tick.RawValue)
        }

        public var interval: Interval
        public var emitsInitialSnapshot: Bool

        public init(
            interval: Interval = .everyTicks(10),
            emitsInitialSnapshot: Bool = true
        ) {
            self.interval = interval
            self.emitsInitialSnapshot = emitsInitialSnapshot
        }
    }

    struct Hooks: Sendable {
        public typealias SnapshotCallback = @Sendable (SnapshotEmission) -> Void
        public typealias DeltaCallback = @Sendable (DeltaEmission) -> Void

        public var onSnapshot: SnapshotCallback?
        public var onDelta: DeltaCallback?

        public init(
            onSnapshot: SnapshotCallback? = nil,
            onDelta: DeltaCallback? = nil
        ) {
            self.onSnapshot = onSnapshot
            self.onDelta = onDelta
        }
    }

    enum TriggerReason: Equatable, Sendable {
        case bootstrapping
        case interval(Tick.RawValue)
        case forced
        case manual(String?)
    }
}

// MARK: - Emission Records

public extension SnapshotDeltaGenerator {
    struct SnapshotEmission: Sendable, Equatable {
        public var snapshot: WorldSnapshot
        public var delta: DeltaUpdate?
        public var reason: TriggerReason
        public var metrics: SnapshotMetrics
        public var deltaMetrics: DeltaMetrics?
    }

    struct DeltaEmission: Sendable, Equatable {
        public var delta: DeltaUpdate
        public var metrics: DeltaMetrics
        public var reason: TriggerReason
        public var baselineTick: Tick?
    }

    struct SnapshotMetrics: Sendable, Equatable {
        public var tick: Tick
        public var timestamp: SimTime
        public var entityCount: Int
        public var componentCount: Int
        public var payloadBytes: Int

        public init(snapshot: WorldSnapshot) {
            tick = snapshot.tick
            timestamp = snapshot.timestamp
            var componentTotal = 0
            var byteTotal = 0
            for entity in snapshot.entities {
                componentTotal += entity.components.count
                for component in entity.components {
                    byteTotal += component.payload.bytes.count
                }
            }
            entityCount = snapshot.entities.count
            componentCount = componentTotal
            payloadBytes = byteTotal
        }
    }

    struct DeltaMetrics: Sendable, Equatable {
        public var tick: Tick
        public var entityChanges: Int
        public var upserts: Int
        public var removals: Int
        public var payloadBytes: Int
        public var estimatedUncompressedBytes: Int
        public var compressionSavingsBytes: Int
        public var compressionRatio: Double

        init(delta: DeltaUpdate, currentSnapshot: WorldSnapshot) {
            tick = delta.tick
            entityChanges = delta.entityChanges.count
            var upsertCount = 0
            var removalCount = 0
            var byteTotal = 0

            for change in delta.entityChanges {
                switch change.operation {
                case .upsert:
                    upsertCount += 1
                    for component in change.components {
                        byteTotal += component.payload.bytes.count
                    }
                case .remove:
                    removalCount += 1
                }
            }

            upserts = upsertCount
            removals = removalCount
            payloadBytes = byteTotal

            let uncompressed = Self.estimateUncompressedBytes(delta: delta, snapshot: currentSnapshot)
            estimatedUncompressedBytes = uncompressed
            compressionSavingsBytes = max(0, uncompressed - byteTotal)
            if uncompressed == 0 {
                compressionRatio = 1.0
            } else {
                compressionRatio = Double(byteTotal) / Double(uncompressed)
            }
        }

        private static func estimateUncompressedBytes(delta: DeltaUpdate, snapshot: WorldSnapshot) -> Int {
            var lookup: [EntityID: WorldSnapshot.EntityState] = [:]
            lookup.reserveCapacity(snapshot.entities.count)
            for entity in snapshot.entities {
                lookup[entity.entity] = entity
            }

            var total = 0
            for change in delta.entityChanges where change.operation == .upsert {
                if let entity = lookup[change.entity] {
                    for component in entity.components {
                        total += component.payload.bytes.count
                    }
                } else {
                    for component in change.components {
                        total += component.payload.bytes.count
                    }
                }
            }
            return total
        }
    }
}

// MARK: - Private Helpers

private extension SnapshotDeltaGenerator {
    struct DeltaPayload {
        let delta: DeltaUpdate
        let metrics: DeltaMetrics
    }

    mutating func nextEmissionReason(
        currentTick: Tick,
        forceFullSnapshot: Bool
    ) -> TriggerReason? {
        if let manual = pendingManualReason {
            pendingManualReason = nil
            return manual
        }

        if cachedSnapshot == nil && configuration.emitsInitialSnapshot {
            return .bootstrapping
        }

        if forceFullSnapshot {
            return .forced
        }

        guard let lastTick = lastEmissionTick else {
            return nil
        }

        switch configuration.interval {
        case .disabled:
            return nil
        case .everyTicks(let amount):
            guard amount > 0 else { return nil }
            if currentTick.rawValue >= lastTick.rawValue &+ amount {
                return .interval(amount)
            }
            return nil
        }
    }

    static func buildDelta(current: WorldSnapshot, baseline: WorldSnapshot) -> DeltaUpdate {
        var baselineLookup: [EntityID: WorldSnapshot.EntityState] = [:]
        baselineLookup.reserveCapacity(baseline.entities.count)
        for entity in baseline.entities {
            baselineLookup[entity.entity] = entity
        }

        var changes: [DeltaUpdate.EntityChange] = []
        changes.reserveCapacity(max(current.entities.count, baseline.entities.count))

        for entity in current.entities {
            if let previous = baselineLookup.removeValue(forKey: entity.entity) {
                if let diff = DeltaUpdate.EntityChange.diff(
                    entity: entity.entity,
                    currentComponents: entity.components,
                    baselineComponents: previous.components
                ) {
                    changes.append(diff)
                }
            } else {
                changes.append(.init(entity: entity.entity, operation: .upsert, components: entity.components))
            }
        }

        if !baselineLookup.isEmpty {
            let removed = baselineLookup.keys.sorted(by: { $0.rawValue < $1.rawValue })
            for identifier in removed {
                changes.append(.init(entity: identifier, operation: .remove, components: []))
            }
        }

        return DeltaUpdate(
            tick: current.tick,
            timestamp: current.timestamp,
            version: current.version,
            entityChanges: changes,
            compressionHint: .passthrough
        )
    }
}
