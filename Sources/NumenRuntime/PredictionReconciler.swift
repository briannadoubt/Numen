import Foundation
import NumenCore
import NumenSimulation

struct PredictionReconciler {
    struct Result {
        var world: WorldState
        var appliedCorrection: Bool
    }

    private var history: [Tick: WorldSnapshot] = [:]
    private var commandHistory: [Tick: [PlayerCommand]] = [:]
    private var latestAuthoritativeTick: Tick?
    private var hasRemoteAuthority: Bool = false
    private var smoothing: CorrectionSmoother
    private let config: PredictionConfiguration

    init(configuration: PredictionConfiguration) {
        self.config = configuration
        self.smoothing = CorrectionSmoother(
            blendDurationTicks: configuration.correctionSmoothingTicks,
            positionThreshold: configuration.correctionPositionThreshold
        )
    }

    mutating func reset() {
        history.removeAll()
        commandHistory.removeAll()
        latestAuthoritativeTick = nil
        hasRemoteAuthority = false
        smoothing.reset()
    }

    mutating func recordCommands(_ commands: [PlayerCommand], for tick: Tick) {
        guard config.isPredictionEnabled else { return }
        guard !commands.isEmpty else { return }
        var merged = commandHistory[tick] ?? []
        merged.append(contentsOf: commands)
        merged.sort { lhs, rhs in
            if lhs.tick != rhs.tick { return lhs.tick < rhs.tick }
            if lhs.playerID != rhs.playerID { return lhs.playerID.rawValue < rhs.playerID.rawValue }
            return lhs.issuedAt.rawValue < rhs.issuedAt.rawValue
        }
        commandHistory[tick] = merged
        trimCommandHistory(anchoringAt: tick)
    }

    mutating func recordPredictedSnapshot(_ snapshot: WorldSnapshot) {
        guard config.isPredictionEnabled else { return }
        history[snapshot.tick] = snapshot
        trimHistory(anchoringAt: snapshot.tick)
    }

    mutating func reconcile(
        with authoritative: WorldSnapshot,
        targetTick: Tick,
        parameters: WorldState.Parameters
    ) -> Result {
        latestAuthoritativeTick = authoritative.tick
        hasRemoteAuthority = true

        guard config.isPredictionEnabled, config.allowsStateReconciliation else {
            var world = WorldState(parameters: parameters)
            world.overwrite(with: authoritative)
            history[authoritative.tick] = authoritative
            return Result(world: world, appliedCorrection: true)
        }

        let predicted = history[authoritative.tick]
        let divergence = SnapshotDivergence(predicted: predicted, authoritative: authoritative)
        let needsCorrection = predicted == nil || divergence.exceeds(positionThreshold: config.correctionPositionThreshold)

        var world = WorldState(parameters: parameters)
        world.overwrite(with: authoritative)

        if needsCorrection {
            smoothing.beginBlend(predicted: predicted ?? authoritative, authoritative: authoritative, at: authoritative.tick)
        }

        if targetTick > authoritative.tick {
            world = replay(from: world, startTick: authoritative.tick, targetTick: targetTick)
        }

        history[authoritative.tick] = authoritative
        trimHistory(anchoringAt: authoritative.tick)
        trimCommandHistory(anchoringAt: authoritative.tick)

        return Result(world: world, appliedCorrection: needsCorrection)
    }

    mutating func blendedSnapshot(ifNeededFor snapshot: WorldSnapshot) -> WorldSnapshot? {
        smoothing.blendedSnapshot(for: snapshot)
    }

    func provenance(for tick: Tick, authorityMode: EngineAuthorityMode) -> RendererFrame.Provenance {
        guard config.isPredictionEnabled else { return .authoritative }
        guard hasRemoteAuthority else { return .authoritative }
        guard let lastAuthoritativeTick = latestAuthoritativeTick else { return .predicted }
        if tick > lastAuthoritativeTick {
            return .predicted
        }
        return .authoritative
    }

    mutating func markAuthoritativeProgress(upTo tick: Tick) {
        latestAuthoritativeTick = max(latestAuthoritativeTick ?? tick, tick)
    }

    // MARK: - Private helpers

    private mutating func replay(from authoritative: WorldState, startTick: Tick, targetTick: Tick) -> WorldState {
        var world = authoritative
        var nextTick = startTick
        while nextTick < targetTick {
            if let commands = commandHistory[nextTick] {
                InputApplication.apply(commands, to: &world)
            }
            world.advanceTick(timeDelta: world.parameters.fixedTimeStep)
            recordPredictedSnapshot(world.makeSnapshot())
            nextTick = world.tick
        }
        return world
    }

    private mutating func trimHistory(anchoringAt tick: Tick) {
        let maxEntries = Int(max(config.maxPredictionTicks, config.reconciliationLookbackTicks)) + 4
        if history.count <= maxEntries { return }
        let sorted = history.keys.sorted(by: { $0.rawValue < $1.rawValue })
        let overflow = history.count - maxEntries
        for key in sorted.prefix(overflow) where key.rawValue + UInt64(config.reconciliationLookbackTicks) < tick.rawValue {
            history.removeValue(forKey: key)
        }
    }

    private mutating func trimCommandHistory(anchoringAt tick: Tick) {
        let cutoff = tick.rawValue > UInt64(config.reconciliationLookbackTicks)
            ? Tick(rawValue: tick.rawValue - UInt64(config.reconciliationLookbackTicks))
            : .zero
        commandHistory = commandHistory.filter { entry in
            entry.key >= cutoff
        }
    }
}

private struct SnapshotDivergence {
    var maxPositionDelta: Float

    init(predicted: WorldSnapshot?, authoritative: WorldSnapshot) {
        guard let predicted else {
            self.maxPositionDelta = .greatestFiniteMagnitude
            return
        }

        let predictedEntities = Self.lookup(predicted)
        let authoritativeEntities = Self.lookup(authoritative)
        let allIDs = Set(predictedEntities.keys).union(authoritativeEntities.keys)

        var maxDelta: Float = 0
        for id in allIDs {
            let predictedState = predictedEntities[id]
            let authoritativeState = authoritativeEntities[id]
            guard let predictedState, let authoritativeState else { continue }
            let delta = (predictedState.transform.position - authoritativeState.transform.position).length
            if delta > maxDelta {
                maxDelta = delta
            }
        }
        self.maxPositionDelta = maxDelta
    }

    func exceeds(positionThreshold: Float) -> Bool {
        maxPositionDelta > positionThreshold
    }

    private static func lookup(_ snapshot: WorldSnapshot) -> [EntityID: EntityState] {
        Dictionary(uniqueKeysWithValues: snapshot.entities.map { entity in
            (entity.entity, EntityState(snapshotEntity: entity))
        })
    }
}

private struct CorrectionSmoother {
    private var activeBlend: Blend?
    private let blendDurationTicks: UInt16
    private let positionThreshold: Float

    init(blendDurationTicks: UInt16, positionThreshold: Float) {
        self.blendDurationTicks = blendDurationTicks
        self.positionThreshold = positionThreshold
    }

    mutating func reset() {
        activeBlend = nil
    }

    mutating func beginBlend(predicted: WorldSnapshot, authoritative: WorldSnapshot, at tick: Tick) {
        guard blendDurationTicks > 0 else { return }
        let divergence = SnapshotDivergence(predicted: predicted, authoritative: authoritative)
        guard divergence.exceeds(positionThreshold: positionThreshold) else { return }
        activeBlend = Blend(startTick: tick, from: predicted, to: authoritative)
    }

    mutating func blendedSnapshot(for snapshot: WorldSnapshot) -> WorldSnapshot? {
        guard let blend = activeBlend else { return nil }
        let elapsed = snapshot.tick.rawValue &- blend.startTick.rawValue
        if elapsed >= UInt64(blendDurationTicks) {
            activeBlend = nil
            return nil
        }
        let t = Float(elapsed) / Float(blendDurationTicks)
        // Keep ticks/timestamps monotonic for the renderer while easing positions toward authority.
        return blend.blended(at: t, carrying: snapshot)
    }

    private struct Blend {
        var startTick: Tick
        var from: WorldSnapshot
        var to: WorldSnapshot

        func blended(at t: Float, carrying frameSnapshot: WorldSnapshot) -> WorldSnapshot {
            let clamped = SimMath.clamp01(t)
            let fromLookup = lookup(from)
            let toLookup = lookup(to)
            let frameLookup = lookup(frameSnapshot)
            let ids = Set(fromLookup.keys)
                .union(toLookup.keys)
                .union(frameLookup.keys)
                .sorted(by: { $0.rawValue < $1.rawValue })

            var blendedEntities: [WorldSnapshot.EntityState] = []
            blendedEntities.reserveCapacity(ids.count)

            for id in ids {
                let fromState = fromLookup[id]
                let toState = toLookup[id]
                let blended = blendEntity(frame: frameLookup[id], from: fromState, to: toState, t: clamped)
                if let blended { blendedEntities.append(blended) }
            }

            // Preserve the frame's tick/timestamp so TransformInterpolationBuffer sees forward progress.
            return WorldSnapshot(
                tick: frameSnapshot.tick,
                timestamp: frameSnapshot.timestamp,
                version: max(from.version, to.version),
                entities: blendedEntities
            )
        }

        private func lookup(_ snapshot: WorldSnapshot) -> [EntityID: EntityState] {
            Dictionary(uniqueKeysWithValues: snapshot.entities.map { entity in
                (entity.entity, EntityState(snapshotEntity: entity))
            })
        }

        private func blendEntity(frame: EntityState?, from: EntityState?, to: EntityState?, t: Float) -> WorldSnapshot.EntityState? {
            let blendedCorrection: EntityState?
            switch (from, to) {
            case let (.some(lhs), .some(rhs)):
                blendedCorrection = lhs.interpolated(to: rhs, t: t)
            case let (.some(state), .none):
                blendedCorrection = state
            case let (.none, .some(state)):
                blendedCorrection = state
            case (.none, .none):
                blendedCorrection = nil
            }

            guard let blendedCorrection else {
                // If there's no correction for this entity but it exists in the current frame, pass it through untouched.
                if let frameState = frame {
                    return WorldSnapshot.EntityState(entity: frameState.id, components: frameState.makeSnapshotComponents())
                }
                return nil
            }
            if var frameState = frame, let from {
                let originalFramePos = frameState.transform.position
                let correctionDelta = blendedCorrection.transform.position - from.transform.position
                let rotationDelta = blendedCorrection.transform.rotation - from.transform.rotation
                let scaleDelta = blendedCorrection.transform.scale - from.transform.scale

                frameState.transform.position = frameState.transform.position + correctionDelta
                frameState.transform.rotation = frameState.transform.rotation.adding(rotationDelta)
                frameState.transform.scale = frameState.transform.scale + scaleDelta

                // Clamp to avoid overshoot while preserving forward frame progress (don't move behind the frame's pre-correction position).
                let candidatePos = frameState.transform.position
                let minPos = SimVec3(
                    x: min(originalFramePos.x, candidatePos.x),
                    y: min(originalFramePos.y, candidatePos.y),
                    z: min(originalFramePos.z, candidatePos.z)
                )
                let maxPos = SimVec3(
                    x: max(originalFramePos.x, candidatePos.x),
                    y: max(originalFramePos.y, candidatePos.y),
                    z: max(originalFramePos.z, candidatePos.z)
                )
                frameState.transform.position = candidatePos.clamped(min: minPos, max: maxPos)

                return WorldSnapshot.EntityState(entity: frameState.id, components: frameState.makeSnapshotComponents())
            }

            return WorldSnapshot.EntityState(entity: blendedCorrection.id, components: blendedCorrection.makeSnapshotComponents())
        }
    }
}
