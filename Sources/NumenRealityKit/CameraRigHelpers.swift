#if canImport(RealityKit)
import Foundation
import RealityKit
import simd
import NumenCore
import NumenSimulation

/// Supported camera rig presets that compute desired placement relative to a simulation target.
public enum CameraRigPreset: Sendable {
    case orbit(distance: Float = 2.5, elevation: Float = 0.6)
    case chase(offset: SimVec3 = SimVec3(x: 0, y: 1.2, z: -2.5))
    case freeFly
}

/// Manual control state that higher layers can drive from keyboard/controller input.
public struct CameraManualControl: Sendable {
    public var yaw: SimAngle
    public var pitch: Float
    public var distance: Float
    public var translation: SimVec3

    public init(yaw: SimAngle = .zero, pitch: Float = -0.25, distance: Float = 2.5, translation: SimVec3 = .zero) {
        self.yaw = yaw
        self.pitch = pitch
        self.distance = distance
        self.translation = translation
    }

    /// Applies incremental input in radians + world-space meters.
    public mutating func apply(lookDelta: SimVec2 = .zero, zoomDelta: Float = 0, translate delta: SimVec3 = .zero) {
        yaw = SimAngle(radians: yaw.radians + lookDelta.x).wrapped()
        pitch = SimMath.clamp(pitch + lookDelta.y, min: -0.95, max: 0.95)
        distance = max(0.25, distance + zoomDelta)
        translation = translation.adding(delta)
    }
}

/// Describes how the rig should orient and how to source control input.
public struct CameraRigControls: Sendable {
    public enum Scheme: Sendable {
        case deviceMotion
        case manual
    }

    public var scheme: Scheme
    public var manual: CameraManualControl
    public var deviceMotionTransform: (@Sendable () -> SimTransform?)?

    public init(
        scheme: Scheme = .manual,
        manual: CameraManualControl = CameraManualControl(),
        deviceMotionTransform: (@Sendable () -> SimTransform?)? = nil
    ) {
        self.scheme = scheme
        self.manual = manual
        self.deviceMotionTransform = deviceMotionTransform
    }
}

/// Configuration bag used by rig helpers to resolve targets and smoothing behavior.
public struct CameraRigConfiguration: Sendable {
    public var preset: CameraRigPreset
    public var controls: CameraRigControls
    public var smoothingFactor: Float
    public var targetEntity: EntityID?
    public var targetSelector: (@Sendable (WorldSnapshot) -> WorldSnapshot.EntityState?)?

    public init(
        preset: CameraRigPreset = .orbit(),
        controls: CameraRigControls = CameraRigControls(),
        smoothingFactor: Float = 0.18,
        targetEntity: EntityID? = nil,
        targetSelector: (@Sendable (WorldSnapshot) -> WorldSnapshot.EntityState?)? = nil
    ) {
        self.preset = preset
        self.controls = controls
        self.smoothingFactor = smoothingFactor
        self.targetEntity = targetEntity
        self.targetSelector = targetSelector
    }

    public static func orbit(distance: Float = 2.5, elevation: Float = 0.6, controls: CameraRigControls = CameraRigControls()) -> CameraRigConfiguration {
        CameraRigConfiguration(preset: .orbit(distance: distance, elevation: elevation), controls: controls)
    }

    public static func chase(offset: SimVec3 = SimVec3(x: 0, y: 1.2, z: -2.5), controls: CameraRigControls = CameraRigControls()) -> CameraRigConfiguration {
        CameraRigConfiguration(preset: .chase(offset: offset), controls: controls)
    }

    public static func freeFly(controls: CameraRigControls = CameraRigControls()) -> CameraRigConfiguration {
        CameraRigConfiguration(preset: .freeFly, controls: controls)
    }
}

/// Camera helper that tracks entities in the latest `WorldSnapshot`, smoothing movement with
/// the same interpolation semantics used by simulation transforms.
@MainActor
public final class CameraRigHelper: Sendable {
    public let anchor: AnchorEntity
    public let camera: Entity

    private var configuration: CameraRigConfiguration
    private var lastTransform: SimTransform?

    /// Cached decoder to avoid allocating new JSONDecoder every frame
    private let jsonDecoder = JSONDecoder()

    public init(configuration: CameraRigConfiguration = CameraRigConfiguration()) {
        self.configuration = configuration
        self.anchor = AnchorEntity(world: .zero)

        let cameraEntity = Entity()
        cameraEntity.components.set(PerspectiveCameraComponent())
        self.camera = cameraEntity
        anchor.addChild(cameraEntity)
    }

    public func install(in scene: Scene) {
        if anchor.scene == nil {
            scene.addAnchor(anchor)
        }
    }

    public func updateConfiguration(_ configuration: CameraRigConfiguration) {
        self.configuration = configuration
    }

    public var currentTransform: Transform {
        camera.transform
    }

    public func update(with snapshot: WorldSnapshot, deltaTime: Duration = .milliseconds(16)) {
        guard let targetState = resolveTarget(in: snapshot),
              let targetTransform = decodeTransform(for: targetState) else { return }

        let desired = desiredCameraTransform(target: targetTransform)
        let smoothed = smooth(target: desired)
        apply(smoothed, lookAt: targetTransform.position.simdVector)
    }

    // MARK: - Internals

    private func resolveTarget(in snapshot: WorldSnapshot) -> WorldSnapshot.EntityState? {
        if let selector = configuration.targetSelector, let chosen = selector(snapshot) {
            return chosen
        }
        if let id = configuration.targetEntity {
            return snapshot.entities.first { $0.entity == id }
        }
        return snapshot.entities.first
    }

    private func desiredCameraTransform(target: SimTransform) -> SimTransform {
        switch configuration.preset {
        case let .orbit(distance, elevation):
            return orbitTransform(target: target, distance: distance, elevation: elevation)
        case let .chase(offset):
            return chaseTransform(target: target, offset: offset)
        case .freeFly:
            return freeFlyTransform(target: target)
        }
    }

    private func smooth(target: SimTransform) -> SimTransform {
        let factor = SimMath.clamp(configuration.smoothingFactor, min: 0, max: 1)
        guard let lastTransform else {
            self.lastTransform = target
            return target
        }
        let blended = lastTransform.interpolated(to: target, t: factor)
        self.lastTransform = blended
        return blended
    }

    private func apply(_ transform: SimTransform, lookAt focus: SIMD3<Float>) {
        let position = transform.position.simdVector
        let orientation: simd_quatf

        switch configuration.controls.scheme {
        case .deviceMotion:
            if let deviceTransform = configuration.controls.deviceMotionTransform?() {
                orientation = deviceTransform.realityKitTransform().rotation
            } else {
                orientation = lookRotation(from: position, to: focus)
            }
        case .manual:
            orientation = manualOrientation(for: transform)
        }

        camera.transform = Transform(scale: transform.scale.simdVector, rotation: orientation, translation: position)
    }

    private func manualOrientation(for transform: SimTransform) -> simd_quatf {
        // Favor the rig's yaw (potentially smoothed) and layer in manual pitch so look input
        // drives the camera orientation rather than re-locking to the target each frame.
        let yawOrientation = transform.rotation.quaternion
        return applyPitch(configuration.controls.manual.pitch, to: yawOrientation)
    }

    private func orbitTransform(target: SimTransform, distance: Float, elevation: Float) -> SimTransform {
        let controls = configuration.controls
        let yaw = controls.manual.yaw
        let offset = SimVec3(x: 0, y: elevation, z: distance)
        let rotatedOffset = yaw.applying(to: offset)
        let position = target.position.adding(rotatedOffset).adding(controls.manual.translation)
        return SimTransform(position: position, rotation: yaw, scale: .one)
    }

    private func chaseTransform(target: SimTransform, offset: SimVec3) -> SimTransform {
        let yaw = target.rotation
        let rotatedOffset = yaw.applying(to: offset)
        let position = target.position.adding(rotatedOffset)
        return SimTransform(position: position, rotation: yaw, scale: .one)
    }

    private func freeFlyTransform(target: SimTransform) -> SimTransform {
        let controls = configuration.controls
        let yaw = controls.manual.yaw
        let position = target.position
            .adding(controls.manual.translation)
            .adding(yaw.applying(to: SimVec3(x: 0, y: 0, z: controls.manual.distance)))
        return SimTransform(position: position, rotation: yaw, scale: .one)
    }

    private func decodeTransform(for entity: WorldSnapshot.EntityState) -> SimTransform? {
        for component in entity.components where component.identifier.rawValue == transformComponentID {
            let data = Data(component.payload.bytes)
            if let decoded = try? jsonDecoder.decode(TransformPayload.self, from: data) {
                return decoded.transform
            }
        }
        return nil
    }

    private func lookRotation(from position: SIMD3<Float>, to target: SIMD3<Float>, up: SIMD3<Float> = SIMD3<Float>(0, 1, 0)) -> simd_quatf {
        let forward = simd_normalize(target - position)
        if simd_length_squared(forward) < 0.0001 {
            return simd_quatf(angle: 0, axis: up)
        }

        let right = simd_normalize(simd_cross(up, forward))
        let correctedUp = simd_cross(forward, right)
        let basis = float3x3(columns: (right, correctedUp, forward))
        return simd_quatf(basis)
    }

    private func applyPitch(_ pitch: Float, to orientation: simd_quatf) -> simd_quatf {
        guard abs(pitch) > 0.0001 else { return orientation }
        // Rotate around the camera's local right axis so pitch remains relative to current yaw/look direction.
        let right = simd_act(orientation, SIMD3<Float>(1, 0, 0))
        let pitchRotation = simd_quatf(angle: pitch, axis: right)
        return simd_normalize(pitchRotation * orientation)
    }

    private let transformComponentID = "entity.transform"

    private struct TransformPayload: Decodable {
        var transform: SimTransform
    }
}
#endif
