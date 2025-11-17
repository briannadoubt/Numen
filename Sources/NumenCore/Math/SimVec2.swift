import Foundation

/// Deterministic 2D vector that powers headless simulation math without
/// relying on platform-specific SIMD intrinsics (project/ARCHITECTURE.md
/// §3.1). Values are stored as `Float` for compatibility with RealityKit,
/// but calculations use `Double` intermediates for stability.
@frozen
public struct SimVec2: Sendable, Codable, Hashable {
    public var x: Float
    public var y: Float

    public init(x: Float = 0, y: Float = 0) {
        self.x = x
        self.y = y
    }

    public static let zero = SimVec2()
    public static let one = SimVec2(x: 1, y: 1)

    public var isZero: Bool {
        SimMath.isApproximatelyEqual(lengthSquared, 0)
    }

    public var lengthSquared: Float {
        x * x + y * y
    }

    public var length: Float {
        Float(Double(lengthSquared).squareRoot())
    }

    public func adding(_ other: SimVec2) -> SimVec2 {
        SimVec2(x: x + other.x, y: y + other.y)
    }

    public func subtracting(_ other: SimVec2) -> SimVec2 {
        SimVec2(x: x - other.x, y: y - other.y)
    }

    public func multiplied(by scalar: Float) -> SimVec2 {
        SimVec2(x: x * scalar, y: y * scalar)
    }

    public func divided(by scalar: Float) -> SimVec2 {
        precondition(!SimMath.isApproximatelyEqual(scalar, 0), "Cannot divide by zero scalar")
        return SimVec2(x: x / scalar, y: y / scalar)
    }

    public func dot(_ other: SimVec2) -> Float {
        Float(Double(x) * Double(other.x) + Double(y) * Double(other.y))
    }

    public func normalized(tolerance: Float = SimMath.defaultTolerance) -> SimVec2 {
        let len = length
        guard len > tolerance else { return .zero }
        return divided(by: len)
    }

    public func lerp(to other: SimVec2, t: Float) -> SimVec2 {
        let clampedT = SimMath.clamp01(t)
        return SimVec2(
            x: x + (other.x - x) * clampedT,
            y: y + (other.y - y) * clampedT
        )
    }

    public func clamped(min: SimVec2, max: SimVec2) -> SimVec2 {
        SimVec2(
            x: SimMath.clamp(x, min: min.x, max: max.x),
            y: SimMath.clamp(y, min: min.y, max: max.y)
        )
    }

    public func clampedMagnitude(maxLength: Float) -> SimVec2 {
        guard maxLength > 0 else { return .zero }
        guard length > maxLength else { return self }
        let normalized = normalized()
        return normalized.multiplied(by: maxLength)
    }

    public func isApproximatelyEqual(to other: SimVec2, tolerance: Float = SimMath.defaultTolerance) -> Bool {
        abs(x - other.x) <= tolerance && abs(y - other.y) <= tolerance
    }
}

public extension SimVec2 {
    static func + (lhs: SimVec2, rhs: SimVec2) -> SimVec2 { lhs.adding(rhs) }
    static func - (lhs: SimVec2, rhs: SimVec2) -> SimVec2 { lhs.subtracting(rhs) }
    static func * (lhs: SimVec2, rhs: Float) -> SimVec2 { lhs.multiplied(by: rhs) }
    static func * (lhs: Float, rhs: SimVec2) -> SimVec2 { rhs.multiplied(by: lhs) }
    static func / (lhs: SimVec2, rhs: Float) -> SimVec2 { lhs.divided(by: rhs) }
}
