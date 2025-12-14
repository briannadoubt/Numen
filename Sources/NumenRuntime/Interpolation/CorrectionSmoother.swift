import Foundation
import NumenCore
import NumenSimulation

// MARK: - CorrectionSmoother

/// Smooths misprediction corrections over multiple ticks to avoid visual pops.
///
/// When the server corrects a client's predicted position, instead of snapping
/// to the corrected position immediately, this smoother blends the visual
/// position toward the authoritative position over a configurable number of ticks.
///
/// ## Usage
/// ```swift
/// var smoother = CorrectionSmoother(
///     blendDurationTicks: 4,
///     positionThreshold: 0.05
/// )
///
/// // When correction received:
/// smoother.beginBlend(predicted: predicted, authoritative: authoritative, at: tick)
///
/// // Each frame:
/// if let blended = smoother.blendedSnapshot(for: currentSnapshot) {
///     render(blended)
/// } else {
///     render(currentSnapshot)
/// }
/// ```
public struct CorrectionSmoother: Sendable {
    /// Currently active blend, if any.
    private var activeBlend: Blend?

    /// Number of ticks to blend corrections over.
    public let blendDurationTicks: UInt16

    /// Position delta threshold to trigger blending (smaller deltas snap immediately).
    public let positionThreshold: Float

    /// Threshold for "large" corrections that should snap instead of blend (e.g., teleports).
    public let largeCorrectionsThreshold: Float

    // MARK: - Initialization

    /// Creates a correction smoother with the specified configuration.
    ///
    /// - Parameters:
    ///   - blendDurationTicks: Number of ticks to blend corrections over (0 = snap immediately)
    ///   - positionThreshold: Minimum position delta to trigger blending (default: 0.05)
    ///   - largeCorrectionsThreshold: Maximum delta for blending; larger corrections snap (default: 2.0m)
    public init(
        blendDurationTicks: UInt16,
        positionThreshold: Float = 0.05,
        largeCorrectionsThreshold: Float = 2.0
    ) {
        self.blendDurationTicks = blendDurationTicks
        self.positionThreshold = positionThreshold
        self.largeCorrectionsThreshold = largeCorrectionsThreshold
    }

    // MARK: - Public API

    /// Resets the smoother, clearing any active blend.
    public mutating func reset() {
        activeBlend = nil
    }

    /// Begins blending from predicted to authoritative state.
    ///
    /// Call this when a server correction is received. If the correction is
    /// small (below `positionThreshold`) or very large (above `largeCorrectionsThreshold`),
    /// no blend is started.
    ///
    /// - Parameters:
    ///   - predicted: The predicted state before correction
    ///   - authoritative: The corrected authoritative state
    ///   - tick: The tick at which the correction was received
    public mutating func beginBlend(predicted: WorldSnapshot, authoritative: WorldSnapshot, at tick: Tick) {
        guard blendDurationTicks > 0 else { return }

        let divergence = Self.calculateDivergence(predicted: predicted, authoritative: authoritative)

        // Don't blend if correction is too small
        guard divergence.maxPositionDelta > positionThreshold else { return }

        // Snap immediately if correction is too large (teleport, respawn, etc.)
        guard divergence.maxPositionDelta <= largeCorrectionsThreshold else { return }

        activeBlend = Blend(startTick: tick, from: predicted, to: authoritative)
    }

    /// Records a correction between predicted and authoritative transforms.
    ///
    /// Simpler API for single-entity corrections.
    ///
    /// - Parameters:
    ///   - predicted: The predicted transform
    ///   - authoritative: The corrected authoritative transform
    ///   - entityID: The entity being corrected
    ///   - tick: The tick at which the correction was received
    public mutating func recordCorrection(
        predicted: SimTransform,
        authoritative: SimTransform,
        entityID: EntityID,
        at tick: Tick
    ) {
        guard blendDurationTicks > 0 else { return }

        let delta = (predicted.position - authoritative.position).length

        // Don't blend if correction is too small
        guard delta > positionThreshold else { return }

        // Snap immediately if correction is too large
        guard delta <= largeCorrectionsThreshold else { return }

        // Create single-entity snapshots for blending
        let predictedState = EntityState(id: entityID, transform: predicted)
        let authoritativeState = EntityState(id: entityID, transform: authoritative)

        let predictedSnapshot = WorldSnapshot(
            tick: tick,
            timestamp: SimTime.zero,
            entities: [WorldSnapshot.EntityState(entity: entityID, components: predictedState.makeSnapshotComponents())]
        )
        let authoritativeSnapshot = WorldSnapshot(
            tick: tick,
            timestamp: SimTime.zero,
            entities: [WorldSnapshot.EntityState(entity: entityID, components: authoritativeState.makeSnapshotComponents())]
        )

        activeBlend = Blend(startTick: tick, from: predictedSnapshot, to: authoritativeSnapshot)
    }

    /// Returns a blended snapshot if a correction is actively being smoothed.
    ///
    /// - Parameter snapshot: The current frame's snapshot
    /// - Returns: A blended snapshot, or nil if no blending is needed
    public mutating func blendedSnapshot(for snapshot: WorldSnapshot) -> WorldSnapshot? {
        guard let blend = activeBlend else { return nil }

        let elapsed = snapshot.tick.rawValue &- blend.startTick.rawValue
        if elapsed >= UInt64(blendDurationTicks) {
            activeBlend = nil
            return nil
        }

        let t = Float(elapsed) / Float(blendDurationTicks)
        return blend.blended(at: t, carrying: snapshot)
    }

    /// Gets the smoothed transform for a single entity.
    ///
    /// - Parameters:
    ///   - authoritative: The current authoritative transform
    ///   - currentTick: The current tick
    /// - Returns: The smoothed visual transform
    public func smoothedTransform(authoritative: SimTransform, currentTick: Tick) -> SimTransform {
        guard let blend = activeBlend else { return authoritative }

        let elapsed = currentTick.rawValue &- blend.startTick.rawValue
        if elapsed >= UInt64(blendDurationTicks) {
            return authoritative
        }

        let t = Float(elapsed) / Float(blendDurationTicks)
        let clamped = SimMath.clamp01(t)

        // Get the original predicted transform from the blend
        guard let fromEntity = blend.from.entities.first else { return authoritative }
        let fromState = EntityState(snapshotEntity: fromEntity)
        let fromTransform = fromState.transform

        // Blend from predicted toward authoritative
        return fromTransform.interpolated(to: authoritative, t: clamped)
    }

    /// Whether a correction is currently being smoothed.
    public var isSmoothing: Bool {
        activeBlend != nil
    }

    /// Debug state for diagnostics.
    public var debugState: CorrectionSmoothingDebugState {
        CorrectionSmoothingDebugState(
            isSmoothing: isSmoothing,
            blendDurationTicks: Int(blendDurationTicks),
            elapsedTicks: activeBlend.map { Int($0.startTick.rawValue) },
            positionThreshold: positionThreshold,
            largeCorrectionsThreshold: largeCorrectionsThreshold
        )
    }

    // MARK: - Private

    private static func calculateDivergence(predicted: WorldSnapshot, authoritative: WorldSnapshot) -> Divergence {
        let predictedEntities = Dictionary(uniqueKeysWithValues: predicted.entities.map { entity in
            (entity.entity, EntityState(snapshotEntity: entity))
        })
        let authoritativeEntities = Dictionary(uniqueKeysWithValues: authoritative.entities.map { entity in
            (entity.entity, EntityState(snapshotEntity: entity))
        })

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

        return Divergence(maxPositionDelta: maxDelta)
    }
}

// MARK: - Divergence

private struct Divergence {
    var maxPositionDelta: Float
}

// MARK: - Blend

private struct Blend: Sendable {
    var startTick: Tick
    var from: WorldSnapshot
    var to: WorldSnapshot

    // Pre-computed lookups to avoid per-frame dictionary construction
    var fromLookup: [EntityID: EntityState]
    var toLookup: [EntityID: EntityState]
    var blendEntityIDs: [EntityID]

    init(startTick: Tick, from: WorldSnapshot, to: WorldSnapshot) {
        self.startTick = startTick
        self.from = from
        self.to = to
        // Pre-compute lookups once at blend start instead of every frame
        self.fromLookup = Dictionary(uniqueKeysWithValues: from.entities.map { entity in
            (entity.entity, EntityState(snapshotEntity: entity))
        })
        self.toLookup = Dictionary(uniqueKeysWithValues: to.entities.map { entity in
            (entity.entity, EntityState(snapshotEntity: entity))
        })
        self.blendEntityIDs = Set(fromLookup.keys).union(toLookup.keys).sorted(by: { $0.rawValue < $1.rawValue })
    }

    func blended(at t: Float, carrying frameSnapshot: WorldSnapshot) -> WorldSnapshot {
        let clamped = SimMath.clamp01(t)
        // Only compute frame lookup per-frame (from/to are cached)
        let frameLookup = lookup(frameSnapshot)
        // Merge frame entities with cached blend entities
        let ids = Set(blendEntityIDs).union(frameLookup.keys).sorted(by: { $0.rawValue < $1.rawValue })

        var blendedEntities: [WorldSnapshot.EntityState] = []
        blendedEntities.reserveCapacity(ids.count)

        for id in ids {
            let fromState = self.fromLookup[id]
            let toState = self.toLookup[id]
            let blended = blendEntity(frame: frameLookup[id], from: fromState, to: toState, t: clamped)
            if let blended { blendedEntities.append(blended) }
        }

        // Preserve the frame's tick/timestamp so interpolation sees forward progress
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
            // If there's no correction for this entity but it exists in the frame, pass through untouched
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

            // Clamp to avoid overshoot while preserving forward frame progress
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

// MARK: - Debug State

/// Debug information about correction smoothing state.
public struct CorrectionSmoothingDebugState: Sendable, Equatable {
    /// Whether a correction is currently being smoothed.
    public let isSmoothing: Bool

    /// Configured blend duration in ticks.
    public let blendDurationTicks: Int

    /// Ticks elapsed since blend started (if blending).
    public let elapsedTicks: Int?

    /// Position threshold for triggering blending.
    public let positionThreshold: Float

    /// Threshold for large corrections that snap instead of blend.
    public let largeCorrectionsThreshold: Float

    /// Progress through the blend (0.0-1.0), or nil if not blending.
    public var blendProgress: Float? {
        guard let elapsed = elapsedTicks, blendDurationTicks > 0 else { return nil }
        return Float(elapsed) / Float(blendDurationTicks)
    }
}
