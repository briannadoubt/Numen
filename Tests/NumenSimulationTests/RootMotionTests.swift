import Foundation
import Testing
@testable import NumenCore
@testable import NumenSimulation

// MARK: - Test Helpers

private func createTestSkeleton() -> Skeleton {
    Skeleton(
        id: "test_skeleton",
        bones: [
            Bone(name: "root", parentIndex: nil, bindPose: .identity),
            Bone(name: "spine", parentIndex: 0, bindPose: BoneTransform(position: SimVec3(x: 0, y: 1, z: 0))),
            Bone(name: "head", parentIndex: 1, bindPose: BoneTransform(position: SimVec3(x: 0, y: 0.5, z: 0)))
        ]
    )
}

private func createWalkClipRegistry() -> AnimationClipRegistry {
    let registry = AnimationClipRegistry()

    // Walk clip - moves 2 units forward over 1 second
    registry.register(AnimationClip(
        id: "walk",
        name: "Walk",
        duration: 1.0,
        curves: [
            "root": BoneCurve(
                positionKeys: [
                    VectorKeyframe(time: 0, value: SimVec3(x: 0, y: 0, z: 0)),
                    VectorKeyframe(time: 1, value: SimVec3(x: 0, y: 0, z: 2))
                ]
            )
        ]
    ))

    // Run clip - moves 4 units forward over 0.5 seconds
    registry.register(AnimationClip(
        id: "run",
        name: "Run",
        duration: 0.5,
        curves: [
            "root": BoneCurve(
                positionKeys: [
                    VectorKeyframe(time: 0, value: SimVec3(x: 0, y: 0, z: 0)),
                    VectorKeyframe(time: 0.5, value: SimVec3(x: 0, y: 0, z: 4))
                ]
            )
        ]
    ))

    // Turn clip - rotates 90 degrees (π/2) over 1 second
    registry.register(AnimationClip(
        id: "turn",
        name: "Turn",
        duration: 1.0,
        curves: [
            "root": BoneCurve(
                rotationKeys: [
                    RotationKeyframe(time: 0, value: .identity),
                    RotationKeyframe(time: 1, value: SimQuaternion(axis: SimVec3(x: 0, y: 1, z: 0), angle: .pi / 2))
                ]
            )
        ]
    ))

    // Idle clip - no movement
    registry.register(AnimationClip(
        id: "idle",
        name: "Idle",
        duration: 1.0,
        curves: [
            "root": BoneCurve(
                positionKeys: [VectorKeyframe(time: 0, value: .zero)]
            )
        ]
    ))

    return registry
}

// MARK: - Root Motion Configuration Tests

@Test func rootMotionConfigurationDefaults() async throws {
    let config = RootMotionConfiguration()

    #expect(config.translationEnabled == true)
    #expect(config.rotationEnabled == true)
    #expect(config.blendFactor == 1.0)
    #expect(config.resetRootBone == true)
}

@Test func rootMotionConfigurationDisabled() async throws {
    let config = RootMotionConfiguration.disabled

    #expect(config.translationEnabled == false)
    #expect(config.rotationEnabled == false)
    #expect(config.blendFactor == 0)
}

@Test func rootMotionConfigurationTranslationOnly() async throws {
    let config = RootMotionConfiguration.translationOnly(blend: 0.8)

    #expect(config.translationEnabled == true)
    #expect(config.rotationEnabled == false)
    #expect(abs(config.blendFactor - 0.8) < 0.001)
}

@Test func rootMotionConfigurationRotationOnly() async throws {
    let config = RootMotionConfiguration.rotationOnly(blend: 0.5)

    #expect(config.translationEnabled == false)
    #expect(config.rotationEnabled == true)
    #expect(abs(config.blendFactor - 0.5) < 0.001)
}

// MARK: - Root Motion Delta Tests

@Test func rootMotionDeltaZero() async throws {
    let delta = RootMotionDelta.zero

    #expect(delta.translation == .zero)
    #expect(delta.rotation.x == 0)
    #expect(delta.rotation.y == 0)
    #expect(delta.rotation.z == 0)
    #expect(abs(delta.rotation.w - 1.0) < 0.001)
}

@Test func rootMotionDeltaCombined() async throws {
    let delta1 = RootMotionDelta(translation: SimVec3(x: 1, y: 0, z: 0))
    let delta2 = RootMotionDelta(translation: SimVec3(x: 0, y: 0, z: 2))

    let combined = delta1.combined(with: delta2)

    #expect(abs(combined.translation.x - 1.0) < 0.001)
    #expect(abs(combined.translation.z - 2.0) < 0.001)
}

@Test func rootMotionDeltaScaled() async throws {
    let delta = RootMotionDelta(translation: SimVec3(x: 2, y: 0, z: 4))
    let scaled = delta.scaled(by: 0.5)

    #expect(abs(scaled.translation.x - 1.0) < 0.001)
    #expect(abs(scaled.translation.z - 2.0) < 0.001)
}

@Test func rootMotionDeltaWorldTransform() async throws {
    // Translation in +Z (forward in animation space)
    let delta = RootMotionDelta(translation: SimVec3(x: 0, y: 0, z: 1))

    // Entity facing +X (90 degrees yaw)
    let worldDelta = delta.transformedToWorld(entityYaw: .pi / 2)

    // After rotation by 90 degrees, +Z becomes +X
    // cos(π/2) ≈ 0, sin(π/2) ≈ 1
    // x' = x*cos - z*sin = 0*0 - 1*1 = -1
    // z' = x*sin + z*cos = 0*1 + 1*0 = 0
    // So +Z rotates to -X
    #expect(abs(worldDelta.translation.x - (-1.0)) < 0.01)
    #expect(abs(worldDelta.translation.z) < 0.01)
}

// MARK: - Root Motion Extraction Tests

@Test func rootMotionExtractorInitializes() async throws {
    let skeleton = createTestSkeleton()
    let registry = createWalkClipRegistry()
    let clip = registry.clip(id: "walk")!

    var state = RootMotionState(configuration: .full)

    // First extraction should initialize and return zero
    let delta = RootMotionExtractor.extractDelta(
        state: &state,
        currentTime: 0,
        clip: clip,
        skeleton: skeleton
    )

    #expect(state.isInitialized == true)
    #expect(delta.translation == .zero)
}

@Test func rootMotionExtractorTranslation() async throws {
    let skeleton = createTestSkeleton()
    let registry = createWalkClipRegistry()
    let clip = registry.clip(id: "walk")!

    var state = RootMotionState(configuration: .full)

    // Initialize
    _ = RootMotionExtractor.extractDelta(
        state: &state,
        currentTime: 0,
        clip: clip,
        skeleton: skeleton
    )

    // Extract at 0.5 seconds - should have moved 1 unit in Z
    let delta = RootMotionExtractor.extractDelta(
        state: &state,
        currentTime: 0.5,
        clip: clip,
        skeleton: skeleton
    )

    #expect(abs(delta.translation.z - 1.0) < 0.01)
}

@Test func rootMotionExtractorAccumulates() async throws {
    let skeleton = createTestSkeleton()
    let registry = createWalkClipRegistry()
    let clip = registry.clip(id: "walk")!

    var state = RootMotionState(configuration: .full)

    // Initialize
    _ = RootMotionExtractor.extractDelta(
        state: &state,
        currentTime: 0,
        clip: clip,
        skeleton: skeleton
    )

    // Extract twice
    _ = RootMotionExtractor.extractDelta(
        state: &state,
        currentTime: 0.25,
        clip: clip,
        skeleton: skeleton
    )

    _ = RootMotionExtractor.extractDelta(
        state: &state,
        currentTime: 0.5,
        clip: clip,
        skeleton: skeleton
    )

    // Accumulated delta should be 1 unit in Z
    #expect(abs(state.accumulatedDelta.translation.z - 1.0) < 0.01)
}

@Test func rootMotionExtractorHandlesLoop() async throws {
    let skeleton = createTestSkeleton()
    let registry = createWalkClipRegistry()
    let clip = registry.clip(id: "walk")!

    var state = RootMotionState(configuration: .full)

    // Initialize at end of clip
    _ = RootMotionExtractor.extractDelta(
        state: &state,
        currentTime: 0.9,
        clip: clip,
        skeleton: skeleton
    )

    // Loop back to start - this should still accumulate motion
    let delta = RootMotionExtractor.extractDelta(
        state: &state,
        currentTime: 0.1,
        clip: clip,
        skeleton: skeleton,
        looped: true
    )

    // From 0.9 to 1.0 = 0.2 units, plus from 0.0 to 0.1 = 0.2 units = 0.4 total
    #expect(abs(delta.translation.z - 0.4) < 0.1)
}

@Test func rootMotionExtractorTranslationOnlyConfig() async throws {
    let skeleton = createTestSkeleton()
    let registry = createWalkClipRegistry()
    let clip = registry.clip(id: "turn")!

    var state = RootMotionState(configuration: .translationOnly())

    // Initialize
    _ = RootMotionExtractor.extractDelta(
        state: &state,
        currentTime: 0,
        clip: clip,
        skeleton: skeleton
    )

    // Extract - should not include rotation
    let delta = RootMotionExtractor.extractDelta(
        state: &state,
        currentTime: 0.5,
        clip: clip,
        skeleton: skeleton
    )

    // Rotation should be identity since rotationEnabled is false
    #expect(abs(delta.rotation.w - 1.0) < 0.001)
}

// MARK: - Root Motion Component Tests

@Test func rootMotionComponentInitializes() async throws {
    let component = RootMotionComponent(configuration: .full)

    #expect(component.state.configuration.translationEnabled == true)
    #expect(component.worldDelta.translation == .zero)
    #expect(component.hasMotionThisTick == false)
}

@Test func rootMotionComponentInterpolation() async throws {
    var comp1 = RootMotionComponent()
    comp1.worldDelta = RootMotionDelta(translation: SimVec3(x: 0, y: 0, z: 0))

    var comp2 = RootMotionComponent()
    comp2.worldDelta = RootMotionDelta(translation: SimVec3(x: 0, y: 0, z: 2))

    let interpolated = comp1.interpolated(to: comp2, t: 0.5)

    #expect(abs(interpolated.worldDelta.translation.z - 1.0) < 0.001)
}

// MARK: - Character Controller Root Motion Tests

@Test func characterControllerRootMotionParametersDefault() async throws {
    let params = CharacterControllerParameters()

    #expect(params.rootMotionEnabled == false)
    #expect(params.rootMotionBlend == 1.0)
    #expect(params.rootMotionTranslation == true)
    #expect(params.rootMotionRotation == true)
}

@Test func characterControllerRootMotionEnabled() async throws {
    let params = CharacterControllerParameters(
        rootMotionEnabled: true,
        rootMotionBlend: 0.8
    )

    #expect(params.rootMotionEnabled == true)
    #expect(abs(params.rootMotionBlend - 0.8) < 0.001)
}

@Test func characterControllerSetRootMotion() async throws {
    var controller = CharacterController(
        parameters: CharacterControllerParameters(rootMotionEnabled: true)
    )

    controller.setRootMotion(
        translation: SimVec3(x: 0, y: 0, z: 1),
        yawDelta: 0.1,
        deltaTime: 0.016
    )

    // Velocity should be translation / deltaTime
    #expect(abs(controller.rootMotionVelocity.z - (1.0 / 0.016)) < 1.0)
    #expect(abs(controller.rootMotionYawDelta - 0.1) < 0.001)
}

@Test func characterControllerClearRootMotion() async throws {
    var controller = CharacterController(
        parameters: CharacterControllerParameters(rootMotionEnabled: true)
    )

    controller.rootMotionVelocity = SimVec3(x: 1, y: 0, z: 2)
    controller.rootMotionYawDelta = 0.5

    controller.clearRootMotion()

    #expect(controller.rootMotionVelocity == .zero)
    #expect(controller.rootMotionYawDelta == 0)
}

@Test func characterControllerBlendedVelocityNoRootMotion() async throws {
    var controller = CharacterController(
        parameters: CharacterControllerParameters(rootMotionEnabled: false)
    )

    controller.targetVelocity = SimVec3(x: 0, y: 0, z: 5)
    controller.rootMotionVelocity = SimVec3(x: 0, y: 0, z: 10)

    // With root motion disabled, should return target velocity
    let blended = controller.blendedTargetVelocity()
    #expect(abs(blended.z - 5.0) < 0.001)
}

@Test func characterControllerBlendedVelocityFullBlend() async throws {
    var controller = CharacterController(
        parameters: CharacterControllerParameters(
            rootMotionEnabled: true,
            rootMotionBlend: 1.0
        )
    )

    controller.targetVelocity = SimVec3(x: 0, y: 0, z: 5)
    controller.rootMotionVelocity = SimVec3(x: 0, y: 0, z: 10)

    // With blend 1.0, should return root motion velocity
    let blended = controller.blendedTargetVelocity()
    #expect(abs(blended.z - 10.0) < 0.001)
}

@Test func characterControllerBlendedVelocityHalfBlend() async throws {
    var controller = CharacterController(
        parameters: CharacterControllerParameters(
            rootMotionEnabled: true,
            rootMotionBlend: 0.5
        )
    )

    controller.targetVelocity = SimVec3(x: 0, y: 0, z: 4)
    controller.rootMotionVelocity = SimVec3(x: 0, y: 0, z: 8)

    // With blend 0.5, should be average: (4 + 8) / 2 = 6
    let blended = controller.blendedTargetVelocity()
    #expect(abs(blended.z - 6.0) < 0.001)
}

@Test func characterControllerBlendedVelocityZeroBlend() async throws {
    var controller = CharacterController(
        parameters: CharacterControllerParameters(
            rootMotionEnabled: true,
            rootMotionBlend: 0.0
        )
    )

    controller.targetVelocity = SimVec3(x: 0, y: 0, z: 5)
    controller.rootMotionVelocity = SimVec3(x: 0, y: 0, z: 10)

    // With blend 0.0, should return target velocity
    let blended = controller.blendedTargetVelocity()
    #expect(abs(blended.z - 5.0) < 0.001)
}

@Test func characterControllerBlendedYaw() async throws {
    var controller = CharacterController(
        parameters: CharacterControllerParameters(
            rootMotionEnabled: true,
            rootMotionBlend: 1.0,
            rootMotionRotation: true
        )
    )

    controller.targetYaw = 0
    controller.rootMotionYawDelta = 0.5

    let currentYaw: Float = 1.0
    let blendedYaw = controller.blendedTargetYaw(currentYaw: currentYaw)

    // Full blend: current + delta = 1.0 + 0.5 = 1.5
    #expect(abs(blendedYaw - 1.5) < 0.001)
}

@Test func characterControllerIsRootMotionActive() async throws {
    let activeController = CharacterController(
        parameters: CharacterControllerParameters(
            rootMotionEnabled: true,
            rootMotionBlend: 0.5
        )
    )

    let inactiveController = CharacterController(
        parameters: CharacterControllerParameters(
            rootMotionEnabled: false
        )
    )

    #expect(activeController.isRootMotionActive == true)
    #expect(inactiveController.isRootMotionActive == false)
}

@Test func characterControllerRootMotionOverrides() async throws {
    let fullOverride = CharacterController(
        parameters: CharacterControllerParameters(
            rootMotionEnabled: true,
            rootMotionBlend: 1.0,
            rootMotionTranslation: true,
            rootMotionRotation: true
        )
    )

    let partialOverride = CharacterController(
        parameters: CharacterControllerParameters(
            rootMotionEnabled: true,
            rootMotionBlend: 0.5,
            rootMotionTranslation: true,
            rootMotionRotation: true
        )
    )

    #expect(fullOverride.rootMotionOverridesTranslation == true)
    #expect(fullOverride.rootMotionOverridesRotation == true)
    #expect(partialOverride.rootMotionOverridesTranslation == false)
    #expect(partialOverride.rootMotionOverridesRotation == false)
}

// MARK: - SimQuaternion Yaw Tests

@Test func quaternionYawExtraction() async throws {
    // 90 degrees around Y axis
    let quat = SimQuaternion(axis: SimVec3(x: 0, y: 1, z: 0), angle: .pi / 2)

    let yaw = quat.yaw
    #expect(abs(yaw - (.pi / 2)) < 0.01)
}

@Test func quaternionYawIdentity() async throws {
    let quat = SimQuaternion.identity

    let yaw = quat.yaw
    #expect(abs(yaw) < 0.001)
}
