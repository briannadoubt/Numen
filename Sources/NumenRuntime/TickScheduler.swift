import Foundation
import NumenCore
import NumenNetwork
import NumenSimulation

/// Captures the ordering and timing information for a single runtime frame. Tests and diagnostics
/// can request the latest sample to verify scheduling behavior without depending on wall-clock
/// timing or renderer callbacks.
public struct RuntimeLoopSample: Sendable, Equatable {
    public enum Phase: Sendable, Equatable {
        case pollInput
        case applyInput
        case stepSimulation(tick: Tick)
        case pumpNetwork(tick: Tick)
        case dispatchRenderer(lastTick: Tick?)
    }

    public enum Warning: Sendable, Equatable {
        case overrun(by: SimTime)
        case clampedTickBudget(processed: Int)
        case clockDrift(by: SimTime)
    }

    public var frameIndex: UInt64
    public var hostDelta: SimTime
    public var targetDelta: SimTime
    public var processedTicks: Int
    public var phases: [Phase]
    public var overrunBy: SimTime?
    public var suggestedSleep: SimTime?
    public var lagAfterFrame: SimTime
    public var warnings: [Warning]

    public init(
        frameIndex: UInt64,
        hostDelta: SimTime,
        targetDelta: SimTime,
        processedTicks: Int,
        phases: [Phase],
        overrunBy: SimTime?,
        suggestedSleep: SimTime?,
        lagAfterFrame: SimTime,
        warnings: [Warning]
    ) {
        self.frameIndex = frameIndex
        self.hostDelta = hostDelta
        self.targetDelta = targetDelta
        self.processedTicks = processedTicks
        self.phases = phases
        self.overrunBy = overrunBy
        self.suggestedSleep = suggestedSleep
        self.lagAfterFrame = lagAfterFrame
        self.warnings = warnings
    }
}

/// Lightweight bookkeeping used by the runtime loop to keep track of time drift and the latest
/// instrumentation sample without exposing internal state directly to callers.
struct RuntimeLoopState {
    var frameIndex: UInt64 = 0
    var lastFrameInstant: ContinuousClock.Instant?
    var latestSample: RuntimeLoopSample?

    mutating func nextFrameIndex() -> UInt64 {
        frameIndex &+= 1
        return frameIndex
    }
}

extension ContinuousClock.Duration {
    /// Converts a `Duration` to the engine's `SimTime` representation (microseconds).
    func toSimTime() -> SimTime {
        let components = self.components
        let secondsPart = components.seconds
        let attosecondsPart = components.attoseconds
        // 1 second = 1_000_000 microseconds; 1 microsecond = 1_000_000_000_000 attoseconds
        let microsFromSeconds = Int64(secondsPart) * 1_000_000
        let microsFromAttoseconds = attosecondsPart / 1_000_000_000_000
        let totalMicros = microsFromSeconds + microsFromAttoseconds
        return SimTime(rawValue: UInt64(max(0, totalMicros)))
    }
}

extension SimTime {
    /// Converts the microsecond-based `SimTime` into a `Duration` backed by nanoseconds.
    var duration: ContinuousClock.Duration {
        .nanoseconds(Int64(rawValue) * 1_000)
    }
}
