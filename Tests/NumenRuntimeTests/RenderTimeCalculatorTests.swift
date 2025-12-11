import Foundation
import Testing
@testable import NumenRuntime
import NumenCore

// MARK: - Basic Functionality

@Suite("Render Time Calculator - Basic")
struct RenderTimeCalculatorBasicTests {
    let tickDuration = SimTime.seconds(1.0 / 60.0)  // 60 ticks/sec

    @Test("Initial delay is minimum delay")
    func initialDelayIsMinimum() {
        let calculator = RenderTimeCalculator(
            minDelayTicks: 2,
            maxDelayTicks: 12,
            tickDuration: tickDuration
        )

        #expect(calculator.currentDelayTicks == 2.0)
    }

    @Test("Render time is behind server time")
    func renderTimeBehindServer() {
        let calculator = RenderTimeCalculator(
            minDelayTicks: 2,
            maxDelayTicks: 12,
            tickDuration: tickDuration
        )

        // Server at tick 10, render should be at tick 8 (2 ticks behind)
        let serverTime = SimTime(rawValue: 10 * tickDuration.rawValue)
        let renderTime = calculator.renderTime(serverTime: serverTime)

        // Render time should be approximately 2 ticks behind
        let expectedRenderTime = SimTime(rawValue: 8 * tickDuration.rawValue)
        #expect(renderTime.rawValue == expectedRenderTime.rawValue)
    }

    @Test("Render time from tick and alpha")
    func renderTimeFromTickAndAlpha() {
        let calculator = RenderTimeCalculator(
            minDelayTicks: 2,
            maxDelayTicks: 12,
            tickDuration: tickDuration
        )

        // At tick 10, alpha 0.5 → server time is 10.5 ticks
        let renderTime = calculator.renderTime(tick: Tick(rawValue: 10), subTickAlpha: 0.5)

        // Render time should be 8.5 ticks (10.5 - 2)
        let expectedNanos = UInt64(8.5 * Double(tickDuration.rawValue))
        #expect(renderTime.rawValue == expectedNanos)
    }

    @Test("Render time clamped to zero for early times")
    func renderTimeClampedToZero() {
        let calculator = RenderTimeCalculator(
            minDelayTicks: 2,
            maxDelayTicks: 12,
            tickDuration: tickDuration
        )

        // Server at tick 1 with 2-tick delay → would be negative
        let serverTime = SimTime(rawValue: 1 * tickDuration.rawValue)
        let renderTime = calculator.renderTime(serverTime: serverTime)

        #expect(renderTime.rawValue == 0)
    }

    @Test("Current delay as SimTime")
    func currentDelayAsSimTime() {
        let calculator = RenderTimeCalculator(
            minDelayTicks: 2,
            maxDelayTicks: 12,
            tickDuration: tickDuration
        )

        let delay = calculator.currentDelay
        let expectedDelay = SimTime(rawValue: 2 * tickDuration.rawValue)

        #expect(delay == expectedDelay)
    }
}

// MARK: - Jitter Adaptation

@Suite("Render Time Calculator - Jitter Adaptation")
struct RenderTimeCalculatorJitterTests {
    let tickDuration = SimTime.seconds(1.0 / 60.0)  // 60 ticks/sec, ~16.67ms per tick

    @Test("Delay increases with high jitter")
    func delayIncreasesWithHighJitter() {
        var calculator = RenderTimeCalculator(
            minDelayTicks: 2,
            maxDelayTicks: 12,
            jitterWindow: 10,
            tickDuration: tickDuration
        )

        let startTime = ContinuousClock.Instant.now
        let expectedIntervalNanos = Int64(tickDuration.rawValue)

        // Record arrivals with high jitter (+/- 10ms)
        for i in 0..<15 {
            let tick = Tick(rawValue: UInt64(i))
            let jitterNanos = Int64((i % 2 == 0 ? 10_000_000 : -10_000_000))  // +/- 10ms
            let arrivalTime = startTime + Duration.nanoseconds(Int64(i) * expectedIntervalNanos + jitterNanos)
            calculator.recordArrival(tick: tick, arrivalTime: arrivalTime)
        }

        // Delay should have increased above minimum
        #expect(calculator.currentDelayTicks > 2.0)
    }

    @Test("Delay stays at minimum with no jitter")
    func delayStaysAtMinimumWithNoJitter() {
        var calculator = RenderTimeCalculator(
            minDelayTicks: 2,
            maxDelayTicks: 12,
            jitterWindow: 10,
            tickDuration: tickDuration
        )

        let startTime = ContinuousClock.Instant.now
        let expectedIntervalNanos = Int64(tickDuration.rawValue)

        // Record arrivals with perfect timing (no jitter)
        for i in 0..<15 {
            let tick = Tick(rawValue: UInt64(i))
            let arrivalTime = startTime + Duration.nanoseconds(Int64(i) * expectedIntervalNanos)
            calculator.recordArrival(tick: tick, arrivalTime: arrivalTime)
        }

        // Delay should stay at minimum (within small tolerance for smoothing)
        #expect(calculator.currentDelayTicks < 2.1)
    }

    @Test("Delay decreases when jitter decreases")
    func delayDecreasesWhenJitterDecreases() {
        var calculator = RenderTimeCalculator(
            minDelayTicks: 2,
            maxDelayTicks: 12,
            jitterWindow: 5,
            tickDuration: tickDuration
        )

        let startTime = ContinuousClock.Instant.now
        let expectedIntervalNanos = Int64(tickDuration.rawValue)

        // First: high jitter arrivals
        for i in 0..<10 {
            let tick = Tick(rawValue: UInt64(i))
            let jitterNanos = Int64((i % 2 == 0 ? 15_000_000 : -15_000_000))  // +/- 15ms
            let arrivalTime = startTime + Duration.nanoseconds(Int64(i) * expectedIntervalNanos + jitterNanos)
            calculator.recordArrival(tick: tick, arrivalTime: arrivalTime)
        }

        let highJitterDelay = calculator.currentDelayTicks

        // Then: stable arrivals (no jitter)
        for i in 10..<50 {
            let tick = Tick(rawValue: UInt64(i))
            let arrivalTime = startTime + Duration.nanoseconds(Int64(i) * expectedIntervalNanos)
            calculator.recordArrival(tick: tick, arrivalTime: arrivalTime)
        }

        let stableDelay = calculator.currentDelayTicks

        // Delay should have decreased (slower rate than increase)
        #expect(stableDelay < highJitterDelay)
    }

    @Test("Delay capped at maximum")
    func delayCapAtMaximum() {
        var calculator = RenderTimeCalculator(
            minDelayTicks: 2,
            maxDelayTicks: 8,
            jitterWindow: 5,
            tickDuration: tickDuration
        )

        let startTime = ContinuousClock.Instant.now
        let expectedIntervalNanos = Int64(tickDuration.rawValue)

        // Record arrivals with extreme jitter (100ms - would push delay way over max)
        for i in 0..<20 {
            let tick = Tick(rawValue: UInt64(i))
            let jitterNanos = Int64((i % 2 == 0 ? 100_000_000 : -100_000_000))  // +/- 100ms
            let arrivalTime = startTime + Duration.nanoseconds(Int64(i) * expectedIntervalNanos + jitterNanos)
            calculator.recordArrival(tick: tick, arrivalTime: arrivalTime)
        }

        // Delay should be capped at max (8 ticks)
        #expect(calculator.currentDelayTicks <= 8.0)
    }
}

// MARK: - Debug State

@Suite("Render Time Calculator - Debug State")
struct RenderTimeCalculatorDebugTests {
    let tickDuration = SimTime.seconds(1.0 / 60.0)

    @Test("Debug state reports correct values")
    func debugStateReportsCorrectValues() {
        let calculator = RenderTimeCalculator(
            minDelayTicks: 3,
            maxDelayTicks: 10,
            jitterWindow: 5,
            tickDuration: tickDuration
        )

        let state = calculator.debugState

        #expect(state.currentDelayTicks == 3.0)
        #expect(state.minDelayTicks == 3)
        #expect(state.maxDelayTicks == 10)
        #expect(state.sampleCount == 0)
        #expect(state.jitterMs == 0)
    }

    @Test("Debug state updates after arrivals")
    func debugStateUpdatesAfterArrivals() {
        var calculator = RenderTimeCalculator(
            minDelayTicks: 2,
            maxDelayTicks: 12,
            jitterWindow: 10,
            tickDuration: tickDuration
        )

        let startTime = ContinuousClock.Instant.now
        let expectedIntervalNanos = Int64(tickDuration.rawValue)

        // Record several arrivals with alternating jitter (creates variance)
        for i in 0..<5 {
            let tick = Tick(rawValue: UInt64(i))
            let jitterNanos = Int64((i % 2 == 0 ? 5_000_000 : -5_000_000))  // +/- 5ms
            let arrivalTime = startTime + Duration.nanoseconds(Int64(i) * expectedIntervalNanos + jitterNanos)
            calculator.recordArrival(tick: tick, arrivalTime: arrivalTime)
        }

        let state = calculator.debugState

        // Should have 4 samples (deltas between 5 arrivals)
        #expect(state.sampleCount == 4)
        #expect(state.jitterMs > 0, "Expected non-zero jitter with alternating arrivals")
    }
}

// MARK: - Edge Cases

@Suite("Render Time Calculator - Edge Cases")
struct RenderTimeCalculatorEdgeCaseTests {
    let tickDuration = SimTime.seconds(1.0 / 60.0)

    @Test("First arrival does not crash")
    func firstArrivalDoesNotCrash() {
        var calculator = RenderTimeCalculator(
            minDelayTicks: 2,
            maxDelayTicks: 12,
            tickDuration: tickDuration
        )

        calculator.recordArrival(tick: Tick(rawValue: 0), arrivalTime: .now)

        // Should not change delay (need at least 2 arrivals for a delta)
        #expect(calculator.currentDelayTicks == 2.0)
    }

    @Test("Out of order tick ignored")
    func outOfOrderTickIgnored() {
        var calculator = RenderTimeCalculator(
            minDelayTicks: 2,
            maxDelayTicks: 12,
            tickDuration: tickDuration
        )

        let startTime = ContinuousClock.Instant.now

        calculator.recordArrival(tick: Tick(rawValue: 5), arrivalTime: startTime)
        calculator.recordArrival(tick: Tick(rawValue: 3), arrivalTime: startTime + .milliseconds(100))

        // Should not have recorded any deltas (out of order)
        #expect(calculator.debugState.sampleCount == 0)
    }

    @Test("Same tick arrival ignored")
    func sameTickArrivalIgnored() {
        var calculator = RenderTimeCalculator(
            minDelayTicks: 2,
            maxDelayTicks: 12,
            tickDuration: tickDuration
        )

        let startTime = ContinuousClock.Instant.now

        calculator.recordArrival(tick: Tick(rawValue: 5), arrivalTime: startTime)
        calculator.recordArrival(tick: Tick(rawValue: 5), arrivalTime: startTime + .milliseconds(100))

        // Should not have recorded any deltas (same tick)
        #expect(calculator.debugState.sampleCount == 0)
    }

    @Test("Gap in ticks handled correctly")
    func gapInTicksHandled() {
        var calculator = RenderTimeCalculator(
            minDelayTicks: 2,
            maxDelayTicks: 12,
            jitterWindow: 5,
            tickDuration: tickDuration
        )

        let startTime = ContinuousClock.Instant.now
        let intervalNanos = Int64(tickDuration.rawValue)

        // Tick 0
        calculator.recordArrival(tick: Tick(rawValue: 0), arrivalTime: startTime)

        // Skip to tick 5 (gap of 5 ticks, arrived after 5 intervals - no jitter relative to gap)
        calculator.recordArrival(
            tick: Tick(rawValue: 5),
            arrivalTime: startTime + Duration.nanoseconds(5 * intervalNanos)
        )

        // Should handle gap correctly
        #expect(calculator.debugState.sampleCount == 1)
    }
}

// MARK: - Smooth Adjustment

@Suite("Render Time Calculator - Smooth Adjustment")
struct RenderTimeCalculatorSmoothingTests {
    let tickDuration = SimTime.seconds(1.0 / 60.0)

    @Test("Delay changes smoothly, not instantly")
    func delayChangesSmoothly() {
        var calculator = RenderTimeCalculator(
            minDelayTicks: 2,
            maxDelayTicks: 12,
            jitterWindow: 5,
            tickDuration: tickDuration
        )

        let startTime = ContinuousClock.Instant.now
        let intervalNanos = Int64(tickDuration.rawValue)

        var delays: [Float] = []

        // Record arrivals with increasing jitter
        for i in 0..<10 {
            let tick = Tick(rawValue: UInt64(i))
            let jitterNanos = Int64(i * 5_000_000)  // +0, +5ms, +10ms, ...
            let arrivalTime = startTime + Duration.nanoseconds(Int64(i) * intervalNanos + jitterNanos)
            calculator.recordArrival(tick: tick, arrivalTime: arrivalTime)
            delays.append(calculator.currentDelayTicks)
        }

        // Verify monotonic increase (smooth, not jumping)
        for i in 1..<delays.count {
            // Changes should be incremental, not large jumps
            let change = abs(delays[i] - delays[i - 1])
            #expect(change < 2.0, "Delay changed too abruptly: \(change) ticks")
        }
    }

    @Test("Increase faster than decrease for stability")
    func increaseFasterThanDecrease() {
        var calculator = RenderTimeCalculator(
            minDelayTicks: 2,
            maxDelayTicks: 12,
            jitterWindow: 3,
            tickDuration: tickDuration
        )

        let startTime = ContinuousClock.Instant.now
        let intervalNanos = Int64(tickDuration.rawValue)

        // Phase 1: Add jitter to increase delay
        for i in 0..<10 {
            let tick = Tick(rawValue: UInt64(i))
            let jitterNanos = Int64((i % 2 == 0 ? 20_000_000 : -20_000_000))
            let arrivalTime = startTime + Duration.nanoseconds(Int64(i) * intervalNanos + jitterNanos)
            calculator.recordArrival(tick: tick, arrivalTime: arrivalTime)
        }

        let delayAfterJitter = calculator.currentDelayTicks

        // Phase 2: Stable arrivals - measure how many needed to return to near-minimum
        var stableCount = 0
        for i in 10..<100 {
            let tick = Tick(rawValue: UInt64(i))
            let arrivalTime = startTime + Duration.nanoseconds(Int64(i) * intervalNanos)
            calculator.recordArrival(tick: tick, arrivalTime: arrivalTime)
            stableCount += 1

            if calculator.currentDelayTicks < delayAfterJitter * 0.5 {
                break
            }
        }

        // Should take many more stable samples to decrease than jittery ones to increase
        #expect(stableCount > 10, "Delay decreased too quickly")
    }
}
