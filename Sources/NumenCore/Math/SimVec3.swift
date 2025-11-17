import Foundation

/// Deterministic 3D vector aligned with the right-handed, Y-up conventions
/// documented in project/ARCHITECTURE.md §3.1/§5. Stored as `Float` for
/// efficient interop with renderers but computed using `Double` intermediates
/// to keep Linux and Apple Silicon outputs aligned bit-for-bit.
@frozen
public struct SimVec3: Sendable, Codable, Hashable {
    public var x: Float
    public var y: Float
    public var z: Float

    public init(x: Float = 0, y: Float = 0, z: Float = 0) {
        self.x = x
        self.y = y
        self.z = z
    }

    public static let zero = SimVec3()
    public static let one = SimVec3(x: 1, y: 1, z: 1)
    public static let up = SimVec3(x: 0, y: 1, z: 0)
    public static let forward = SimVec3(x: 0, y: 0, z: 1)
    public static let right = SimVec3(x: 1, y: 0, z: 0)

    public var lengthSquared: Float {
        x * x + y * y + z * z
    }

    public var length: Float {
        Float(Double(lengthSquared).squareRoot())
    }

    public var isZero: Bool {
        SimMath.isApproximatelyEqual(lengthSquared, 0)
    }

    public func adding(_ other: SimVec3) -> SimVec3 {
        SimVec3(x: x + other.x, y: y + other.y, z: z + other.z)
    }

    public func subtracting(_ other: SimVec3) -> SimVec3 {
        SimVec3(x: x - other.x, y: y - other.y, z: z - other.z)
    }

    public func multiplied(by scalar: Float) -> SimVec3 {
        SimVec3(x: x * scalar, y: y * scalar, z: z * scalar)
    }

    public func multiplied(by other: SimVec3) -> SimVec3 {
        SimVec3(x: x * other.x, y: y * other.y, z: z * other.z)
    }

    public func divided(by scalar: Float) -> SimVec3 {
        precondition(!SimMath.isApproximatelyEqual(scalar, 0), "Cannot divide by zero scalar")
        return SimVec3(x: x / scalar, y: y / scalar, z: z / scalar)
    }

    public func dot(_ other: SimVec3) -> Float {
        Float(Double(x) * Double(other.x) + Double(y) * Double(other.y) + Double(z) * Double(other.z))
    }

    public func cross(_ other: SimVec3) -> SimVec3 {
        let dx = Double(y) * Double(other.z) - Double(z) * Double(other.y)
        let dy = Double(z) * Double(other.x) - Double(x) * Double(other.z)
        let dz = Double(x) * Double(other.y) - Double(y) * Double(other.x)
        return SimVec3(x: Float(dx), y: Float(dy), z: Float(dz))
    }

    public func normalized(tolerance: Float = SimMath.defaultTolerance) -> SimVec3 {
        let len = length
        guard len > tolerance else { return .zero }
        return divided(by: len)
    }

    public func lerp(to other: SimVec3, t: Float) -> SimVec3 {
        let clampedT = SimMath.clamp01(t)
        return SimVec3(
            x: x + (other.x - x) * clampedT,
            y: y + (other.y - y) * clampedT,
            z: z + (other.z - z) * clampedT
        )
    }

    public func clamped(min: SimVec3, max: SimVec3) -> SimVec3 {
        SimVec3(
            x: SimMath.clamp(x, min: min.x, max: max.x),
            y: SimMath.clamp(y, min: min.y, max: max.y),
            z: SimMath.clamp(z, min: min.z, max: max.z)
        )
    }

    public func clampedMagnitude(maxLength: Float) -> SimVec3 {
        guard maxLength > 0 else { return .zero }
        guard length > maxLength else { return self }
        return normalized().multiplied(by: maxLength)
    }

    public func reciprocal(tolerance: Float = SimMath.defaultTolerance) -> SimVec3 {
        precondition(abs(x) > tolerance && abs(y) > tolerance && abs(z) > tolerance, "Cannot invert component close to zero")
        return SimVec3(x: 1 / x, y: 1 / y, z: 1 / z)
    }

    public func isApproximatelyEqual(to other: SimVec3, tolerance: Float = SimMath.defaultTolerance) -> Bool {
        abs(x - other.x) <= tolerance && abs(y - other.y) <= tolerance && abs(z - other.z) <= tolerance
    }
}

public extension SimVec3 {
    static func + (lhs: SimVec3, rhs: SimVec3) -> SimVec3 { lhs.adding(rhs) }
    static func - (lhs: SimVec3, rhs: SimVec3) -> SimVec3 { lhs.subtracting(rhs) }
    static func * (lhs: SimVec3, rhs: Float) -> SimVec3 { lhs.multiplied(by: rhs) }
    static func * (lhs: Float, rhs: SimVec3) -> SimVec3 { rhs.multiplied(by: lhs) }
    static func * (lhs: SimVec3, rhs: SimVec3) -> SimVec3 { lhs.multiplied(by: rhs) }
    static func / (lhs: SimVec3, rhs: Float) -> SimVec3 { lhs.divided(by: rhs) }
}
