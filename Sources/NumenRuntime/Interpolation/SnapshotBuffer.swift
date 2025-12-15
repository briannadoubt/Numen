import Foundation
import NumenCore

/// Thread-safe buffer for storing recent world snapshots and querying interpolation pairs.
///
/// Clients use this to render "in the past" by buffering snapshots and interpolating
/// between them. This provides smooth visual transitions even with network jitter.
///
/// Usage:
/// ```swift
/// let buffer = SnapshotBuffer(capacity: 3)
///
/// // As snapshots arrive from network:
/// await buffer.push(snapshot)
///
/// // When rendering, query for interpolation pair:
/// if let pair = await buffer.snapshots(for: renderTime) {
///     let interpolated = interpolate(from: pair.from, to: pair.to, alpha: pair.alpha)
///     render(interpolated)
/// }
/// ```
public actor SnapshotBuffer {
    /// Ring buffer storage for snapshots, sorted by tick.
    private var ring: [WorldSnapshot] = []

    /// Maximum number of snapshots to retain.
    public let capacity: Int

    /// Fixed timestep for alpha calculation (nanoseconds per tick).
    private var fixedTimeStepNanos: UInt64 = SimTime.seconds(1.0 / 60.0).rawValue

    /// Creates a new snapshot buffer with the specified capacity.
    /// - Parameter capacity: Maximum number of snapshots to store (default: 3)
    public init(capacity: Int = 3) {
        precondition(capacity >= 2, "SnapshotBuffer requires capacity >= 2 for interpolation")
        self.capacity = capacity
        self.ring.reserveCapacity(capacity)
    }

    /// Configures the fixed timestep used for alpha calculation.
    /// - Parameter timeStep: The simulation fixed timestep
    public func configure(fixedTimeStep: SimTime) {
        self.fixedTimeStepNanos = fixedTimeStep.rawValue
    }

    /// Adds an incoming snapshot to the buffer.
    ///
    /// Snapshots are stored in tick order. If the buffer is full, the oldest
    /// snapshot is automatically pruned. If a snapshot with an older or equal
    /// tick arrives (e.g., after server correction), newer snapshots are discarded.
    ///
    /// - Parameter snapshot: The world snapshot to buffer
    public func push(_ snapshot: WorldSnapshot) {
        // Handle out-of-order or correction snapshots
        if let lastTick = ring.last?.tick, snapshot.tick <= lastTick {
            // Server sent a correction or we received out-of-order
            // Use binary search + removeSubrange O(log n + k) instead of removeAll(where:) O(n)
            let splitIndex = binarySearchFirstGreaterOrEqual(tick: snapshot.tick)
            if splitIndex < ring.count {
                ring.removeSubrange(splitIndex...)
            }
        }

        // Insert in tick order using binary search O(log n)
        let insertionIndex = binarySearchFirstGreaterOrEqual(tick: Tick(rawValue: snapshot.tick.rawValue + 1))
        ring.insert(snapshot, at: insertionIndex)

        // Prune if over capacity
        if ring.count > capacity {
            ring.removeFirst(ring.count - capacity)
        }
    }

    /// Binary search for the first snapshot with tick >= targetTick.
    /// Returns ring.count if all snapshots are older than target.
    private func binarySearchFirstGreaterOrEqual(tick targetTick: Tick) -> Int {
        var low = 0
        var high = ring.count
        while low < high {
            let mid = (low + high) / 2
            if ring[mid].tick < targetTick {
                low = mid + 1
            } else {
                high = mid
            }
        }
        return low
    }

    /// Returns an interpolation pair bracketing the specified render time.
    ///
    /// The pair contains two snapshots (`from` and `to`) that bracket the render time,
    /// plus an `alpha` value (0.0-1.0) indicating position between them.
    ///
    /// Returns `nil` if the buffer doesn't have enough snapshots for interpolation.
    ///
    /// - Parameter renderTime: The simulation time to interpolate at
    /// - Returns: An interpolation pair, or nil if unavailable
    public func snapshots(for renderTime: SimTime) -> InterpolationPair? {
        guard ring.count >= 2 else {
            // Not enough snapshots for interpolation
            return ring.first.map { InterpolationPair(from: $0, to: $0, alpha: 0) }
        }

        // Find the two snapshots bracketing renderTime using binary search O(log n)
        let targetNanos = renderTime.rawValue
        let fromIndex = binarySearchLastLessOrEqual(targetNanos: targetNanos)

        // "to" is the next snapshot after "from"
        let toIndex = min(fromIndex + 1, ring.count - 1)

        let from = ring[fromIndex]
        let to = ring[toIndex]

        // Calculate alpha (interpolation factor)
        let alpha: Float
        if from.tick == to.tick {
            alpha = 0
        } else {
            let fromNanos = from.timestamp.rawValue
            let toNanos = to.timestamp.rawValue
            let span = toNanos - fromNanos
            if span > 0 {
                let offset = targetNanos.subtractingReportingOverflow(fromNanos)
                if offset.overflow {
                    alpha = 0
                } else {
                    alpha = Float(min(offset.partialValue, span)) / Float(span)
                }
            } else {
                alpha = 0
            }
        }

        return InterpolationPair(from: from, to: to, alpha: alpha)
    }

    /// Returns an interpolation pair for the specified tick with sub-tick alpha.
    ///
    /// - Parameters:
    ///   - tick: The target tick
    ///   - subTickAlpha: Optional sub-tick interpolation (0.0-1.0 within the tick)
    /// - Returns: An interpolation pair, or nil if unavailable
    public func snapshots(for tick: Tick, subTickAlpha: Float = 0) -> InterpolationPair? {
        guard ring.count >= 2 else {
            return ring.first.map { InterpolationPair(from: $0, to: $0, alpha: 0) }
        }

        // Find snapshots bracketing the tick using binary search O(log n)
        let fromIndex = binarySearchLastLessOrEqual(tick: tick)

        let toIndex = min(fromIndex + 1, ring.count - 1)
        let from = ring[fromIndex]
        let to = ring[toIndex]

        // Calculate alpha based on tick position + sub-tick
        let alpha: Float
        if from.tick == to.tick {
            alpha = subTickAlpha
        } else {
            let tickSpan = Float(to.tick.rawValue - from.tick.rawValue)
            // Guard against division by zero (shouldn't happen but be safe)
            guard tickSpan > 0 else {
                alpha = subTickAlpha
                return InterpolationPair(from: from, to: to, alpha: min(1.0, max(0.0, alpha)))
            }
            let tickOffset = Float(tick.rawValue - from.tick.rawValue)
            alpha = (tickOffset + subTickAlpha) / tickSpan
        }

        return InterpolationPair(from: from, to: to, alpha: min(1.0, max(0.0, alpha)))
    }

    /// Returns the current debug state of the buffer.
    public var debugState: BufferDebugState {
        BufferDebugState(
            count: ring.count,
            capacity: capacity,
            oldestTick: ring.first?.tick,
            newestTick: ring.last?.tick,
            tickRange: tickRange
        )
    }

    /// The range of ticks currently buffered.
    public var tickRange: ClosedRange<Tick>? {
        guard let first = ring.first, let last = ring.last else { return nil }
        return first.tick...last.tick
    }

    /// The number of snapshots currently in the buffer.
    public var count: Int {
        ring.count
    }

    /// Whether the buffer is empty.
    public var isEmpty: Bool {
        ring.isEmpty
    }

    /// Clears all buffered snapshots.
    public func clear() {
        ring.removeAll(keepingCapacity: true)
    }

    // MARK: - Binary Search Helpers

    /// Binary search for the last snapshot with timestamp <= targetNanos.
    /// Returns 0 if all snapshots are newer than target.
    private func binarySearchLastLessOrEqual(targetNanos: UInt64) -> Int {
        var low = 0
        var high = ring.count
        while low < high {
            let mid = (low + high) / 2
            if ring[mid].timestamp.rawValue <= targetNanos {
                low = mid + 1
            } else {
                high = mid
            }
        }
        // low is now the first index > targetNanos, so low-1 is the last <= targetNanos
        return max(0, low - 1)
    }

    /// Binary search for the last snapshot with tick <= targetTick.
    /// Returns 0 if all snapshots are newer than target.
    private func binarySearchLastLessOrEqual(tick targetTick: Tick) -> Int {
        var low = 0
        var high = ring.count
        while low < high {
            let mid = (low + high) / 2
            if ring[mid].tick <= targetTick {
                low = mid + 1
            } else {
                high = mid
            }
        }
        return max(0, low - 1)
    }
}

// MARK: - InterpolationPair

/// A pair of snapshots for interpolation, with an alpha value indicating position between them.
public struct InterpolationPair: Sendable, Equatable {
    /// The earlier snapshot (interpolate from this).
    public let from: WorldSnapshot

    /// The later snapshot (interpolate toward this).
    public let to: WorldSnapshot

    /// Interpolation factor: 0.0 = `from`, 1.0 = `to`.
    public let alpha: Float

    public init(from: WorldSnapshot, to: WorldSnapshot, alpha: Float) {
        self.from = from
        self.to = to
        self.alpha = alpha
    }

    /// Whether both snapshots are the same (no interpolation needed).
    public var isSameSnapshot: Bool {
        from.tick == to.tick
    }

    /// The tick span covered by this pair.
    public var tickSpan: UInt64 {
        to.tick.rawValue - from.tick.rawValue
    }
}

// MARK: - BufferDebugState

/// Debug information about the snapshot buffer state.
public struct BufferDebugState: Sendable, Equatable {
    /// Number of snapshots currently buffered.
    public let count: Int

    /// Maximum buffer capacity.
    public let capacity: Int

    /// The oldest buffered tick (if any).
    public let oldestTick: Tick?

    /// The newest buffered tick (if any).
    public let newestTick: Tick?

    /// The range of ticks currently buffered.
    public let tickRange: ClosedRange<Tick>?

    /// The number of ticks currently buffered.
    public var bufferedTicks: Int {
        guard let range = tickRange else { return 0 }
        return Int(range.upperBound.rawValue - range.lowerBound.rawValue) + 1
    }

    /// Buffer fill percentage (0.0-1.0).
    public var fillPercentage: Float {
        Float(count) / Float(capacity)
    }
}
