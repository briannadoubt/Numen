import Foundation

/// Axis-aligned transform that keeps deterministic simulation math decoupled
/// from RealityKit. Only yaw rotation is represented today, matching the
/// right-handed, Y-up frame outlined in project/ARCHITECTURE.md §3.1/§5.
@frozen
public struct SimTransform: Sendable, Codable, Hashable {
    public var position: SimVec3
    public var rotation: SimAngle
    public var scale: SimVec3

    public init(position: SimVec3 = .zero, rotation: SimAngle = .zero, scale: SimVec3 = .one) {
        self.position = position
        self.rotation = rotation
        self.scale = scale
    }

    public static let identity = SimTransform()
}

public extension SimTransform {
    /// Applies the transform to a point in local space. We intentionally avoid
    /// RealityKit's SIMD helpers so Linux + macOS builds share identical math.
    func applying(to point: SimVec3) -> SimVec3 {
        let scaled = point.multiplied(by: scale)
        let rotated = rotation.applying(to: scaled)
        return rotated.adding(position)
    }

    /// Hierarchically composes this transform with a child/local transform. The
    /// parent rotation + scale are applied before the child offset, mirroring
    /// standard TRS evaluation order.
    func composed(with child: SimTransform) -> SimTransform {
        SimTransform(
            position: applying(to: child.position),
            rotation: rotation.adding(child.rotation),
            scale: scale * child.scale
        )
    }

    func inverted(tolerance: Float = SimMath.defaultTolerance) -> SimTransform {
        let invScale = scale.reciprocal(tolerance: tolerance)
        let invRotation = rotation.inverse
        let negatedPosition = SimVec3(x: -position.x, y: -position.y, z: -position.z)
        let rotated = invRotation.applying(to: negatedPosition)
        let invPosition = rotated.multiplied(by: invScale)
        return SimTransform(position: invPosition, rotation: invRotation, scale: invScale)
    }

    func interpolated(to other: SimTransform, t: Float) -> SimTransform {
        let clamped = SimMath.clamp01(t)
        return SimTransform(
            position: position.lerp(to: other.position, t: clamped),
            rotation: rotation.lerp(to: other.rotation, t: clamped),
            scale: scale.lerp(to: other.scale, t: clamped)
        )
    }
}
