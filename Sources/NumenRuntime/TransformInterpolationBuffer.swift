import Foundation
import NumenCore
import NumenSimulation

/// Shared transform interpolation buffer that smooths authoritative snapshots for renderer consumers.
/// Keeps renderer layers thin by producing interpolated snapshots and lightweight diagnostics.
struct TransformInterpolationBuffer {
    struct Result {
        var interpolatedSnapshot: WorldSnapshot?
        var diagnostics: TransformInterpolationDiagnostics
        /// Pre-decoded transforms to avoid redundant JSON decoding in renderers.
        var interpolatedTransforms: [EntityID: SimTransform]?
    }

    private var snapshots: [WorldSnapshot] = []
    private let maxSnapshots: Int = 32
    private var lastTick: Tick?
    private var lastRewindTick: Tick?
    /// Reusable lookup buffers to avoid per-frame allocations
    private var lowerLookupBuffer: [EntityID: EntityState] = [:]
    private var upperLookupBuffer: [EntityID: EntityState] = [:]
    private var entityIDBuffer: Set<EntityID> = []

    mutating func reset() {
        snapshots.removeAll()
        lastTick = nil
        lastRewindTick = nil
        lowerLookupBuffer.removeAll(keepingCapacity: true)
        upperLookupBuffer.removeAll(keepingCapacity: true)
        entityIDBuffer.removeAll(keepingCapacity: true)
    }

    mutating func ingest(
        _ snapshot: WorldSnapshot,
        fixedTimeStep: SimTime,
        delayTicks: UInt16
    ) -> Result {
        var wasRewound = false
        if let lastTick, snapshot.tick.rawValue <= lastTick.rawValue {
            // Incoming snapshot rewinds or repeats a tick; drop newer samples so corrections propagate.
            // Use binary search + removeSubrange O(log n + k) instead of removeAll(where:) O(n)
            let splitIndex = binarySearchFirstGreaterOrEqual(tick: snapshot.tick)
            if splitIndex < snapshots.count {
                snapshots.removeSubrange(splitIndex...)
            }
            wasRewound = snapshot.tick.rawValue < lastTick.rawValue
            if wasRewound {
                lastRewindTick = snapshot.tick
            }
        }

        insert(snapshot)
        lastTick = snapshot.tick
        trimIfNeeded()

        let targetTick: Tick
        if delayTicks == 0 {
            targetTick = snapshot.tick
        } else if snapshot.tick.rawValue > UInt64(delayTicks) {
            targetTick = Tick(rawValue: snapshot.tick.rawValue - UInt64(delayTicks))
        } else {
            targetTick = snapshot.tick
        }

        let (interpolated, transforms) = interpolatedSnapshotAndTransforms(at: targetTick, fixedTimeStep: fixedTimeStep)
        let diagnostics = TransformInterpolationDiagnostics(
            appliedDelayTicks: delayTicks,
            sourceRange: sourceRange(for: targetTick),
            rewoundAfterTick: wasRewound ? lastRewindTick : nil
        )
        return Result(interpolatedSnapshot: interpolated, diagnostics: diagnostics, interpolatedTransforms: transforms)
    }

    private mutating func insert(_ snapshot: WorldSnapshot) {
        if snapshots.isEmpty {
            snapshots.append(snapshot)
            return
        }

        // Keep snapshots sorted by tick using binary search for insertion point O(log n)
        let insertionIndex = binarySearchFirstGreaterOrEqual(tick: snapshot.tick)
        snapshots.insert(snapshot, at: insertionIndex)
    }

    private mutating func trimIfNeeded() {
        let overflow = snapshots.count - maxSnapshots
        if overflow > 0 {
            // Use removeSubrange instead of removeFirst for O(k) instead of O(n)
            snapshots.removeSubrange(0..<overflow)
        }
    }

    private func sourceRange(for tick: Tick) -> ClosedRange<Tick>? {
        // Use binary search O(log n) instead of linear scan O(n)
        let lowerIndex = binarySearchLastLessOrEqual(tick: tick)
        guard lowerIndex >= 0 && lowerIndex < snapshots.count else { return nil }
        let lower = snapshots[lowerIndex]

        let upperIndex = binarySearchFirstGreaterOrEqual(tick: tick)
        guard upperIndex < snapshots.count else { return nil }
        let upper = snapshots[upperIndex]

        return lower.tick...upper.tick
    }

    private mutating func interpolatedSnapshotAndTransforms(
        at targetTick: Tick,
        fixedTimeStep: SimTime
    ) -> (WorldSnapshot?, [EntityID: SimTransform]?) {
        guard !snapshots.isEmpty else { return (nil, nil) }

        // Use binary search O(log n) instead of linear scan O(n)
        let lowerIndex = binarySearchLastLessOrEqual(tick: targetTick)
        let lower = lowerIndex >= 0 ? snapshots[lowerIndex] : snapshots[0]

        let upperIndex = binarySearchFirstGreaterOrEqual(tick: targetTick)
        let upper = upperIndex < snapshots.count ? snapshots[upperIndex] : lower

        // Use reusable buffers to avoid per-frame allocations
        fillEntityLookup(for: lower, into: &lowerLookupBuffer)
        fillEntityLookup(for: upper, into: &upperLookupBuffer)

        // Reuse entityIDBuffer set
        entityIDBuffer.removeAll(keepingCapacity: true)
        entityIDBuffer.formUnion(lowerLookupBuffer.keys)
        entityIDBuffer.formUnion(upperLookupBuffer.keys)

        let t = interpolationFactor(
            targetTick: targetTick,
            lowerTick: lower.tick,
            upperTick: upper.tick
        )

        var interpolatedEntities: [WorldSnapshot.EntityState] = []
        interpolatedEntities.reserveCapacity(entityIDBuffer.count)

        var transforms: [EntityID: SimTransform] = [:]
        transforms.reserveCapacity(entityIDBuffer.count)

        for entityID in entityIDBuffer.sorted(by: { $0.rawValue < $1.rawValue }) {
            let lowerState = lowerLookupBuffer[entityID]
            let upperState = upperLookupBuffer[entityID]
            if let (blended, transform) = blendEntityWithTransform(lower: lowerState, upper: upperState, t: t) {
                interpolatedEntities.append(blended)
                transforms[entityID] = transform
            }
        }

        let timestamp = interpolatedTimestamp(
            targetTick: targetTick,
            lower: lower,
            upper: upper,
            t: t,
            fixedTimeStep: fixedTimeStep
        )

        let snapshot = WorldSnapshot(
            tick: targetTick,
            timestamp: timestamp,
            version: max(lower.version, upper.version),
            entities: interpolatedEntities
        )
        return (snapshot, transforms)
    }

    private func interpolationFactor(targetTick: Tick, lowerTick: Tick, upperTick: Tick) -> Float {
        guard upperTick.rawValue > lowerTick.rawValue else { return 0 }
        let span = Float(upperTick.rawValue - lowerTick.rawValue)
        let offset = Float(targetTick.rawValue - lowerTick.rawValue)
        let t = offset / span
        return SimMath.clamp01(t)
    }

    private func interpolatedTimestamp(
        targetTick: Tick,
        lower: WorldSnapshot,
        upper: WorldSnapshot,
        t: Float,
        fixedTimeStep: SimTime
    ) -> SimTime {
        guard upper.tick.rawValue > lower.tick.rawValue else { return lower.timestamp }
        let lowerTime = Double(lower.timestamp.rawValue)
        let upperTime = Double(upper.timestamp.rawValue)
        let interpolated = lowerTime + (upperTime - lowerTime) * Double(t)
        // Guard against missing timestamp progression by falling back to fixed step.
        if interpolated.isFinite {
            return SimTime(rawValue: UInt64(interpolated.rounded()))
        }
        let fallback = Double(fixedTimeStep.rawValue) * Double(targetTick.rawValue - lower.tick.rawValue)
        return SimTime(rawValue: lower.timestamp.rawValue &+ UInt64(fallback.rounded()))
    }

    /// Fills a reusable lookup buffer with entity states from snapshot.
    /// Clears the buffer first, keeping capacity for reuse.
    private func fillEntityLookup(for snapshot: WorldSnapshot, into buffer: inout [EntityID: EntityState]) {
        buffer.removeAll(keepingCapacity: true)
        buffer.reserveCapacity(snapshot.entities.count)
        for entry in snapshot.entities {
            let state = EntityState(snapshotEntity: entry)
            buffer[entry.entity] = state
        }
    }

    private func blendEntityWithTransform(
        lower: EntityState?,
        upper: EntityState?,
        t: Float
    ) -> (WorldSnapshot.EntityState, SimTransform)? {
        switch (lower, upper) {
        case let (.some(lhs), .some(rhs)):
            let interpolated = lhs.interpolated(to: rhs, t: t)
            let entity = WorldSnapshot.EntityState(entity: interpolated.id, components: interpolated.makeSnapshotComponents())
            return (entity, interpolated.transform)
        case let (.some(state), .none):
            let entity = WorldSnapshot.EntityState(entity: state.id, components: state.makeSnapshotComponents())
            return (entity, state.transform)
        case let (.none, .some(state)):
            let entity = WorldSnapshot.EntityState(entity: state.id, components: state.makeSnapshotComponents())
            return (entity, state.transform)
        case (.none, .none):
            return nil
        }
    }

    // MARK: - Binary Search Helpers

    /// Binary search for the first snapshot with tick >= targetTick.
    /// Returns snapshots.count if all snapshots are older than target.
    private func binarySearchFirstGreaterOrEqual(tick targetTick: Tick) -> Int {
        var low = 0
        var high = snapshots.count
        while low < high {
            let mid = (low + high) / 2
            if snapshots[mid].tick.rawValue < targetTick.rawValue {
                low = mid + 1
            } else {
                high = mid
            }
        }
        return low
    }

    /// Binary search for the last snapshot with tick <= targetTick.
    /// Returns -1 if all snapshots are newer than target.
    private func binarySearchLastLessOrEqual(tick targetTick: Tick) -> Int {
        var low = 0
        var high = snapshots.count
        while low < high {
            let mid = (low + high) / 2
            if snapshots[mid].tick.rawValue <= targetTick.rawValue {
                low = mid + 1
            } else {
                high = mid
            }
        }
        // low is the first index > targetTick, so low-1 is the last <= targetTick
        return low - 1
    }
}
