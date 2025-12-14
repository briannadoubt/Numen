import NumenCore

/// Deterministic fixed-delta loop controller that keeps `WorldState` advancing at the cadence
/// defined by `SimulationConfiguration`. The runtime feeds host frame deltas into this type and it
/// handles lag accumulation, step budgeting, hook emission, and lightweight instrumentation.
public struct FixedTimeStepStepper: Sendable {
    public typealias Tick = NumenCore.Tick

    public var configuration: SimulationConfiguration {
        didSet {
            fixedDelta = configuration.fixedTimeStep
            tickBudget = Self.tickBudget(for: configuration)
        }
    }

    public var hooks: Hooks
    public private(set) var lag: SimTime
    public private(set) var metrics: Metrics

    private var fixedDelta: SimTime
    private var tickBudget: Int
    private var movementSystem: MovementSystem

    // Reusable buffer for tick events (avoids per-frame allocation)
    private var tickEventsBuffer: [TickEvent] = []

    public init(
        configuration: SimulationConfiguration,
        initialLag: SimTime = .zero,
        hooks: Hooks = Hooks()
    ) {
        self.configuration = configuration
        self.lag = initialLag
        self.hooks = hooks
        self.fixedDelta = configuration.fixedTimeStep
        self.tickBudget = Self.tickBudget(for: configuration)
        self.metrics = Metrics()
        self.movementSystem = MovementSystem()
    }

    /// Advances the simulation using the supplied host `deltaTime`. The method processes zero or more
    /// deterministic ticks and returns a `StepResult` capturing leftovers for the caller's runtime
    /// loop.
    @discardableResult
    public mutating func step(worldState: inout WorldState, deltaTime: SimTime) -> StepResult {
        precondition(deltaTime.isValid, "deltaTime must be finite")
        lag = SimTime(rawValue: lag.rawValue &+ deltaTime.rawValue)

        let frameIndex = metrics.totalFrames &+ 1
        var processedTicks = 0

        // Reuse buffer to avoid per-frame allocation
        tickEventsBuffer.removeAll(keepingCapacity: true)

        while lag.rawValue >= fixedDelta.rawValue && processedTicks < tickBudget {
            lag = SimTime(rawValue: lag.rawValue &- fixedDelta.rawValue)
            // Run physics/movement before advancing the tick
            movementSystem.step(world: &worldState, deltaTime: fixedDelta)
            worldState.advanceTick(timeDelta: fixedDelta)
            processedTicks += 1

            let event = TickEvent(
                tick: worldState.tick,
                timestamp: worldState.timestamp,
                frameIndex: frameIndex,
                remainingLag: lag,
                fixedDelta: fixedDelta
            )

            tickEventsBuffer.append(event)
            hooks.onTick?(event)
        }

        let clamped = lag.rawValue >= fixedDelta.rawValue
        let consumedTime = SimTime(rawValue: fixedDelta.rawValue &* UInt64(processedTicks))
        let result = StepResult(
            processedTicks: processedTicks,
            consumedTime: consumedTime,
            residualLag: lag,
            wasClamped: clamped,
            tickEvents: tickEventsBuffer
        )

        metrics.recordFrame(
            deltaTime: deltaTime,
            processedTicks: processedTicks,
            leftoverLag: lag,
            clamped: clamped
        )

        hooks.onStepCompleted?(result, metrics)
        return result
    }

    /// Resets the lag accumulator so tests and runtime loops can resynchronize.
    public mutating func resetLag(to newLag: SimTime = .zero) {
        lag = newLag
    }

    private static func tickBudget(for configuration: SimulationConfiguration) -> Int {
        let budget = Int(configuration.maxStepBatchesPerFrame)
        return budget == 0 ? Int.max : budget
    }
}

public extension FixedTimeStepStepper {
    struct Hooks: Sendable {
        public typealias TickCallback = @Sendable (TickEvent) -> Void
        public typealias StepCallback = @Sendable (StepResult, Metrics) -> Void

        public var onTick: TickCallback?
        public var onStepCompleted: StepCallback?

        public init(onTick: TickCallback? = nil, onStepCompleted: StepCallback? = nil) {
            self.onTick = onTick
            self.onStepCompleted = onStepCompleted
        }
    }

    struct TickEvent: Sendable, Equatable {
        public var tick: Tick
        public var timestamp: SimTime
        public var frameIndex: UInt64
        public var remainingLag: SimTime
        public var fixedDelta: SimTime
    }

    struct StepResult: Sendable, Equatable {
        public var processedTicks: Int
        public var consumedTime: SimTime
        public var residualLag: SimTime
        public var wasClamped: Bool
        public var tickEvents: [TickEvent]
    }

    struct Metrics: Sendable, Equatable {
        public struct FrameSample: Sendable, Equatable {
            public var deltaTime: SimTime
            public var processedTicks: Int
            public var leftoverLag: SimTime
        }

        public private(set) var totalFrames: UInt64 = 0
        public private(set) var totalTicks: UInt64 = 0
        public private(set) var clampedFrames: UInt64 = 0
        public private(set) var peakLag: SimTime = .zero
        public private(set) var lastFrame: FrameSample?

        mutating func recordFrame(
            deltaTime: SimTime,
            processedTicks: Int,
            leftoverLag: SimTime,
            clamped: Bool
        ) {
            totalFrames &+= 1
            totalTicks &+= UInt64(processedTicks)
            if clamped {
                clampedFrames &+= 1
            }
            if leftoverLag > peakLag {
                peakLag = leftoverLag
            }
            lastFrame = FrameSample(
                deltaTime: deltaTime,
                processedTicks: processedTicks,
                leftoverLag: leftoverLag
            )
        }
    }
}
