import Foundation
import NumenCore

// MARK: - RenderTimeCalculator

/// Computes the render time offset for client-side interpolation.
///
/// Clients render "in the past" to ensure there are always two snapshots
/// available for interpolation. This calculator adapts the buffer delay
/// based on observed network jitter - increasing delay when jitter is high
/// (for smoothness) and decreasing when stable (for lower latency).
///
/// ## Usage
/// ```swift
/// var calculator = RenderTimeCalculator(
///     minDelayTicks: 2,
///     maxDelayTicks: 12,
///     tickDuration: SimTime.seconds(1.0 / 60.0)
/// )
///
/// // Record each snapshot arrival
/// calculator.recordArrival(tick: snapshot.tick, arrivalTime: .now)
///
/// // Get render time for current frame
/// let renderTime = calculator.renderTime(serverTime: currentServerTime)
/// ```
public struct RenderTimeCalculator: Sendable {
    // MARK: - Configuration

    /// Minimum buffer delay in ticks (ensures interpolation pair exists).
    public let minDelayTicks: Int

    /// Maximum buffer delay in ticks (caps latency).
    public let maxDelayTicks: Int

    /// Number of recent arrivals to consider for jitter calculation.
    public let jitterWindow: Int

    /// Duration of a single tick in nanoseconds.
    public let tickDurationNanos: UInt64

    // MARK: - State

    /// Current buffer delay in ticks (smoothed).
    public private(set) var currentDelayTicks: Float

    /// Ring buffer of recent arrival deltas (in nanoseconds).
    private var arrivalDeltas: [Int64]

    /// Index for next write in ring buffer.
    private var deltaWriteIndex: Int

    /// Number of valid entries in the ring buffer.
    private var deltaCount: Int

    /// Last recorded arrival time.
    private var lastArrivalTime: ContinuousClock.Instant?

    /// Last recorded tick number.
    private var lastTick: Tick?

    // MARK: - Initialization

    /// Creates a render time calculator with the specified configuration.
    ///
    /// - Parameters:
    ///   - minDelayTicks: Minimum buffer delay (default: 2 ticks)
    ///   - maxDelayTicks: Maximum buffer delay (default: 12 ticks)
    ///   - jitterWindow: Number of arrivals for jitter calculation (default: 20)
    ///   - tickDuration: Duration of a single simulation tick
    public init(
        minDelayTicks: Int = 2,
        maxDelayTicks: Int = 12,
        jitterWindow: Int = 20,
        tickDuration: SimTime
    ) {
        precondition(minDelayTicks >= 1, "minDelayTicks must be at least 1")
        precondition(maxDelayTicks >= minDelayTicks, "maxDelayTicks must be >= minDelayTicks")
        precondition(jitterWindow >= 2, "jitterWindow must be at least 2")

        self.minDelayTicks = minDelayTicks
        self.maxDelayTicks = maxDelayTicks
        self.jitterWindow = jitterWindow
        self.tickDurationNanos = tickDuration.rawValue
        self.currentDelayTicks = Float(minDelayTicks)
        self.arrivalDeltas = Array(repeating: 0, count: jitterWindow)
        self.deltaWriteIndex = 0
        self.deltaCount = 0
        self.lastArrivalTime = nil
        self.lastTick = nil
    }

    // MARK: - Public API

    /// Records a snapshot arrival for jitter calculation.
    ///
    /// Call this each time a snapshot is received from the server.
    ///
    /// - Parameters:
    ///   - tick: The tick number of the received snapshot
    ///   - arrivalTime: When the snapshot was received
    public mutating func recordArrival(tick: Tick, arrivalTime: ContinuousClock.Instant) {
        defer {
            lastArrivalTime = arrivalTime
            lastTick = tick
        }

        guard let lastTime = lastArrivalTime, let lastTickValue = lastTick else {
            return
        }

        // Calculate expected vs actual arrival delta
        let tickDelta = Int64(tick.rawValue) - Int64(lastTickValue.rawValue)
        guard tickDelta > 0 else { return }

        let expectedDeltaNanos = Int64(tickDurationNanos) * tickDelta
        let actualDeltaNanos = (arrivalTime - lastTime).nanoseconds

        // Store the jitter (deviation from expected)
        let jitter = actualDeltaNanos - expectedDeltaNanos
        arrivalDeltas[deltaWriteIndex] = jitter
        deltaWriteIndex = (deltaWriteIndex + 1) % jitterWindow
        deltaCount = min(deltaCount + 1, jitterWindow)

        // Update delay based on jitter
        updateDelay()
    }

    /// Computes the render time for the current frame.
    ///
    /// The render time is offset behind the server time by the current
    /// buffer delay, ensuring snapshots are available for interpolation.
    ///
    /// - Parameter serverTime: Current estimated server time
    /// - Returns: The time at which to render (in the past)
    public func renderTime(serverTime: SimTime) -> SimTime {
        let delayNanos = UInt64(currentDelayTicks * Float(tickDurationNanos))

        if serverTime.rawValue > delayNanos {
            return SimTime(rawValue: serverTime.rawValue - delayNanos)
        }
        return SimTime(rawValue: 0)
    }

    /// Computes the render time for a given tick and sub-tick alpha.
    ///
    /// - Parameters:
    ///   - tick: Current server tick
    ///   - subTickAlpha: Progress within the tick (0.0 to 1.0)
    /// - Returns: The render time offset by the buffer delay
    public func renderTime(tick: Tick, subTickAlpha: Float) -> SimTime {
        // Use multipliedReportingOverflow to detect overflow (extremely unlikely
        // at 60Hz this would take ~35,000 years, but be safe)
        let (tickNanos, tickOverflow) = tick.rawValue.multipliedReportingOverflow(by: tickDurationNanos)
        if tickOverflow {
            return SimTime(rawValue: UInt64.max)
        }

        let subTickNanos = UInt64(max(0, subTickAlpha) * Float(tickDurationNanos))
        let (serverTimeNanos, addOverflow) = tickNanos.addingReportingOverflow(subTickNanos)
        if addOverflow {
            return SimTime(rawValue: UInt64.max)
        }

        let delayNanos = UInt64(currentDelayTicks * Float(tickDurationNanos))

        if serverTimeNanos > delayNanos {
            return SimTime(rawValue: serverTimeNanos - delayNanos)
        }
        return SimTime(rawValue: 0)
    }

    /// Current delay expressed as a SimTime duration.
    public var currentDelay: SimTime {
        SimTime(rawValue: UInt64(currentDelayTicks * Float(tickDurationNanos)))
    }

    /// Debug state for diagnostics.
    public var debugState: RenderTimeDebugState {
        RenderTimeDebugState(
            currentDelayTicks: currentDelayTicks,
            minDelayTicks: minDelayTicks,
            maxDelayTicks: maxDelayTicks,
            jitterMs: deltaCount >= 2 ? calculateJitterMs() : 0,
            sampleCount: deltaCount
        )
    }

    // MARK: - Private

    /// Updates the current delay based on observed jitter.
    private mutating func updateDelay() {
        guard deltaCount >= 2 else { return }

        // Calculate jitter as standard deviation of arrival deltas
        let jitterNanos = calculateJitterNanos()

        // Convert jitter to ticks
        let jitterTicks = Float(jitterNanos) / Float(tickDurationNanos)

        // Target delay: base + 2x jitter (provides ~95% coverage)
        let baseDelay = Float(minDelayTicks)
        let targetDelay = baseDelay + jitterTicks * 2.0

        // Clamp to bounds
        let clampedTarget = min(max(targetDelay, Float(minDelayTicks)), Float(maxDelayTicks))

        // Smooth adjustment (exponential moving average)
        // Faster increase (0.2), slower decrease (0.05) for stability
        let smoothingFactor: Float = clampedTarget > currentDelayTicks ? 0.2 : 0.05
        currentDelayTicks = currentDelayTicks + (clampedTarget - currentDelayTicks) * smoothingFactor
    }

    /// Calculates jitter as standard deviation of arrival deltas.
    private func calculateJitterNanos() -> Double {
        guard deltaCount >= 2 else { return 0 }

        // Calculate mean
        var sum: Int64 = 0
        for i in 0..<deltaCount {
            sum += arrivalDeltas[i]
        }
        let mean = Double(sum) / Double(deltaCount)

        // Calculate variance
        var varianceSum: Double = 0
        for i in 0..<deltaCount {
            let diff = Double(arrivalDeltas[i]) - mean
            varianceSum += diff * diff
        }
        let variance = varianceSum / Double(deltaCount)

        return variance.squareRoot()
    }

    /// Calculates jitter in milliseconds for debug output.
    private func calculateJitterMs() -> Float {
        Float(calculateJitterNanos() / 1_000_000)
    }
}

// MARK: - Debug State

/// Debug information about the render time calculator state.
public struct RenderTimeDebugState: Sendable, Equatable {
    /// Current buffer delay in ticks.
    public let currentDelayTicks: Float

    /// Minimum configured delay.
    public let minDelayTicks: Int

    /// Maximum configured delay.
    public let maxDelayTicks: Int

    /// Current observed jitter in milliseconds.
    public let jitterMs: Float

    /// Number of samples in the jitter window.
    public let sampleCount: Int
}

// MARK: - Duration Extension

private extension Duration {
    /// Total nanoseconds in this duration.
    var nanoseconds: Int64 {
        let (seconds, attoseconds) = components
        return seconds * 1_000_000_000 + attoseconds / 1_000_000_000
    }
}
