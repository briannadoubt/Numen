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

        // Use modify-in-place pattern to avoid dictionary lookups and preserve capacity
        if commandHistory[tick] != nil {
            commandHistory[tick]!.append(contentsOf: commands)
            // Only sort if we merged multiple batches (single batch is already ordered)
            if commandHistory[tick]!.count > commands.count {
                commandHistory[tick]!.sort { lhs, rhs in
                    if lhs.tick != rhs.tick { return lhs.tick < rhs.tick }
                    if lhs.playerID != rhs.playerID { return lhs.playerID.rawValue < rhs.playerID.rawValue }
                    return lhs.issuedAt.rawValue < rhs.issuedAt.rawValue
                }
            }
        } else {
            // First batch for this tick - no sorting needed
            commandHistory[tick] = commands
        }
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
        // Use cutoff-based removal instead of sorting O(n log n) → O(n)
        let cutoff = tick.rawValue > UInt64(config.reconciliationLookbackTicks)
            ? Tick(rawValue: tick.rawValue - UInt64(config.reconciliationLookbackTicks))
            : .zero
        for key in history.keys where key < cutoff {
            history.removeValue(forKey: key)
        }
    }

    private mutating func trimCommandHistory(anchoringAt tick: Tick) {
        let cutoff = tick.rawValue > UInt64(config.reconciliationLookbackTicks)
            ? Tick(rawValue: tick.rawValue - UInt64(config.reconciliationLookbackTicks))
            : .zero
        // Use removeValue in loop instead of filter to avoid creating new dictionary
        for key in commandHistory.keys where key < cutoff {
            commandHistory.removeValue(forKey: key)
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

        // Build lookup only for authoritative (smaller allocation)
        // Then iterate predicted and check against authoritative
        var authoritativeLookup: [EntityID: EntityState] = [:]
        authoritativeLookup.reserveCapacity(authoritative.entities.count)
        for entity in authoritative.entities {
            authoritativeLookup[entity.entity] = EntityState(snapshotEntity: entity)
        }

        var maxDelta: Float = 0
        // Only iterate predicted entities - we only care about entities in both
        for entity in predicted.entities {
            guard let authoritativeState = authoritativeLookup[entity.entity] else { continue }
            let predictedState = EntityState(snapshotEntity: entity)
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
}

// CorrectionSmoother is now defined in Interpolation/CorrectionSmoother.swift
