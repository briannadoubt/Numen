import Foundation

/// Axis-aligned transform that keeps deterministic simulation math decoupled
/// from RealityKit. Only yaw rotation is represented today, matching the
/// right-handed, Y-up frame outlined in project/ARCHITECTURE.md §3.1/§5.
@frozen
public struct SimTransform: Sendable, Codable, Hashable {
    public var position: SimVec3
    public var rotation: SimAngle
    public var scale: SimVec3

    @usableFromInline
    enum Representation: UInt8, Codable, Sendable {
        case forward
        case inverse
    }

    @usableFromInline
    var representation: Representation

    public init(position: SimVec3 = .zero, rotation: SimAngle = .zero, scale: SimVec3 = .one) {
        self.init(position: position, rotation: rotation, scale: scale, representation: .forward)
    }

    @usableFromInline
    init(position: SimVec3, rotation: SimAngle, scale: SimVec3, representation: Representation) {
        self.position = position
        self.rotation = rotation
        self.scale = scale
        self.representation = representation
    }

    public static let identity = SimTransform()
}

public extension SimTransform {
    /// Applies the transform to a point in local space. We intentionally avoid
    /// RealityKit's SIMD helpers so Linux + macOS builds share identical math.
    func applying(to point: SimVec3) -> SimVec3 {
        switch representation {
        case .forward:
            let scaled = point.multiplied(by: scale)
            let rotated = rotation.applying(to: scaled)
            return rotated.adding(position)
        case .inverse:
            let translated = point.subtracting(position)
            let rotated = rotation.applying(to: translated)
            return rotated.multiplied(by: scale)
        }
    }

    /// Hierarchically composes this transform with a child/local transform. The
    /// parent rotation + scale are applied before the child offset, mirroring
    /// standard TRS evaluation order.
    func composed(with child: SimTransform) -> SimTransform {
        precondition(representation == .forward && child.representation == .forward, "SimTransform.composed expects forward transforms")
        return SimTransform(
            position: applying(to: child.position),
            rotation: rotation.adding(child.rotation),
            scale: scale * child.scale
        )
    }

    func inverted(tolerance: Float = SimMath.defaultTolerance) -> SimTransform {
        let nextScale = scale.reciprocal(tolerance: tolerance)
        let nextRotation = rotation.inverse
        switch representation {
        case .forward:
            return SimTransform(position: position, rotation: nextRotation, scale: nextScale, representation: .inverse)
        case .inverse:
            return SimTransform(position: position, rotation: nextRotation, scale: nextScale, representation: .forward)
        }
    }

    func interpolated(to other: SimTransform, t: Float) -> SimTransform {
        precondition(representation == .forward && other.representation == .forward, "SimTransform.interpolated expects forward transforms")
        let clamped = SimMath.clamp01(t)
        return SimTransform(
            position: position.lerp(to: other.position, t: clamped),
            rotation: rotation.lerp(to: other.rotation, t: clamped),
            scale: scale.lerp(to: other.scale, t: clamped)
        )
    }
}
