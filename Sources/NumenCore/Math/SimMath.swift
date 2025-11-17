import Foundation

/// Shared math helpers that keep deterministic tolerances centralized so
/// vectors, angles, and transforms clamp/compare values consistently across
/// macOS and Linux builds (see project/ARCHITECTURE.md §3.1 + §5).
public enum SimMath {
    /// Default epsilon used whenever we compare floating-point values in the
    /// deterministic layers. Coordinates are stored as `Float`, but we rely
    /// on `Double` intermediates for stability.
    public static let defaultTolerance: Float = 1e-5

    public static func clamp(_ value: Float, min minValue: Float, max maxValue: Float) -> Float {
        precondition(minValue <= maxValue, "Invalid clamp bounds")
        return max(minValue, min(maxValue, value))
    }

    public static func clamp01(_ value: Float) -> Float {
        clamp(value, min: 0, max: 1)
    }

    public static func isApproximatelyEqual(_ lhs: Float, _ rhs: Float, tolerance: Float = defaultTolerance) -> Bool {
        abs(lhs - rhs) <= tolerance
    }
}
