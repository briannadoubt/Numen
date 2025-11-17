#if canImport(RealityKit)
import RealityKit
import simd

/// Optional RealityKit bridging hooks kept out of the deterministic code path.
public extension SimVec2 {
    init(_ vector: SIMD2<Float>) {
        self.init(x: vector.x, y: vector.y)
    }

    var simdVector: SIMD2<Float> {
        SIMD2(x, y)
    }
}

public extension SimVec3 {
    init(_ vector: SIMD3<Float>) {
        self.init(x: vector.x, y: vector.y, z: vector.z)
    }

    var simdVector: SIMD3<Float> {
        SIMD3(x, y, z)
    }
}

public extension SimAngle {
    init(yawFrom quaternion: simd_quatf) {
        let matrix = float3x3(quaternion)
        let yaw = atan2f(matrix[0][2], matrix[0][0])
        self.init(radians: yaw)
    }

    var quaternion: simd_quatf {
        simd_quatf(angle: radians, axis: SIMD3<Float>(0, 1, 0))
    }
}

public extension SimTransform {
    init(_ transform: Transform) {
        self.init(
            position: SimVec3(transform.translation),
            rotation: SimAngle(yawFrom: transform.rotation),
            scale: SimVec3(transform.scale)
        )
    }

    func realityKitTransform() -> Transform {
        precondition(representation == .forward, "RealityKit bridging only supports forward transforms")
        return Transform(scale: scale.simdVector, rotation: rotation.quaternion, translation: position.simdVector)
    }
}
#endif
