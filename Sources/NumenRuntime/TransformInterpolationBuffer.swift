import Foundation
import NumenCore
import NumenSimulation

/// Shared transform interpolation buffer that smooths authoritative snapshots for renderer consumers.
/// Keeps renderer layers thin by producing interpolated snapshots and lightweight diagnostics.
struct TransformInterpolationBuffer {
    struct Result {
        var interpolatedSnapshot: WorldSnapshot?
        var diagnostics: TransformInterpolationDiagnostics
    }

    private var snapshots: [WorldSnapshot] = []
    private let maxSnapshots: Int = 32
    private var lastTick: Tick?
    private var lastRewindTick: Tick?

    mutating func reset() {
        snapshots.removeAll()
        lastTick = nil
        lastRewindTick = nil
    }

    mutating func ingest(
        _ snapshot: WorldSnapshot,
        fixedTimeStep: SimTime,
        delayTicks: UInt16
    ) -> Result {
        var wasRewound = false
        if let lastTick, snapshot.tick.rawValue <= lastTick.rawValue {
            // Incoming snapshot rewinds or repeats a tick; drop newer samples so corrections propagate.
            snapshots.removeAll(where: { $0.tick.rawValue >= snapshot.tick.rawValue })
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

        let interpolated = interpolatedSnapshot(at: targetTick, fixedTimeStep: fixedTimeStep)
        let diagnostics = TransformInterpolationDiagnostics(
            appliedDelayTicks: delayTicks,
            sourceRange: sourceRange(for: targetTick),
            rewoundAfterTick: wasRewound ? lastRewindTick : nil
        )
        return Result(interpolatedSnapshot: interpolated, diagnostics: diagnostics)
    }

    private mutating func insert(_ snapshot: WorldSnapshot) {
        if snapshots.isEmpty {
            snapshots.append(snapshot)
            return
        }

        // Keep snapshots sorted by tick to make range queries deterministic.
        var insertionIndex = snapshots.endIndex
        for (index, existing) in snapshots.enumerated() where snapshot.tick.rawValue < existing.tick.rawValue {
            insertionIndex = index
            break
        }
        snapshots.insert(snapshot, at: insertionIndex)
    }

    private mutating func trimIfNeeded() {
        let overflow = snapshots.count - maxSnapshots
        if overflow > 0 {
            snapshots.removeFirst(overflow)
        }
    }

    private func sourceRange(for tick: Tick) -> ClosedRange<Tick>? {
        guard let lower = snapshots.last(where: { $0.tick.rawValue <= tick.rawValue }) else {
            return nil
        }
        guard let upper = snapshots.first(where: { $0.tick.rawValue >= tick.rawValue }) else {
            return nil
        }
        return lower.tick...upper.tick
    }

    private func interpolatedSnapshot(at targetTick: Tick, fixedTimeStep: SimTime) -> WorldSnapshot? {
        guard let lower = snapshots.last(where: { $0.tick.rawValue <= targetTick.rawValue }) ?? snapshots.first else {
            return nil
        }

        let upper = snapshots.first(where: { $0.tick.rawValue >= targetTick.rawValue }) ?? lower

        let lowerEntities = entityLookup(for: lower)
        let upperEntities = entityLookup(for: upper)
        let allEntityIDs = Set(lowerEntities.keys).union(upperEntities.keys)

        let t = interpolationFactor(
            targetTick: targetTick,
            lowerTick: lower.tick,
            upperTick: upper.tick
        )

        var interpolatedEntities: [WorldSnapshot.EntityState] = []
        interpolatedEntities.reserveCapacity(allEntityIDs.count)

        for entityID in allEntityIDs.sorted(by: { $0.rawValue < $1.rawValue }) {
            let lowerState = lowerEntities[entityID]
            let upperState = upperEntities[entityID]
            if let blended = blendEntity(lower: lowerState, upper: upperState, t: t) {
                interpolatedEntities.append(blended)
            }
        }

        let timestamp = interpolatedTimestamp(
            targetTick: targetTick,
            lower: lower,
            upper: upper,
            t: t,
            fixedTimeStep: fixedTimeStep
        )

        return WorldSnapshot(
            tick: targetTick,
            timestamp: timestamp,
            version: max(lower.version, upper.version),
            entities: interpolatedEntities
        )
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

    private func entityLookup(for snapshot: WorldSnapshot) -> [EntityID: EntityState] {
        var lookup: [EntityID: EntityState] = [:]
        lookup.reserveCapacity(snapshot.entities.count)
        for entry in snapshot.entities {
            let state = EntityState(snapshotEntity: entry)
            lookup[entry.entity] = state
        }
        return lookup
    }

    private func blendEntity(
        lower: EntityState?,
        upper: EntityState?,
        t: Float
    ) -> WorldSnapshot.EntityState? {
        switch (lower, upper) {
        case let (.some(lhs), .some(rhs)):
            let interpolated = lhs.interpolated(to: rhs, t: t)
            return WorldSnapshot.EntityState(entity: interpolated.id, components: interpolated.makeSnapshotComponents())
        case let (.some(state), .none):
            return WorldSnapshot.EntityState(entity: state.id, components: state.makeSnapshotComponents())
        case let (.none, .some(state)):
            return WorldSnapshot.EntityState(entity: state.id, components: state.makeSnapshotComponents())
        case (.none, .none):
            return nil
        }
    }
}
