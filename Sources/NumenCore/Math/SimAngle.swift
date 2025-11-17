import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// Lightweight angle wrapper that stores radians while documenting the
/// engine's Y-up, right-handed frame. Keeping this type scoped to NumenCore
/// lets higher layers remain agnostic of how we store yaw (see
/// project/ARCHITECTURE.md §5).
@frozen
public struct SimAngle: Sendable, Codable, Hashable {
    public var radians: Float

    public init(radians: Float) {
        self.radians = radians
    }

    public init(degrees: Float) {
        self.radians = degrees * Float.pi / 180
    }

    public static let zero = SimAngle(radians: 0)

    public var degrees: Float {
        radians * 180 / Float.pi
    }

    public func wrapped() -> SimAngle {
        SimAngle(radians: SimAngle.wrapToPrincipalValue(radians))
    }

    public func isApproximatelyEqual(to other: SimAngle, tolerance: Float = SimMath.defaultTolerance) -> Bool {
        SimMath.isApproximatelyEqual(deltaRadians(to: other), 0, tolerance: tolerance)
    }

    public func adding(_ other: SimAngle) -> SimAngle {
        SimAngle(radians: SimAngle.wrapToPrincipalValue(radians + other.radians))
    }

    public func subtracting(_ other: SimAngle) -> SimAngle {
        SimAngle(radians: SimAngle.wrapToPrincipalValue(radians - other.radians))
    }

    public func lerp(to other: SimAngle, t: Float) -> SimAngle {
        let clamped = SimMath.clamp01(t)
        let delta = deltaRadians(to: other)
        return SimAngle(radians: SimAngle.wrapToPrincipalValue(radians + delta * clamped))
    }

    public func deltaRadians(to other: SimAngle) -> Float {
        SimAngle.wrapToPrincipalValue(other.radians - radians)
    }

    public var inverse: SimAngle {
        SimAngle(radians: SimAngle.wrapToPrincipalValue(-radians))
    }

    public func applying(to vector: SimVec3) -> SimVec3 {
        let cosSin = cosineSine()
        let cosValue = cosSin.cos
        let sinValue = cosSin.sin
        let rotatedX = vector.x * cosValue + vector.z * sinValue
        let rotatedZ = -vector.x * sinValue + vector.z * cosValue
        return SimVec3(x: rotatedX, y: vector.y, z: rotatedZ)
    }

    public func applying(to vector: SimVec2) -> SimVec2 {
        let cosSin = cosineSine()
        let cosValue = cosSin.cos
        let sinValue = cosSin.sin
        let rotatedX = vector.x * cosValue + vector.y * sinValue
        let rotatedY = -vector.x * sinValue + vector.y * cosValue
        return SimVec2(x: rotatedX, y: rotatedY)
    }

    private func cosineSine() -> (cos: Float, sin: Float) {
        let radiansAsDouble = Double(radians)
        return (
            cos: Float(cos(radiansAsDouble)),
            sin: Float(sin(radiansAsDouble))
        )
    }

    static func wrapToPrincipalValue(_ value: Float) -> Float {
        let twoPi = Float.pi * 2
        var wrapped = Float(Double(value).truncatingRemainder(dividingBy: Double(twoPi)))
        while wrapped <= -Float.pi {
            wrapped += twoPi
        }
        while wrapped > Float.pi {
            wrapped -= twoPi
        }
        if SimMath.isApproximatelyEqual(wrapped, -Float.pi) {
            return Float.pi
        }
        return wrapped
    }
}

public extension SimAngle {
    static func + (lhs: SimAngle, rhs: SimAngle) -> SimAngle { lhs.adding(rhs) }
    static func - (lhs: SimAngle, rhs: SimAngle) -> SimAngle { lhs.subtracting(rhs) }
}
