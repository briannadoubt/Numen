import NumenCore
import Testing
@testable import NumenSimulation

private final class TickRecorder: @unchecked Sendable {
    var events: [FixedTimeStepStepper.TickEvent] = []
    var summaries: [FixedTimeStepStepper.StepResult] = []
}

@Test func stepperAccumulatesLagAndProcessesExpectedTicks() async throws {
    let config = SimulationConfiguration(ticksPerSecond: 60, maxStepBatchesPerFrame: 5)
    var world = WorldState(parameters: .init(simulation: config))
    var stepper = FixedTimeStepStepper(configuration: config)

    let deltas: [SimTime] = [
        .seconds(0.008),
        .seconds(0.010),
        .seconds(0.016),
        .seconds(0.024)
    ]

    let processed = deltas.map { delta in
        stepper.step(worldState: &world, deltaTime: delta).processedTicks
    }

    #expect(processed == [0, 1, 1, 1])
    #expect(world.tick == Tick(rawValue: 3))
    let expectedResidual = SimTime.seconds(0.008)
    let delta = Int64(stepper.lag.rawValue) - Int64(expectedResidual.rawValue)
    #expect(abs(delta) <= 1)
}

@Test func stepperClampsWhenBudgetExceeded() async throws {
    let config = SimulationConfiguration(ticksPerSecond: 120, maxStepBatchesPerFrame: 1)
    var world = WorldState(parameters: .init(simulation: config))
    var stepper = FixedTimeStepStepper(configuration: config)

    let result = stepper.step(worldState: &world, deltaTime: .seconds(0.030))

    #expect(result.processedTicks == 1)
    #expect(result.wasClamped)
    #expect(result.residualLag.rawValue >= config.fixedTimeStep.rawValue)
    #expect(stepper.metrics.totalTicks == 1)
    #expect(stepper.metrics.clampedFrames == 1)
    #expect(stepper.metrics.lastFrame?.deltaTime == SimTime.seconds(0.030))
}

@Test func tickHooksEmitEvents() async throws {
    let config = SimulationConfiguration(ticksPerSecond: 30, maxStepBatchesPerFrame: 4)
    var world = WorldState(parameters: .init(simulation: config))

    let recorder = TickRecorder()
    var stepper = FixedTimeStepStepper(
        configuration: config,
        hooks: .init(
            onTick: { event in recorder.events.append(event) },
            onStepCompleted: { result, _ in recorder.summaries.append(result) }
        )
    )

    let result = stepper.step(worldState: &world, deltaTime: .seconds(0.10))

    #expect(result.processedTicks == 3)
    #expect(recorder.events.count == 3)
    #expect(recorder.events.map(\.tick.rawValue) == [1, 2, 3])
    #expect(Set(recorder.events.map(\.frameIndex)) == Set([UInt64(1)]))
    #expect(recorder.summaries.first?.processedTicks == 3)
}
