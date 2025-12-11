import Foundation
import NumenCore

// MARK: - RewindQuery

/// Provides a clean API for querying historical world state for lag compensation.
///
/// ## Usage
/// ```swift
/// let rewindQuery = RewindQuery(history: worldStateHistory)
///
/// // Check if historical state is available
/// guard rewindQuery.isAvailable(tick: clientTick) else {
///     // Fall back to current state
///     return
/// }
///
/// // Query single entity transform
/// if let transform = rewindQuery.transform(targetID, at: clientTick) {
///     // Use historical position for hit detection
/// }
///
/// // Batch query for multiple entities
/// let states = rewindQuery.entities([id1, id2, id3], at: clientTick)
/// ```
public struct RewindQuery: Sendable {
    /// The underlying world state history.
    private let history: WorldStateHistory

    /// Creates a rewind query from a world state history.
    public init(history: WorldStateHistory) {
        self.history = history
    }

    // MARK: - Availability

    /// Returns whether the specified tick is available in history.
    public func isAvailable(tick: Tick) -> Bool {
        history.contains(tick: tick)
    }

    /// Returns the range of ticks available in history.
    public var availableTickRange: ClosedRange<Tick>? {
        history.tickRange
    }

    // MARK: - Single Entity Queries

    /// Returns the entity state at the specified tick.
    ///
    /// - Parameters:
    ///   - id: The entity ID to query
    ///   - tick: The historical tick to query
    /// - Returns: The entity state, or nil if not found or tick unavailable
    public func entity(_ id: EntityID, at tick: Tick) -> EntityState? {
        history.entity(id, at: tick)
    }

    /// Returns the entity transform at the specified tick.
    ///
    /// This is the most common query for lag-compensated hit detection.
    ///
    /// - Parameters:
    ///   - id: The entity ID to query
    ///   - tick: The historical tick to query
    /// - Returns: The entity transform, or nil if not found or tick unavailable
    public func transform(_ id: EntityID, at tick: Tick) -> SimTransform? {
        history.transform(for: id, at: tick)
    }

    /// Returns the full world state at the specified tick.
    ///
    /// - Parameter tick: The historical tick to query
    /// - Returns: The world state, or nil if tick unavailable
    public func worldState(at tick: Tick) -> WorldState? {
        history.worldState(at: tick)
    }

    // MARK: - Batch Queries

    /// Returns entity states for multiple entities at the specified tick.
    ///
    /// More efficient than individual queries when checking multiple potential targets.
    ///
    /// - Parameters:
    ///   - ids: The entity IDs to query
    ///   - tick: The historical tick to query
    /// - Returns: Dictionary of entity ID to state (missing entities omitted)
    public func entities(_ ids: [EntityID], at tick: Tick) -> [EntityID: EntityState] {
        guard let state = history.worldState(at: tick) else {
            return [:]
        }

        var result: [EntityID: EntityState] = [:]
        result.reserveCapacity(ids.count)

        for id in ids {
            if let entity = state.entity(withID: id) {
                result[id] = entity.entityState
            }
        }

        return result
    }

    /// Returns transforms for multiple entities at the specified tick.
    ///
    /// - Parameters:
    ///   - ids: The entity IDs to query
    ///   - tick: The historical tick to query
    /// - Returns: Dictionary of entity ID to transform (missing entities omitted)
    public func transforms(_ ids: [EntityID], at tick: Tick) -> [EntityID: SimTransform] {
        guard let state = history.worldState(at: tick) else {
            return [:]
        }

        var result: [EntityID: SimTransform] = [:]
        result.reserveCapacity(ids.count)

        for id in ids {
            if let entity = state.entity(withID: id) {
                result[id] = entity.entityState.transform
            }
        }

        return result
    }

    // MARK: - Interpolated Queries (Sub-Tick Precision)

    /// Returns an interpolated transform between two ticks for sub-tick precision.
    ///
    /// If only the base tick is available, returns the transform at that tick.
    /// If neither tick is available, returns nil.
    ///
    /// - Parameters:
    ///   - id: The entity ID to query
    ///   - tick: The base tick
    ///   - subTickAlpha: Interpolation factor (0.0 = tick, 1.0 = tick+1)
    /// - Returns: The interpolated transform, or nil if base tick unavailable
    public func interpolatedTransform(
        _ id: EntityID,
        at tick: Tick,
        subTickAlpha: Float
    ) -> SimTransform? {
        guard let t0 = transform(id, at: tick) else {
            return nil
        }

        // If alpha is 0 or we don't have the next tick, return the base transform
        guard subTickAlpha > 0,
              let t1 = transform(id, at: tick.advanced(by: 1)) else {
            return t0
        }

        return SimTransform.lerp(from: t0, to: t1, alpha: subTickAlpha)
    }

    // MARK: - Debug

    /// Debug state for diagnostics.
    public var debugState: WorldStateHistoryDebugState {
        history.debugState
    }
}

// MARK: - SimTransform Interpolation

extension SimTransform {
    /// Linearly interpolates between two transforms.
    ///
    /// - Parameters:
    ///   - from: Start transform (alpha = 0)
    ///   - to: End transform (alpha = 1)
    ///   - alpha: Interpolation factor (0.0-1.0)
    /// - Returns: The interpolated transform
    public static func lerp(from: SimTransform, to: SimTransform, alpha: Float) -> SimTransform {
        let clampedAlpha = max(0, min(1, alpha))
        let oneMinusAlpha = 1 - clampedAlpha

        return SimTransform(
            position: SimVec3(
                x: from.position.x * oneMinusAlpha + to.position.x * clampedAlpha,
                y: from.position.y * oneMinusAlpha + to.position.y * clampedAlpha,
                z: from.position.z * oneMinusAlpha + to.position.z * clampedAlpha
            ),
            rotation: SimAngle.lerp(from: from.rotation, to: to.rotation, alpha: clampedAlpha),
            scale: SimVec3(
                x: from.scale.x * oneMinusAlpha + to.scale.x * clampedAlpha,
                y: from.scale.y * oneMinusAlpha + to.scale.y * clampedAlpha,
                z: from.scale.z * oneMinusAlpha + to.scale.z * clampedAlpha
            )
        )
    }
}

// MARK: - SimAngle Interpolation

extension SimAngle {
    /// Linearly interpolates between two angles (shortest path).
    ///
    /// - Parameters:
    ///   - from: Start angle (alpha = 0)
    ///   - to: End angle (alpha = 1)
    ///   - alpha: Interpolation factor (0.0-1.0)
    /// - Returns: The interpolated angle
    public static func lerp(from: SimAngle, to: SimAngle, alpha: Float) -> SimAngle {
        // Handle angle wrapping for shortest path
        var delta = to.radians - from.radians

        // Normalize to [-π, π] for shortest path
        let pi = Float.pi
        while delta > pi { delta -= 2 * pi }
        while delta < -pi { delta += 2 * pi }

        return SimAngle(radians: from.radians + delta * alpha)
    }
}
