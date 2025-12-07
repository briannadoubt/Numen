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

extension SimQuaternion {
    /// Test helper only - checks component-wise equality accounting for q == -q
    func almostEquals(_ other: SimQuaternion, tolerance: Float = SimMath.defaultTolerance) -> Bool {
        let directMatch = abs(x - other.x) <= tolerance &&
                          abs(y - other.y) <= tolerance &&
                          abs(z - other.z) <= tolerance &&
                          abs(w - other.w) <= tolerance

        let negatedMatch = abs(x + other.x) <= tolerance &&
                           abs(y + other.y) <= tolerance &&
                           abs(z + other.z) <= tolerance &&
                           abs(w + other.w) <= tolerance

        return directMatch || negatedMatch
    }
}

extension BoneTransform {
    func almostEquals(_ other: BoneTransform, tolerance: Float = SimMath.defaultTolerance) -> Bool {
        position.almostEquals(other.position, tolerance: tolerance) &&
        scale.almostEquals(other.scale, tolerance: tolerance) &&
        rotation.almostEquals(other.rotation, tolerance: tolerance)
    }
}
