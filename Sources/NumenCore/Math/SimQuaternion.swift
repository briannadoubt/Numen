import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// Quaternion type for full 3D rotations, primarily used in skeletal animation
/// where bones require arbitrary orientation. Uses Double intermediates for
/// deterministic cross-platform math like other SimMath types.
@frozen
public struct SimQuaternion: Sendable, Codable, Hashable {
    public var x: Float
    public var y: Float
    public var z: Float
    public var w: Float

    public init(x: Float = 0, y: Float = 0, z: Float = 0, w: Float = 1) {
        self.x = x
        self.y = y
        self.z = z
        self.w = w
    }

    public static let identity = SimQuaternion(x: 0, y: 0, z: 0, w: 1)
}

public extension SimQuaternion {
    /// Creates a quaternion from an axis-angle representation.
    init(axis: SimVec3, angle: Float) {
        let halfAngle = Double(angle) * 0.5
        let sinHalf = Float(sin(halfAngle))
        let cosHalf = Float(cos(halfAngle))
        let normalizedAxis = axis.normalized()
        self.x = normalizedAxis.x * sinHalf
        self.y = normalizedAxis.y * sinHalf
        self.z = normalizedAxis.z * sinHalf
        self.w = cosHalf
    }

    /// Creates a quaternion from Euler angles (in radians).
    /// Order: yaw (Y), pitch (X), roll (Z) - standard aerospace convention.
    init(yaw: Float, pitch: Float, roll: Float) {
        let cy = Float(cos(Double(yaw) * 0.5))
        let sy = Float(sin(Double(yaw) * 0.5))
        let cp = Float(cos(Double(pitch) * 0.5))
        let sp = Float(sin(Double(pitch) * 0.5))
        let cr = Float(cos(Double(roll) * 0.5))
        let sr = Float(sin(Double(roll) * 0.5))

        self.w = cy * cp * cr + sy * sp * sr
        self.x = cy * sp * cr + sy * cp * sr
        self.y = sy * cp * cr - cy * sp * sr
        self.z = cy * cp * sr - sy * sp * cr
    }

    /// Creates a quaternion from a SimAngle (yaw-only rotation around Y axis).
    init(simAngle: SimAngle) {
        self.init(yaw: simAngle.radians, pitch: 0, roll: 0)
    }

    /// The squared length of the quaternion.
    var lengthSquared: Float {
        x * x + y * y + z * z + w * w
    }

    /// The length (magnitude) of the quaternion.
    var length: Float {
        Float(Double(lengthSquared).squareRoot())
    }

    /// Returns a normalized quaternion (unit quaternion).
    func normalized(tolerance: Float = SimMath.defaultTolerance) -> SimQuaternion {
        let len = length
        guard len > tolerance else { return .identity }
        return SimQuaternion(x: x / len, y: y / len, z: z / len, w: w / len)
    }

    /// Returns the conjugate of the quaternion.
    var conjugate: SimQuaternion {
        SimQuaternion(x: -x, y: -y, z: -z, w: w)
    }

    /// Returns the inverse of the quaternion.
    var inverse: SimQuaternion {
        let lenSq = lengthSquared
        guard lenSq > SimMath.defaultTolerance else { return .identity }
        let invLenSq = 1.0 / lenSq
        return SimQuaternion(
            x: -x * invLenSq,
            y: -y * invLenSq,
            z: -z * invLenSq,
            w: w * invLenSq
        )
    }

    /// Multiplies two quaternions (composes rotations).
    func multiplied(by other: SimQuaternion) -> SimQuaternion {
        SimQuaternion(
            x: w * other.x + x * other.w + y * other.z - z * other.y,
            y: w * other.y - x * other.z + y * other.w + z * other.x,
            z: w * other.z + x * other.y - y * other.x + z * other.w,
            w: w * other.w - x * other.x - y * other.y - z * other.z
        )
    }

    /// Rotates a vector by this quaternion.
    func applying(to vector: SimVec3) -> SimVec3 {
        let qv = SimVec3(x: x, y: y, z: z)
        let uv = qv.cross(vector)
        let uuv = qv.cross(uv)
        return vector + (uv * (2 * w)) + (uuv * 2)
    }

    /// Spherical linear interpolation between two quaternions.
    func slerp(to other: SimQuaternion, t: Float) -> SimQuaternion {
        let clampedT = SimMath.clamp01(t)

        var cosHalfTheta = Double(x) * Double(other.x) +
                           Double(y) * Double(other.y) +
                           Double(z) * Double(other.z) +
                           Double(w) * Double(other.w)

        var target = other
        // If dot product is negative, negate one quaternion to take shorter path
        if cosHalfTheta < 0 {
            target = SimQuaternion(x: -other.x, y: -other.y, z: -other.z, w: -other.w)
            cosHalfTheta = -cosHalfTheta
        }

        // If quaternions are very close (or near-antipodal after flip), use nlerp
        // This handles both the identity case and numerical instability near boundaries
        if cosHalfTheta > 0.9995 {
            return SimQuaternion(
                x: x + (target.x - x) * clampedT,
                y: y + (target.y - y) * clampedT,
                z: z + (target.z - z) * clampedT,
                w: w + (target.w - w) * clampedT
            ).normalized()
        }

        let sinHalfThetaSquared = 1.0 - cosHalfTheta * cosHalfTheta

        // Guard against division instability when sinHalfTheta is very small
        // This can happen with near-antipodal quaternions after the flip above
        guard sinHalfThetaSquared > 1e-10 else {
            // Fall back to nlerp for stability
            return SimQuaternion(
                x: x + (target.x - x) * clampedT,
                y: y + (target.y - y) * clampedT,
                z: z + (target.z - z) * clampedT,
                w: w + (target.w - w) * clampedT
            ).normalized()
        }

        let sinHalfTheta = sqrt(sinHalfThetaSquared)
        let halfTheta = acos(cosHalfTheta)

        let ratioA = Float(sin((1.0 - Double(clampedT)) * halfTheta) / sinHalfTheta)
        let ratioB = Float(sin(Double(clampedT) * halfTheta) / sinHalfTheta)

        return SimQuaternion(
            x: x * ratioA + target.x * ratioB,
            y: y * ratioA + target.y * ratioB,
            z: z * ratioA + target.z * ratioB,
            w: w * ratioA + target.w * ratioB
        )
    }

    /// Normalized linear interpolation (faster but less accurate than slerp).
    func nlerp(to other: SimQuaternion, t: Float) -> SimQuaternion {
        let clampedT = SimMath.clamp01(t)

        // Ensure we take the shorter path
        var target = other
        let dot = x * other.x + y * other.y + z * other.z + w * other.w
        if dot < 0 {
            target = SimQuaternion(x: -other.x, y: -other.y, z: -other.z, w: -other.w)
        }

        return SimQuaternion(
            x: x + (target.x - x) * clampedT,
            y: y + (target.y - y) * clampedT,
            z: z + (target.z - z) * clampedT,
            w: w + (target.w - w) * clampedT
        ).normalized()
    }

    /// Returns the dot product of two quaternions.
    func dot(_ other: SimQuaternion) -> Float {
        x * other.x + y * other.y + z * other.z + w * other.w
    }
}

public extension SimQuaternion {
    static func * (lhs: SimQuaternion, rhs: SimQuaternion) -> SimQuaternion {
        lhs.multiplied(by: rhs)
    }

    static func * (lhs: SimQuaternion, rhs: Float) -> SimQuaternion {
        SimQuaternion(x: lhs.x * rhs, y: lhs.y * rhs, z: lhs.z * rhs, w: lhs.w * rhs)
    }

    static func + (lhs: SimQuaternion, rhs: SimQuaternion) -> SimQuaternion {
        SimQuaternion(x: lhs.x + rhs.x, y: lhs.y + rhs.y, z: lhs.z + rhs.z, w: lhs.w + rhs.w)
    }
}

// MARK: - Angular Velocity Integration

public extension SimQuaternion {
    /// Integrates rotation with angular velocity over a time step.
    ///
    /// Uses the standard quaternion derivative: q' = 0.5 * ω * q
    /// where ω is treated as a pure quaternion (0, ωx, ωy, ωz).
    ///
    /// - Parameters:
    ///   - angularVelocity: Angular velocity vector in radians per second (world space).
    ///   - deltaTime: Time step in seconds.
    /// - Returns: The new rotation quaternion, normalized.
    func integrated(angularVelocity: SimVec3, deltaTime: Float) -> SimQuaternion {
        // Convert angular velocity to a pure quaternion (w=0)
        let omegaQuat = SimQuaternion(
            x: angularVelocity.x,
            y: angularVelocity.y,
            z: angularVelocity.z,
            w: 0
        )

        // Quaternion derivative: dq/dt = 0.5 * ω * q
        let derivative = omegaQuat.multiplied(by: self) * 0.5

        // Euler integration: q_new = q + dq/dt * dt
        let result = self + derivative * deltaTime

        // Normalize to maintain unit quaternion
        return result.normalized()
    }

    /// Converts to Euler angles (yaw, pitch, roll) in radians.
    /// Order: yaw (Y), pitch (X), roll (Z).
    var eulerAngles: SimVec3 {
        // Roll (Z-axis rotation)
        let sinrCosp = 2.0 * (Double(w) * Double(z) + Double(x) * Double(y))
        let cosrCosp = 1.0 - 2.0 * (Double(y) * Double(y) + Double(z) * Double(z))
        let roll = Float(atan2(sinrCosp, cosrCosp))

        // Pitch (X-axis rotation)
        let sinp = 2.0 * (Double(w) * Double(x) - Double(z) * Double(y))
        let pitch: Float
        if abs(sinp) >= 1 {
            pitch = Float(copysign(Double.pi / 2, sinp)) // Use 90 degrees if out of range
        } else {
            pitch = Float(asin(sinp))
        }

        // Yaw (Y-axis rotation)
        let sinyCosp = 2.0 * (Double(w) * Double(y) + Double(z) * Double(x))
        let cosyCosp = 1.0 - 2.0 * (Double(x) * Double(x) + Double(y) * Double(y))
        let yaw = Float(atan2(sinyCosp, cosyCosp))

        return SimVec3(x: pitch, y: yaw, z: roll)
    }
}
