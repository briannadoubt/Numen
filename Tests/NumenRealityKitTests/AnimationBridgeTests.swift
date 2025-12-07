#if NUMEN_ENABLE_REALITYKIT_TESTS
import Foundation
import NumenCore
import NumenSimulation
import Testing
@testable import NumenRealityKit

#if canImport(RealityKit)
import RealityKit
#endif

// MARK: - Bone Name Remapping Tests

@Test func boneNameRemappingIdentityReturnsOriginalName() {
    let remapping = BoneNameRemapping.identity
    #expect(remapping.resolveToRealityKit("spine") == "spine")
    #expect(remapping.resolveToSimulation("spine") == "spine")
}

@Test func boneNameRemappingFromSimulationToRK() {
    let remapping = BoneNameRemapping.from(simulationToRK: [
        "hips": "Hips",
        "spine": "Spine"
    ])

    #expect(remapping.resolveToRealityKit("hips") == "Hips")
    #expect(remapping.resolveToRealityKit("spine") == "Spine")
    #expect(remapping.resolveToRealityKit("unknown") == "unknown")
}

@Test func boneNameRemappingFromRKToSimulation() {
    let remapping = BoneNameRemapping.from(simulationToRK: [
        "hips": "Hips",
        "spine": "Spine"
    ])

    #expect(remapping.resolveToSimulation("Hips") == "hips")
    #expect(remapping.resolveToSimulation("Spine") == "spine")
    #expect(remapping.resolveToSimulation("Unknown") == "Unknown")
}

@Test func boneNameRemappingMixamoPreset() {
    let remapping = BoneNameRemapping.mixamo

    #expect(remapping.resolveToRealityKit("hips") == "mixamorig:Hips")
    #expect(remapping.resolveToRealityKit("leftArm") == "mixamorig:LeftArm")
    #expect(remapping.resolveToSimulation("mixamorig:Hips") == "hips")
}

// MARK: - Animation Rendering Configuration Tests

@Test func animationRenderingConfigurationDefaults() {
    let config = AnimationRenderingConfiguration.default

    #expect(config.isEnabled == true)
    #expect(config.interpolationEnabled == true)
}

@Test func animationRenderingConfigurationDisabled() {
    let config = AnimationRenderingConfiguration.disabled

    #expect(config.isEnabled == false)
}

@Test func animationRenderingConfigurationCustom() {
    let config = AnimationRenderingConfiguration(
        isEnabled: true,
        defaultRemapping: .mixamo,
        interpolationEnabled: false
    )

    #expect(config.isEnabled == true)
    #expect(config.interpolationEnabled == false)
}

// MARK: - Skeleton Bridge Tests (requires RealityKit)

@MainActor
@Test func skeletonBridgeInitializesWithSkeleton() async throws {
    guard RealityKitTestSupport.isAvailable() else { return }

    let skeleton = makeTestSkeleton()
    let bridge = SkeletonBridge(skeleton: skeleton)

    #expect(bridge.skeleton.id == skeleton.id)
    #expect(bridge.isMapped == false)
    #expect(bridge.mappedBoneCount == 0)
}

@MainActor
@Test func skeletonBridgeMapsToBones() async throws {
    guard RealityKitTestSupport.isAvailable() else { return }

    let skeleton = makeTestSkeleton()
    let bridge = SkeletonBridge(skeleton: skeleton)

    // Create entity hierarchy matching skeleton
    let root = Entity()
    let hips = Entity()
    hips.name = "hips"
    let spine = Entity()
    spine.name = "spine"
    let head = Entity()
    head.name = "head"

    root.addChild(hips)
    hips.addChild(spine)
    spine.addChild(head)

    let mappedCount = bridge.map(to: root)

    #expect(mappedCount == 3)
    #expect(bridge.isMapped == true)
    #expect(bridge.mappingCoverage == 1.0)
}

@MainActor
@Test func skeletonBridgeHandlesPartialMapping() async throws {
    guard RealityKitTestSupport.isAvailable() else { return }

    let skeleton = makeTestSkeleton()
    let bridge = SkeletonBridge(skeleton: skeleton)

    // Create entity hierarchy with only some bones
    let root = Entity()
    let hips = Entity()
    hips.name = "hips"
    root.addChild(hips)

    let mappedCount = bridge.map(to: root)

    #expect(mappedCount == 1)
    #expect(bridge.isMapped == true)
    #expect(bridge.mappingCoverage < 1.0)
    #expect(bridge.entity(for: 0) === hips)
}

@MainActor
@Test func skeletonBridgeResets() async throws {
    guard RealityKitTestSupport.isAvailable() else { return }

    let skeleton = makeTestSkeleton()
    let bridge = SkeletonBridge(skeleton: skeleton)

    let root = Entity()
    let hips = Entity()
    hips.name = "hips"
    root.addChild(hips)

    bridge.map(to: root)
    #expect(bridge.isMapped == true)

    bridge.reset()
    #expect(bridge.isMapped == false)
    #expect(bridge.mappedBoneCount == 0)
}

// MARK: - Pose Synchronizer Tests

@MainActor
@Test func poseSynchronizerAppliesPose() async throws {
    guard RealityKitTestSupport.isAvailable() else { return }

    let skeleton = makeTestSkeleton()
    let bridge = SkeletonBridge(skeleton: skeleton)

    // Create entity hierarchy
    let root = Entity()
    let hips = Entity()
    hips.name = "hips"
    root.addChild(hips)

    bridge.map(to: root)

    let synchronizer = PoseSynchronizer(bridge: bridge)

    // Create a pose with translation
    let pose = Pose(boneTransforms: [
        BoneTransform(position: SimVec3(x: 1, y: 2, z: 3)),
        BoneTransform(position: .zero),
        BoneTransform(position: .zero)
    ])

    synchronizer.update(pose: pose, tick: 1)
    synchronizer.apply(alpha: 1.0)

    // Check that the entity was updated
    #expect(hips.transform.translation.x == 1)
    #expect(hips.transform.translation.y == 2)
    #expect(hips.transform.translation.z == 3)
}

@MainActor
@Test func poseSynchronizerInterpolatesPoses() async throws {
    guard RealityKitTestSupport.isAvailable() else { return }

    let skeleton = makeTestSkeleton()
    let bridge = SkeletonBridge(skeleton: skeleton)

    let root = Entity()
    let hips = Entity()
    hips.name = "hips"
    root.addChild(hips)

    bridge.map(to: root)

    let synchronizer = PoseSynchronizer(bridge: bridge)
    synchronizer.interpolationEnabled = true

    // First pose
    let pose1 = Pose(boneTransforms: [
        BoneTransform(position: SimVec3(x: 0, y: 0, z: 0)),
        BoneTransform(),
        BoneTransform()
    ])
    synchronizer.update(pose: pose1, tick: 1)
    synchronizer.apply(alpha: 1.0)

    // Second pose
    let pose2 = Pose(boneTransforms: [
        BoneTransform(position: SimVec3(x: 10, y: 0, z: 0)),
        BoneTransform(),
        BoneTransform()
    ])
    synchronizer.update(pose: pose2, tick: 2)

    // Apply with 50% interpolation
    synchronizer.apply(alpha: 0.5)

    // Should be interpolated
    #expect(hips.transform.translation.x == 5)
}

// MARK: - Animation Rendering System Tests

@MainActor
@Test func animationRenderingSystemRegistersEntity() async throws {
    guard RealityKitTestSupport.isAvailable() else { return }

    let system = AnimationRenderingSystem()
    let skeleton = makeTestSkeleton()

    let root = Entity()
    let hips = Entity()
    hips.name = "hips"
    root.addChild(hips)

    system.register(
        entityID: EntityID(rawValue: 1),
        realityKitEntity: root,
        skeleton: skeleton
    )

    #expect(system.isRegistered(entityID: EntityID(rawValue: 1)))
    #expect(!system.isRegistered(entityID: EntityID(rawValue: 2)))
}

@MainActor
@Test func animationRenderingSystemUnregistersEntity() async throws {
    guard RealityKitTestSupport.isAvailable() else { return }

    let system = AnimationRenderingSystem()
    let skeleton = makeTestSkeleton()

    let root = Entity()
    system.register(
        entityID: EntityID(rawValue: 1),
        realityKitEntity: root,
        skeleton: skeleton
    )

    #expect(system.isRegistered(entityID: EntityID(rawValue: 1)))

    system.unregister(entityID: EntityID(rawValue: 1))

    #expect(!system.isRegistered(entityID: EntityID(rawValue: 1)))
}

@MainActor
@Test func animationRenderingSystemResets() async throws {
    guard RealityKitTestSupport.isAvailable() else { return }

    let system = AnimationRenderingSystem()
    let skeleton = makeTestSkeleton()

    let root = Entity()
    system.register(
        entityID: EntityID(rawValue: 1),
        realityKitEntity: root,
        skeleton: skeleton
    )
    system.register(
        entityID: EntityID(rawValue: 2),
        realityKitEntity: Entity(),
        skeleton: skeleton
    )

    system.reset()

    #expect(!system.isRegistered(entityID: EntityID(rawValue: 1)))
    #expect(!system.isRegistered(entityID: EntityID(rawValue: 2)))
}

// MARK: - Animation Bridge Component Tests

@MainActor
@Test func animationBridgeComponentSetup() async throws {
    guard RealityKitTestSupport.isAvailable() else { return }

    let skeleton = makeTestSkeleton()
    let component = AnimationBridgeComponent(
        entityID: EntityID(rawValue: 1),
        skeleton: skeleton
    )

    let root = Entity()
    let hips = Entity()
    hips.name = "hips"
    root.addChild(hips)

    let mappedCount = component.setup(with: root)

    #expect(mappedCount == 1)
    #expect(component.bridge.isMapped == true)
}

@MainActor
@Test func animationBridgeComponentUpdateAndApply() async throws {
    guard RealityKitTestSupport.isAvailable() else { return }

    let skeleton = makeTestSkeleton()
    let component = AnimationBridgeComponent(
        entityID: EntityID(rawValue: 1),
        skeleton: skeleton
    )

    let root = Entity()
    let hips = Entity()
    hips.name = "hips"
    root.addChild(hips)

    component.setup(with: root)

    let pose = Pose(boneTransforms: [
        BoneTransform(position: SimVec3(x: 5, y: 5, z: 5)),
        BoneTransform(),
        BoneTransform()
    ])

    component.update(pose: pose, tick: 1)
    component.apply(alpha: 1.0)

    #expect(hips.transform.translation.x == 5)
    #expect(hips.transform.translation.y == 5)
    #expect(hips.transform.translation.z == 5)
}

@MainActor
@Test func animationBridgeComponentRespectsIsActive() async throws {
    guard RealityKitTestSupport.isAvailable() else { return }

    let skeleton = makeTestSkeleton()
    let component = AnimationBridgeComponent(
        entityID: EntityID(rawValue: 1),
        skeleton: skeleton
    )

    let root = Entity()
    let hips = Entity()
    hips.name = "hips"
    root.addChild(hips)

    component.setup(with: root)

    // Disable component
    component.isActive = false

    let pose = Pose(boneTransforms: [
        BoneTransform(position: SimVec3(x: 10, y: 10, z: 10)),
        BoneTransform(),
        BoneTransform()
    ])

    component.update(pose: pose, tick: 1)
    component.apply(alpha: 1.0)

    // Should not update when inactive
    #expect(hips.transform.translation.x == 0)
}

// MARK: - Animation Bridge Registry Tests

@MainActor
@Test func animationBridgeRegistryRegistersAndRetrieves() async throws {
    guard RealityKitTestSupport.isAvailable() else { return }

    let registry = AnimationBridgeRegistry()
    let skeleton = makeTestSkeleton()

    let component = AnimationBridgeComponent(
        entityID: EntityID(rawValue: 42),
        skeleton: skeleton
    )

    registry.register(component)

    let retrieved = registry.bridge(for: EntityID(rawValue: 42))
    #expect(retrieved != nil)
    #expect(retrieved?.entityID == EntityID(rawValue: 42))
}

@MainActor
@Test func animationBridgeRegistryRemoves() async throws {
    guard RealityKitTestSupport.isAvailable() else { return }

    let registry = AnimationBridgeRegistry()
    let skeleton = makeTestSkeleton()

    let component = AnimationBridgeComponent(
        entityID: EntityID(rawValue: 42),
        skeleton: skeleton
    )

    registry.register(component)
    let removed = registry.remove(entityID: EntityID(rawValue: 42))

    #expect(removed != nil)
    #expect(registry.bridge(for: EntityID(rawValue: 42)) == nil)
}

@MainActor
@Test func animationBridgeRegistryAppliesAll() async throws {
    guard RealityKitTestSupport.isAvailable() else { return }

    let registry = AnimationBridgeRegistry()
    let skeleton = makeTestSkeleton()

    // Create two entities with bridges
    let root1 = Entity()
    let hips1 = Entity()
    hips1.name = "hips"
    root1.addChild(hips1)

    let root2 = Entity()
    let hips2 = Entity()
    hips2.name = "hips"
    root2.addChild(hips2)

    let component1 = AnimationBridgeComponent(entityID: EntityID(rawValue: 1), skeleton: skeleton)
    component1.setup(with: root1)

    let component2 = AnimationBridgeComponent(entityID: EntityID(rawValue: 2), skeleton: skeleton)
    component2.setup(with: root2)

    registry.register(component1)
    registry.register(component2)

    // Update poses
    let pose1 = Pose(boneTransforms: [
        BoneTransform(position: SimVec3(x: 1, y: 0, z: 0)),
        BoneTransform(),
        BoneTransform()
    ])
    let pose2 = Pose(boneTransforms: [
        BoneTransform(position: SimVec3(x: 2, y: 0, z: 0)),
        BoneTransform(),
        BoneTransform()
    ])

    registry.update(poses: [
        EntityID(rawValue: 1): pose1,
        EntityID(rawValue: 2): pose2
    ], tick: 1)

    registry.applyAll(alpha: 1.0)

    #expect(hips1.transform.translation.x == 1)
    #expect(hips2.transform.translation.x == 2)
}

// MARK: - Helpers

private func makeTestSkeleton() -> Skeleton {
    Skeleton(
        id: SkeletonID(rawValue: "test-skeleton"),
        bones: [
            Bone(name: "hips", parentIndex: nil),
            Bone(name: "spine", parentIndex: 0),
            Bone(name: "head", parentIndex: 1)
        ],
        rootBoneIndex: 0
    )
}
#endif
