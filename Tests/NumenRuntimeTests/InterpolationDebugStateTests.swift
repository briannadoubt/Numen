import Foundation
import Testing
@testable import NumenRuntime
import NumenCore

@Suite("InterpolationDebugState")
struct InterpolationDebugStateTests {
    @Test("Creates aggregate state from components")
    func createsAggregateState() {
        let bufferState = BufferDebugState(
            count: 3,
            capacity: 5,
            oldestTick: Tick(rawValue: 10),
            newestTick: Tick(rawValue: 12),
            tickRange: Tick(rawValue: 10)...Tick(rawValue: 12)
        )

        let renderTimeState = RenderTimeDebugState(
            currentDelayTicks: 2.5,
            minDelayTicks: 2,
            maxDelayTicks: 5,
            jitterMs: 8.0,
            sampleCount: 10
        )

        let correctionState = CorrectionSmoothingDebugState(
            isSmoothing: false,
            blendDurationTicks: 4,
            elapsedTicks: nil,
            positionThreshold: 0.05,
            largeCorrectionsThreshold: 2.0
        )

        let state = InterpolationDebugState(
            buffer: bufferState,
            renderTime: renderTimeState,
            correction: correctionState,
            mode: .interpolating(alpha: 0.45)
        )

        #expect(state.bufferDepth == 3)
        #expect(state.bufferCapacity == 5)
        #expect(state.renderDelayTicks == 3) // 2.5 rounded
        #expect(state.jitterMs == 8.0)
        #expect(state.isInterpolating)
        #expect(!state.isExtrapolating)
        #expect(!state.isStale)
        #expect(!state.isSmoothingCorrection)
    }

    @Test("Reports interpolation alpha")
    func reportsInterpolationAlpha() {
        let state = makeState(mode: .interpolating(alpha: 0.75))

        #expect(state.isInterpolating)
        #expect(state.interpolationAlpha == 0.75)
        #expect(state.extrapolationTicks == nil)
        #expect(state.staleTicks == nil)
    }

    @Test("Reports extrapolation ticks")
    func reportsExtrapolationTicks() {
        let state = makeState(mode: .extrapolating(beyondTicks: 3))

        #expect(!state.isInterpolating)
        #expect(state.isExtrapolating)
        #expect(!state.isStale)
        #expect(state.extrapolationTicks == 3)
        #expect(state.interpolationAlpha == nil)
    }

    @Test("Reports stale ticks")
    func reportsStaleTicks() {
        let state = makeState(mode: .stale(staleTicks: 10))

        #expect(!state.isInterpolating)
        #expect(!state.isExtrapolating)
        #expect(state.isStale)
        #expect(state.staleTicks == 10)
    }

    @Test("Reports correction smoothing in progress")
    func reportsCorrectionSmoothing() {
        let correctionState = CorrectionSmoothingDebugState(
            isSmoothing: true,
            blendDurationTicks: 4,
            elapsedTicks: 2,
            positionThreshold: 0.05,
            largeCorrectionsThreshold: 2.0
        )

        let state = InterpolationDebugState(
            buffer: makeBufferState(),
            renderTime: makeRenderTimeState(),
            correction: correctionState,
            mode: .interpolating(alpha: 0.5)
        )

        #expect(state.isSmoothingCorrection)
    }

    @Test("Debug description formats correctly")
    func debugDescriptionFormatsCorrectly() {
        let state = makeState(mode: .interpolating(alpha: 0.45))

        let description = state.debugDescription
        #expect(description.contains("Buffer:"))
        #expect(description.contains("Render delay:"))
        #expect(description.contains("Mode:"))
        #expect(description.contains("Interpolating"))
    }

    // MARK: - Helpers

    private func makeState(mode: InterpolationMode) -> InterpolationDebugState {
        InterpolationDebugState(
            buffer: makeBufferState(),
            renderTime: makeRenderTimeState(),
            correction: makeCorrectionState(),
            mode: mode
        )
    }

    private func makeBufferState() -> BufferDebugState {
        BufferDebugState(
            count: 3,
            capacity: 5,
            oldestTick: Tick(rawValue: 10),
            newestTick: Tick(rawValue: 12),
            tickRange: Tick(rawValue: 10)...Tick(rawValue: 12)
        )
    }

    private func makeRenderTimeState() -> RenderTimeDebugState {
        RenderTimeDebugState(
            currentDelayTicks: 2.5,
            minDelayTicks: 2,
            maxDelayTicks: 5,
            jitterMs: 8.0,
            sampleCount: 10
        )
    }

    private func makeCorrectionState() -> CorrectionSmoothingDebugState {
        CorrectionSmoothingDebugState(
            isSmoothing: false,
            blendDurationTicks: 4,
            elapsedTicks: nil,
            positionThreshold: 0.05,
            largeCorrectionsThreshold: 2.0
        )
    }
}
