import Testing
@testable import NumenCore

enum MathAssert {
    static func almostEqual(_ lhs: Float, _ rhs: Float, tolerance: Float = SimMath.defaultTolerance) {
        #expect(abs(lhs - rhs) <= tolerance)
    }
}

extension SimVec2 {
    func almostEquals(_ other: SimVec2, tolerance: Float = SimMath.defaultTolerance) -> Bool {
        isApproximatelyEqual(to: other, tolerance: tolerance)
    }
}

extension SimVec3 {
    func almostEquals(_ other: SimVec3, tolerance: Float = SimMath.defaultTolerance) -> Bool {
        isApproximatelyEqual(to: other, tolerance: tolerance)
    }
}

extension SimAngle {
    func almostEquals(_ other: SimAngle, tolerance: Float = SimMath.defaultTolerance) -> Bool {
        isApproximatelyEqual(to: other, tolerance: tolerance)
    }
}

extension SimTransform {
    func almostEquals(_ other: SimTransform, tolerance: Float = SimMath.defaultTolerance) -> Bool {
        position.almostEquals(other.position, tolerance: tolerance) &&
        scale.almostEquals(other.scale, tolerance: tolerance) &&
        rotation.almostEquals(other.rotation, tolerance: tolerance) &&
        representation == other.representation
    }
}
