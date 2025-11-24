// RealityKit UI tests are disabled in headless SwiftPM by default; enable with -DNUMEN_ENABLE_REALITYKIT_TESTS.
#if NUMEN_ENABLE_REALITYKIT_TESTS && canImport(RealityKit)
import RealityKit
import Testing
@testable import NumenCore
@testable import NumenRealityKit
@testable import NumenSimulation

@MainActor
@Suite(.serialized)
struct CameraRigHelperTests {
    @Test func orbitRigFollowsFirstEntity() async throws {
        guard RealityKitTestSupport.isAvailable() else { return }
        let rig = CameraRigHelper(configuration: .orbit(distance: 2.0, elevation: 0.5))

        let entity = EntityState(id: 1, transform: SimTransform(position: SimVec3(x: 0.5, y: 0, z: 0.25)))
        let snapshot = WorldSnapshot(
            tick: Tick(rawValue: 1),
            timestamp: .seconds(0),
            entities: [WorldSnapshot.EntityState(entity: entity.id, components: entity.makeSnapshotComponents())]
        )

        rig.update(with: snapshot)

        let transform = rig.currentTransform
        #expect(abs(transform.translation.x - 0.5) < 0.001)
        #expect(abs(transform.translation.y - 0.5) < 0.001)
        #expect(abs(transform.translation.z - 2.25) < 0.001)
    }

    @Test func chaseRigUsesTargetYawForOffset() async throws {
        guard RealityKitTestSupport.isAvailable() else { return }
        let rig = CameraRigHelper(configuration: .chase())

        let entity = EntityState(
            id: 7,
            transform: SimTransform(position: SimVec3(x: 0, y: 0, z: 0), rotation: SimAngle(radians: .pi / 2))
        )

        let snapshot = WorldSnapshot(
            tick: Tick(rawValue: 2),
            timestamp: .seconds(0.016),
            entities: [WorldSnapshot.EntityState(entity: entity.id, components: entity.makeSnapshotComponents())]
        )

        rig.update(with: snapshot)

        let transform = rig.currentTransform
        #expect(abs(transform.translation.x + 2.5) < 0.001)
        #expect(abs(transform.translation.y - 1.2) < 0.001)
        #expect(abs(transform.translation.z - 0.0) < 0.001)
    }

    @Test func deviceMotionOrientationIsPreferred() async throws {
        guard RealityKitTestSupport.isAvailable() else { return }
        let controls = CameraRigControls(
            scheme: .deviceMotion,
            manual: CameraManualControl(distance: 1.0),
            deviceMotionTransform: { SimTransform(position: .zero, rotation: SimAngle(radians: .pi / 4)) }
        )
        let rig = CameraRigHelper(configuration: .orbit(distance: 1.0, elevation: 0.2, controls: controls))

        let entity = EntityState(id: 3, transform: .identity)
        let snapshot = WorldSnapshot(
            tick: Tick(rawValue: 3),
            timestamp: .seconds(0.032),
            entities: [WorldSnapshot.EntityState(entity: entity.id, components: entity.makeSnapshotComponents())]
        )

        rig.update(with: snapshot)

        let yaw = SimAngle(yawFrom: rig.currentTransform.rotation)
        #expect(abs(abs(yaw.radians) - (.pi / 4)) < 0.01)
    }

    @Test func manualPitchIsAppliedInManualScheme() async throws {
        guard RealityKitTestSupport.isAvailable() else { return }
        let controls = CameraRigControls(scheme: .manual, manual: CameraManualControl(yaw: SimAngle(radians: 0), pitch: .pi / 6, distance: 1.5))
        let rig = CameraRigHelper(configuration: .orbit(distance: 1.0, elevation: 0.2, controls: controls))

        let entity = EntityState(id: 5, transform: .identity)
        let snapshot = WorldSnapshot(
            tick: Tick(rawValue: 6),
            timestamp: .seconds(0.048),
            entities: [WorldSnapshot.EntityState(entity: entity.id, components: entity.makeSnapshotComponents())]
        )

        rig.update(with: snapshot)

        let orientation = rig.currentTransform.rotation
        let forward = simd_act(orientation, SIMD3<Float>(0, 0, -1))
        #expect(abs(forward.y) > 0.45) // pitched roughly 30 degrees away from horizontal
    }

    @Test func manualYawInfluencesOrientationInFreeFly() async throws {
        guard RealityKitTestSupport.isAvailable() else { return }
        let controls = CameraRigControls(
            scheme: .manual,
            manual: CameraManualControl(yaw: SimAngle(radians: .pi / 3), pitch: 0.0, distance: 1.0)
        )
        let rig = CameraRigHelper(configuration: .freeFly(controls: controls))

        let entity = EntityState(id: 11, transform: .identity)
        let snapshot = WorldSnapshot(
            tick: Tick(rawValue: 7),
            timestamp: .seconds(0.064),
            entities: [WorldSnapshot.EntityState(entity: entity.id, components: entity.makeSnapshotComponents())]
        )

        rig.update(with: snapshot)

        let forward = simd_act(rig.currentTransform.rotation, SIMD3<Float>(0, 0, -1))
        let expectedForward = controls.manual.yaw.applying(to: SimVec3(x: 0, y: 0, z: -1)).simdVector
        #expect(abs(forward.x - expectedForward.x) < 0.01)
        #expect(abs(forward.z - expectedForward.z) < 0.01)
        #expect(abs(forward.y) < 0.01)
    }

    @Test func cameraRigSmoothsTowardTarget() async throws {
        guard RealityKitTestSupport.isAvailable() else { return }
        let rig = CameraRigHelper(configuration: CameraRigConfiguration(preset: .orbit(distance: 2, elevation: 0.6), smoothingFactor: 0.5))

        let baseEntity = EntityState(id: 9, transform: .identity)
        var snapshot = WorldSnapshot(
            tick: Tick(rawValue: 4),
            timestamp: .seconds(0.048),
            entities: [WorldSnapshot.EntityState(entity: baseEntity.id, components: baseEntity.makeSnapshotComponents())]
        )

        rig.update(with: snapshot)

        let advancedEntity = EntityState(id: 9, transform: SimTransform(position: SimVec3(x: 2, y: 0, z: 0)))
        snapshot = WorldSnapshot(
            tick: Tick(rawValue: 5),
            timestamp: .seconds(0.064),
            entities: [WorldSnapshot.EntityState(entity: advancedEntity.id, components: advancedEntity.makeSnapshotComponents())]
        )

        rig.update(with: snapshot)

        let transform = rig.currentTransform
        #expect(abs(transform.translation.x - 1.0) < 0.01)
        #expect(abs(transform.translation.z - 2.0) < 0.01)
    }
}
#endif
