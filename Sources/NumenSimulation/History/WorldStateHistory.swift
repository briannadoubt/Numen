import Foundation
import NumenCore

// MARK: - WorldStateHistory

/// Stores a rolling history of recent WorldState snapshots for lag compensation.
///
/// The server uses this to answer queries like "where was entity X at tick T?"
/// which is essential for lag-compensated hit detection.
///
/// ## Usage
/// ```swift
/// let history = WorldStateHistory(maxTicks: 12)
///
/// // Each tick, record the current state
/// history.record(worldState)
///
/// // Query past state for lag compensation
/// if let pastState = history.worldState(at: targetTick) {
///     // Check hit against pastState
/// }
/// ```
///
/// ## Memory Efficiency
/// Uses a ring buffer indexed by `tick % maxTicks` for O(1) operations
/// and bounded memory usage.
public struct WorldStateHistory: Sendable {
    /// Ring buffer of world states indexed by tick % capacity.
    private var ring: [WorldState?]

    /// The capacity (maximum number of ticks stored).
    public let capacity: Int

    /// The oldest tick currently stored (nil if empty).
    private var oldestTick: Tick?

    /// The newest tick currently stored (nil if empty).
    private var newestTick: Tick?

    // MARK: - Initialization

    /// Creates a world state history with the specified capacity.
    ///
    /// - Parameter maxTicks: Maximum number of ticks to store (default: 12 = 200ms at 60Hz)
    public init(maxTicks: Int = 12) {
        precondition(maxTicks > 0, "maxTicks must be positive")
        self.capacity = maxTicks
        self.ring = Array(repeating: nil, count: maxTicks)
    }

    // MARK: - Recording

    /// Records a world state for the current tick.
    ///
    /// States are stored in a ring buffer and automatically pruned when
    /// the buffer wraps around.
    ///
    /// - Parameter state: The world state to record
    public mutating func record(_ state: WorldState) {
        let tick = state.tick
        let index = Int(tick.rawValue % UInt64(capacity))

        ring[index] = state

        // Update tick range
        if let newest = newestTick {
            if tick > newest {
                newestTick = tick
            }
        } else {
            newestTick = tick
        }

        // Update oldest tick - it's either this tick (first entry) or
        // needs recalculation if we overwrote something
        if let oldest = oldestTick {
            if tick.rawValue >= oldest.rawValue + UInt64(capacity) {
                // We've wrapped around and overwritten old data
                // Oldest is now (newest - capacity + 1)
                oldestTick = Tick(rawValue: tick.rawValue - UInt64(capacity - 1))
            }
        } else {
            oldestTick = tick
        }
    }

    // MARK: - Querying

    /// Returns the world state at the specified tick, if available.
    ///
    /// - Parameter tick: The tick to query
    /// - Returns: The world state at that tick, or nil if not in history
    public func worldState(at tick: Tick) -> WorldState? {
        guard let range = tickRange, range.contains(tick) else {
            return nil
        }

        let index = Int(tick.rawValue % UInt64(capacity))
        guard let state = ring[index], state.tick == tick else {
            return nil
        }

        return state
    }

    /// Returns a specific entity's state at the specified tick, if available.
    ///
    /// More efficient than `worldState(at:)` when only one entity is needed.
    ///
    /// - Parameters:
    ///   - id: The entity ID to query
    ///   - tick: The tick to query
    /// - Returns: The entity state at that tick, or nil if not in history
    public func entity(_ id: EntityID, at tick: Tick) -> EntityState? {
        guard let state = worldState(at: tick) else {
            return nil
        }
        return state.entity(withID: id)?.entityState
    }

    /// Returns the transform of an entity at the specified tick.
    ///
    /// Convenience method for position-based lag compensation.
    ///
    /// - Parameters:
    ///   - id: The entity ID to query
    ///   - tick: The tick to query
    /// - Returns: The entity's transform at that tick, or nil if not in history
    public func transform(for id: EntityID, at tick: Tick) -> SimTransform? {
        entity(id, at: tick)?.transform
    }

    // MARK: - Range Information

    /// The range of ticks currently available in history.
    ///
    /// Returns nil if no states have been recorded yet.
    public var tickRange: ClosedRange<Tick>? {
        guard let oldest = oldestTick, let newest = newestTick else {
            return nil
        }
        return oldest...newest
    }

    /// Whether the history contains a state for the specified tick.
    public func contains(tick: Tick) -> Bool {
        tickRange?.contains(tick) == true && worldState(at: tick) != nil
    }

    /// The number of ticks currently stored.
    public var count: Int {
        guard let range = tickRange else { return 0 }
        return Int(range.upperBound.rawValue - range.lowerBound.rawValue) + 1
    }

    /// Whether the history is empty.
    public var isEmpty: Bool {
        oldestTick == nil
    }

    // MARK: - Maintenance

    /// Clears all stored history.
    public mutating func clear() {
        ring = Array(repeating: nil, count: capacity)
        oldestTick = nil
        newestTick = nil
    }

    // MARK: - Debug

    /// Debug state for diagnostics.
    public var debugState: WorldStateHistoryDebugState {
        WorldStateHistoryDebugState(
            capacity: capacity,
            count: count,
            oldestTick: oldestTick,
            newestTick: newestTick
        )
    }
}

// MARK: - Debug State

/// Debug information about world state history.
public struct WorldStateHistoryDebugState: Sendable, Equatable {
    /// Maximum number of ticks the history can store.
    public let capacity: Int

    /// Current number of ticks stored.
    public let count: Int

    /// The oldest tick in history (if any).
    public let oldestTick: Tick?

    /// The newest tick in history (if any).
    public let newestTick: Tick?

    public init(capacity: Int, count: Int, oldestTick: Tick?, newestTick: Tick?) {
        self.capacity = capacity
        self.count = count
        self.oldestTick = oldestTick
        self.newestTick = newestTick
    }

    /// Fill percentage (0.0-1.0).
    public var fillPercentage: Float {
        guard capacity > 0 else { return 0 }
        return Float(count) / Float(capacity)
    }
}
