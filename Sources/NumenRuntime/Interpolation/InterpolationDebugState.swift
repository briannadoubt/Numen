import Foundation
import NumenCore

// MARK: - InterpolationDebugState

/// Aggregate debug information about the interpolation system.
///
/// Combines data from the snapshot buffer, render time calculator, and correction smoother
/// into a single queryable structure for debugging interpolation issues.
///
/// ## Usage
/// ```swift
/// let debugState = await engine.interpolationDebugState()
/// print("Buffer: \(debugState.buffer.count)/\(debugState.buffer.capacity)")
/// print("Render delay: \(debugState.renderDelayMs)ms")
/// if debugState.isExtrapolating {
///     print("⚠️ Extrapolating - waiting for snapshots")
/// }
/// ```
public struct InterpolationDebugState: Sendable, Equatable {
    /// Debug state from the snapshot buffer.
    public let buffer: BufferDebugState

    /// Debug state from the render time calculator.
    public let renderTime: RenderTimeDebugState

    /// Debug state from the correction smoother.
    public let correction: CorrectionSmoothingDebugState

    /// Current interpolation mode.
    public let mode: InterpolationMode

    // MARK: - Convenience Properties

    /// Number of snapshots currently buffered.
    public var bufferDepth: Int {
        buffer.count
    }

    /// Maximum buffer capacity.
    public var bufferCapacity: Int {
        buffer.capacity
    }

    /// Current render delay in milliseconds.
    public var renderDelayMs: Float {
        renderTime.currentDelayTicks * Float(tickDurationMs)
    }

    /// Current render delay in ticks.
    public var renderDelayTicks: Int {
        Int(renderTime.currentDelayTicks.rounded())
    }

    /// Current observed jitter in milliseconds.
    public var jitterMs: Float {
        renderTime.jitterMs
    }

    /// Whether the system is currently interpolating (vs extrapolating or stale).
    public var isInterpolating: Bool {
        if case .interpolating = mode { return true }
        return false
    }

    /// Whether the system is currently extrapolating due to missing snapshots.
    public var isExtrapolating: Bool {
        if case .extrapolating = mode { return true }
        return false
    }

    /// Whether the buffer is stale (beyond extrapolation limit).
    public var isStale: Bool {
        if case .stale = mode { return true }
        return false
    }

    /// Whether correction smoothing is currently active.
    public var isSmoothingCorrection: Bool {
        correction.isSmoothing
    }

    /// Interpolation alpha (0.0-1.0) if interpolating, nil otherwise.
    public var interpolationAlpha: Float? {
        if case .interpolating(let alpha) = mode {
            return alpha
        }
        return nil
    }

    /// Number of ticks beyond buffer if extrapolating, nil otherwise.
    public var extrapolationTicks: Int? {
        if case .extrapolating(let ticks) = mode {
            return ticks
        }
        return nil
    }

    /// Number of ticks stale if beyond extrapolation limit, nil otherwise.
    public var staleTicks: Int? {
        if case .stale(let ticks) = mode {
            return ticks
        }
        return nil
    }

    // MARK: - Private

    /// Tick duration in milliseconds for delay calculations.
    private let tickDurationMs: Float

    // MARK: - Initialization

    /// Creates an interpolation debug state from component states.
    public init(
        buffer: BufferDebugState,
        renderTime: RenderTimeDebugState,
        correction: CorrectionSmoothingDebugState,
        mode: InterpolationMode,
        tickDurationMs: Float = 16.667
    ) {
        self.buffer = buffer
        self.renderTime = renderTime
        self.correction = correction
        self.mode = mode
        self.tickDurationMs = tickDurationMs
    }
}

// MARK: - Debug Description

extension InterpolationDebugState: CustomDebugStringConvertible {
    public var debugDescription: String {
        var lines: [String] = []
        lines.append("┌─ Interpolation ────────────────┐")
        lines.append("│ Buffer: \(bufferDepth)/\(bufferCapacity) snapshots".padding(toLength: 32, withPad: " ", startingAt: 0) + "│")
        lines.append("│ Render delay: \(String(format: "%.1f", renderDelayMs))ms (\(renderDelayTicks) ticks)".padding(toLength: 32, withPad: " ", startingAt: 0) + "│")

        let modeString: String
        switch mode {
        case .interpolating(let alpha):
            modeString = "Interpolating (α=\(String(format: "%.2f", alpha)))"
        case .extrapolating(let ticks):
            modeString = "⚠️ Extrapolating (+\(ticks) ticks)"
        case .stale(let ticks):
            modeString = "❌ Stale (\(ticks) ticks)"
        }
        lines.append("│ Mode: \(modeString)".padding(toLength: 32, withPad: " ", startingAt: 0) + "│")
        lines.append("│ Jitter: \(String(format: "%.1f", jitterMs))ms".padding(toLength: 32, withPad: " ", startingAt: 0) + "│")

        if isSmoothingCorrection {
            let progress = correction.blendProgress ?? 0
            lines.append("│ Correction: smoothing (\(String(format: "%.0f", progress * 100))%)".padding(toLength: 32, withPad: " ", startingAt: 0) + "│")
        }

        lines.append("└────────────────────────────────┘")
        return lines.joined(separator: "\n")
    }
}
