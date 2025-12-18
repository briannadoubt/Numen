import Foundation
import NumenCore
import NumenSimulation

/// Shared transform interpolation buffer that smooths authoritative snapshots for renderer consumers.
/// Keeps renderer layers thin by producing interpolated snapshots and lightweight diagnostics.
struct TransformInterpolationBuffer {
    struct Result {
        var diagnostics: TransformInterpolationDiagnostics
        /// Pre-decoded transforms to avoid redundant JSON decoding in renderers.
        var interpolatedTransforms: [EntityID: SimTransform]?
        /// Pre-decoded interpolated entities - avoids JSON re-encoding overhead.
        var interpolatedEntities: [EntityID: EntityState]?
        /// Interpolation metadata for building WorldSnapshot if needed.
        var interpolationMeta: InterpolationMetadata?
    }

    /// Cached snapshot with pre-decoded entity states.
    private struct CachedSnapshot {
        let raw: WorldSnapshot
        let entities: [EntityID: EntityState]
    }

    private var snapshots: [CachedSnapshot] = []
    private let maxSnapshots: Int = 32
    private var lastTick: Tick?
    private var lastRewindTick: Tick?
    /// Reusable buffer for entity ID collection
    private var entityIDBuffer: Set<EntityID> = []

    mutating func reset() {
        snapshots.removeAll()
        lastTick = nil
        lastRewindTick = nil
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

        // Decode entities ONCE at ingest time instead of every frame
        let cached = CachedSnapshot(raw: snapshot, entities: decodeEntities(from: snapshot))
        insert(cached)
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

        let interpolationResult = interpolateEntities(at: targetTick, fixedTimeStep: fixedTimeStep)
        let diagnostics = TransformInterpolationDiagnostics(
            appliedDelayTicks: delayTicks,
            sourceRange: sourceRange(for: targetTick),
            rewoundAfterTick: wasRewound ? lastRewindTick : nil
        )
        return Result(
            diagnostics: diagnostics,
            interpolatedTransforms: interpolationResult.transforms,
            interpolatedEntities: interpolationResult.entities,
            interpolationMeta: interpolationResult.meta
        )
    }

    /// Decodes all entity states from a snapshot. Called once per snapshot at ingest time.
    private func decodeEntities(from snapshot: WorldSnapshot) -> [EntityID: EntityState] {
        var result: [EntityID: EntityState] = [:]
        result.reserveCapacity(snapshot.entities.count)
        for entry in snapshot.entities {
            result[entry.entity] = EntityState(snapshotEntity: entry)
        }
        return result
    }

    private mutating func insert(_ cached: CachedSnapshot) {
        if snapshots.isEmpty {
            snapshots.append(cached)
            return
        }

        // Keep snapshots sorted by tick using binary search for insertion point O(log n)
        let insertionIndex = binarySearchFirstGreaterOrEqual(tick: cached.raw.tick)
        snapshots.insert(cached, at: insertionIndex)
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
        let lower = snapshots[lowerIndex].raw

        let upperIndex = binarySearchFirstGreaterOrEqual(tick: tick)
        guard upperIndex < snapshots.count else { return nil }
        let upper = snapshots[upperIndex].raw

        return lower.tick...upper.tick
    }

    /// Result of entity interpolation - returns decoded entities directly without JSON re-encoding.
    private struct InterpolationResult {
        var entities: [EntityID: EntityState]?
        var transforms: [EntityID: SimTransform]?
        var meta: InterpolationMetadata?
    }

    /// Interpolates entities between cached snapshots.
    /// Returns decoded EntityStates directly - NO JSON re-encoding.
    private mutating func interpolateEntities(
        at targetTick: Tick,
        fixedTimeStep: SimTime
    ) -> InterpolationResult {
        guard !snapshots.isEmpty else {
            return InterpolationResult(entities: nil, transforms: nil, meta: nil)
        }

        // Use binary search O(log n) instead of linear scan O(n)
        let lowerIndex = binarySearchLastLessOrEqual(tick: targetTick)
        let lowerCached = lowerIndex >= 0 ? snapshots[lowerIndex] : snapshots[0]

        let upperIndex = binarySearchFirstGreaterOrEqual(tick: targetTick)
        let upperCached = upperIndex < snapshots.count ? snapshots[upperIndex] : lowerCached

        // Use pre-decoded entities from cache - NO JSON decoding here!
        let lowerEntities = lowerCached.entities
        let upperEntities = upperCached.entities

        // Collect all entity IDs
        entityIDBuffer.removeAll(keepingCapacity: true)
        entityIDBuffer.formUnion(lowerEntities.keys)
        entityIDBuffer.formUnion(upperEntities.keys)

        let t = interpolationFactor(
            targetTick: targetTick,
            lowerTick: lowerCached.raw.tick,
            upperTick: upperCached.raw.tick
        )

        var interpolatedEntities: [EntityID: EntityState] = [:]
        interpolatedEntities.reserveCapacity(entityIDBuffer.count)

        var transforms: [EntityID: SimTransform] = [:]
        transforms.reserveCapacity(entityIDBuffer.count)

        for entityID in entityIDBuffer {
            let lowerState = lowerEntities[entityID]
            let upperState = upperEntities[entityID]
            if let blended = blendEntity(lower: lowerState, upper: upperState, t: t) {
                interpolatedEntities[entityID] = blended
                transforms[entityID] = blended.transform
            }
        }

        let timestamp = interpolatedTimestamp(
            targetTick: targetTick,
            lower: lowerCached.raw,
            upper: upperCached.raw,
            t: t,
            fixedTimeStep: fixedTimeStep
        )

        let meta = InterpolationMetadata(
            tick: targetTick,
            timestamp: timestamp,
            version: max(lowerCached.raw.version, upperCached.raw.version)
        )

        return InterpolationResult(entities: interpolatedEntities, transforms: transforms, meta: meta)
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

    /// Blends two entity states. Returns decoded EntityState directly - NO JSON re-encoding.
    private func blendEntity(
        lower: EntityState?,
        upper: EntityState?,
        t: Float
    ) -> EntityState? {
        switch (lower, upper) {
        case let (.some(lhs), .some(rhs)):
            return lhs.interpolated(to: rhs, t: t)
        case let (.some(state), .none):
            return state
        case let (.none, .some(state)):
            return state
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
            if snapshots[mid].raw.tick.rawValue < targetTick.rawValue {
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
            if snapshots[mid].raw.tick.rawValue <= targetTick.rawValue {
                low = mid + 1
            } else {
                high = mid
            }
        }
        // low is the first index > targetTick, so low-1 is the last <= targetTick
        return low - 1
    }
}
