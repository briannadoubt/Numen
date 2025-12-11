import Foundation
import NumenCore
import NumenSimulation

// MARK: - InterpolationMode

/// Describes the current state of entity interpolation.
///
/// When network conditions are good, entities are smoothly interpolated between
/// known snapshots. When snapshots are delayed, extrapolation kicks in to
/// maintain visual continuity.
public enum InterpolationMode: Sendable, Equatable {
    /// Normal interpolation between two known snapshots.
    /// - Parameter alpha: Interpolation factor (0.0 = from, 1.0 = to)
    case interpolating(alpha: Float)

    /// Extrapolating beyond the latest known snapshot.
    /// - Parameter beyondTicks: How many ticks past the latest snapshot
    case extrapolating(beyondTicks: Int)

    /// Stale state - beyond the extrapolation limit.
    /// Entity is frozen at last known position.
    /// - Parameter staleTicks: How many ticks past the extrapolation limit
    case stale(staleTicks: Int)

    /// Whether the entity is being extrapolated or stale (network issues).
    public var isExtrapolating: Bool {
        switch self {
        case .interpolating: return false
        case .extrapolating, .stale: return true
        }
    }

    /// Whether the entity is frozen due to stale data.
    public var isStale: Bool {
        if case .stale = self { return true }
        return false
    }
}

// MARK: - ExtrapolationResult

/// Result of entity state query with interpolation/extrapolation mode.
public struct ExtrapolationResult: Sendable {
    /// The computed entity state.
    public let state: EntityState

    /// How the state was computed.
    public let mode: InterpolationMode

    /// The entity ID.
    public var id: EntityID { state.id }

    public init(state: EntityState, mode: InterpolationMode) {
        self.state = state
        self.mode = mode
    }
}

// MARK: - EntityState Extrapolation Extension

extension EntityState {
    /// Extrapolates this entity state forward in time based on velocity.
    ///
    /// Uses linear extrapolation with the current velocity. For short durations
    /// (< 100ms), this provides reasonable visual continuity during network hiccups.
    ///
    /// - Parameters:
    ///   - ticks: Number of ticks to extrapolate forward
    ///   - tickDuration: Duration of a single tick
    /// - Returns: A new EntityState with extrapolated position
    public func extrapolated(ticks: Int, tickDuration: SimTime) -> EntityState {
        guard ticks > 0 else { return self }

        let dt = Float(ticks) * Float(tickDuration.rawValue) / 1_000_000.0  // Convert micros to seconds

        // Extrapolate position based on velocity
        let velocity = kinematics.linearVelocity
        let newPosition = SimVec3(
            x: transform.position.x + velocity.x * dt,
            y: transform.position.y + velocity.y * dt,
            z: transform.position.z + velocity.z * dt
        )

        // For rotation, use angular velocity if significant
        var newRotation = transform.rotation
        let angVel = kinematics.angularVelocity
        if abs(angVel.radians) > 0.001 {
            // Simple angular extrapolation (yaw only, around Y axis)
            let deltaAngle = angVel.radians * dt
            newRotation = SimAngle(radians: newRotation.radians + deltaAngle)
        }

        return EntityState(
            id: id,
            transform: SimTransform(position: newPosition, rotation: newRotation, scale: transform.scale),
            kinematics: kinematics,
            attributes: attributes,
            flags: flags,
            controllingPlayer: controllingPlayer
        )
    }
}

// MARK: - InterpolationPair Extrapolation Extensions

extension InterpolationPair {
    /// Returns an entity state with extrapolation support.
    ///
    /// If the render time is beyond the `to` snapshot, extrapolates forward.
    /// If beyond the extrapolation limit, returns stale state.
    ///
    /// - Parameters:
    ///   - id: The entity ID to query
    ///   - renderTime: The target render time
    ///   - tickDuration: Duration of a single tick
    ///   - maxExtrapolationTicks: Maximum ticks to extrapolate (default: 6)
    /// - Returns: The entity state with mode, or nil if entity doesn't exist
    public func entityState(
        for id: EntityID,
        renderTime: SimTime,
        tickDuration: SimTime,
        maxExtrapolationTicks: Int = 6
    ) -> ExtrapolationResult? {
        // First, try normal interpolation
        guard let interpolated = interpolate(entity: id) else {
            return nil
        }

        // Check if we need extrapolation
        let toTimestamp = to.timestamp
        if renderTime.rawValue <= toTimestamp.rawValue {
            // Normal interpolation
            return ExtrapolationResult(state: interpolated, mode: .interpolating(alpha: alpha))
        }

        // We need to extrapolate
        let beyondNanos = renderTime.rawValue - toTimestamp.rawValue
        let beyondTicks = Int(beyondNanos / tickDuration.rawValue)

        if beyondTicks <= maxExtrapolationTicks {
            // Extrapolate using the latest known state
            let extrapolated = interpolated.extrapolated(ticks: beyondTicks, tickDuration: tickDuration)
            return ExtrapolationResult(state: extrapolated, mode: .extrapolating(beyondTicks: beyondTicks))
        } else {
            // Beyond extrapolation limit - return stale state
            let staleTicks = beyondTicks - maxExtrapolationTicks
            return ExtrapolationResult(state: interpolated, mode: .stale(staleTicks: staleTicks))
        }
    }

    /// Returns all entity states with extrapolation support.
    ///
    /// - Parameters:
    ///   - renderTime: The target render time
    ///   - tickDuration: Duration of a single tick
    ///   - maxExtrapolationTicks: Maximum ticks to extrapolate (default: 6)
    /// - Returns: Array of entity states with their modes
    public func allEntityStates(
        renderTime: SimTime,
        tickDuration: SimTime,
        maxExtrapolationTicks: Int = 6
    ) -> [ExtrapolationResult] {
        let interpolatedEntities = self.interpolatedEntities()

        // Check if we need extrapolation for any entities
        let toTimestamp = to.timestamp
        if renderTime.rawValue <= toTimestamp.rawValue {
            // All normal interpolation
            return interpolatedEntities.map {
                ExtrapolationResult(state: $0, mode: .interpolating(alpha: alpha))
            }
        }

        // Need extrapolation - compute for each entity
        let beyondNanos = renderTime.rawValue - toTimestamp.rawValue
        let beyondTicks = Int(beyondNanos / tickDuration.rawValue)

        if beyondTicks <= maxExtrapolationTicks {
            // Extrapolate all entities
            return interpolatedEntities.map { entity in
                let extrapolated = entity.extrapolated(ticks: beyondTicks, tickDuration: tickDuration)
                return ExtrapolationResult(state: extrapolated, mode: .extrapolating(beyondTicks: beyondTicks))
            }
        } else {
            // Beyond extrapolation limit
            let staleTicks = beyondTicks - maxExtrapolationTicks
            return interpolatedEntities.map {
                ExtrapolationResult(state: $0, mode: .stale(staleTicks: staleTicks))
            }
        }
    }
}

// MARK: - SnapshotBuffer Extrapolation Extensions

extension SnapshotBuffer {
    /// Returns the interpolation mode for the given render time.
    ///
    /// - Parameters:
    ///   - renderTime: The target render time
    ///   - tickDuration: Duration of a single tick
    ///   - maxExtrapolationTicks: Maximum ticks to extrapolate (default: 6)
    /// - Returns: The current interpolation mode
    public func interpolationMode(
        for renderTime: SimTime,
        tickDuration: SimTime,
        maxExtrapolationTicks: Int = 6
    ) -> InterpolationMode {
        guard let pair = snapshots(for: renderTime) else {
            return .stale(staleTicks: 0)
        }

        let toTimestamp = pair.to.timestamp
        if renderTime.rawValue <= toTimestamp.rawValue {
            return .interpolating(alpha: pair.alpha)
        }

        let beyondNanos = renderTime.rawValue - toTimestamp.rawValue
        let beyondTicks = Int(beyondNanos / tickDuration.rawValue)

        if beyondTicks <= maxExtrapolationTicks {
            return .extrapolating(beyondTicks: beyondTicks)
        } else {
            return .stale(staleTicks: beyondTicks - maxExtrapolationTicks)
        }
    }

    /// Returns an entity state for the given render time, with extrapolation if needed.
    ///
    /// - Parameters:
    ///   - id: The entity ID to query
    ///   - renderTime: The target render time
    ///   - tickDuration: Duration of a single tick
    ///   - maxExtrapolationTicks: Maximum ticks to extrapolate (default: 6)
    /// - Returns: The entity state with mode, or nil if entity doesn't exist
    public func entityState(
        for id: EntityID,
        at renderTime: SimTime,
        tickDuration: SimTime,
        maxExtrapolationTicks: Int = 6
    ) -> ExtrapolationResult? {
        guard let pair = snapshots(for: renderTime) else {
            return nil
        }

        return pair.entityState(
            for: id,
            renderTime: renderTime,
            tickDuration: tickDuration,
            maxExtrapolationTicks: maxExtrapolationTicks
        )
    }
}

// MARK: - ExtrapolationDebugState

/// Debug information about extrapolation state.
public struct ExtrapolationDebugState: Sendable, Equatable {
    /// Current interpolation mode.
    public let mode: InterpolationMode

    /// Number of entities currently being extrapolated.
    public let extrapolatingCount: Int

    /// Number of entities in stale state.
    public let staleCount: Int

    /// Total entities being tracked.
    public let totalCount: Int

    /// Whether any extrapolation is occurring.
    public var hasExtrapolation: Bool {
        mode.isExtrapolating
    }

    /// Whether any entities are stale.
    public var hasStaleEntities: Bool {
        staleCount > 0
    }

    public init(
        mode: InterpolationMode,
        extrapolatingCount: Int = 0,
        staleCount: Int = 0,
        totalCount: Int = 0
    ) {
        self.mode = mode
        self.extrapolatingCount = extrapolatingCount
        self.staleCount = staleCount
        self.totalCount = totalCount
    }
}
