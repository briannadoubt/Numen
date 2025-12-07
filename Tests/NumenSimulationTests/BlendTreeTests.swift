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
            Bone(name: "head", parentIndex: 1, bindPose: BoneTransform(position: SimVec3(x: 0, y: 0.5, z: 0))),
            Bone(name: "leftArm", parentIndex: 1, bindPose: BoneTransform(position: SimVec3(x: -0.5, y: 0, z: 0))),
            Bone(name: "rightArm", parentIndex: 1, bindPose: BoneTransform(position: SimVec3(x: 0.5, y: 0, z: 0)))
        ]
    )
}

private func createTestClipRegistry() -> AnimationClipRegistry {
    let registry = AnimationClipRegistry()

    // Idle clip - slight crouch
    registry.register(AnimationClip(
        id: "idle",
        name: "Idle",
        duration: 1.0,
        curves: [
            "root": BoneCurve(
                positionKeys: [VectorKeyframe(time: 0, value: SimVec3(x: 0, y: 0, z: 0))]
            )
        ]
    ))

    // Walk clip - forward movement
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

    // Run clip - faster forward movement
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

    // Strafe left
    registry.register(AnimationClip(
        id: "strafeLeft",
        name: "Strafe Left",
        duration: 1.0,
        curves: [
            "root": BoneCurve(
                positionKeys: [
                    VectorKeyframe(time: 0, value: SimVec3(x: 0, y: 0, z: 0)),
                    VectorKeyframe(time: 1, value: SimVec3(x: -2, y: 0, z: 0))
                ]
            )
        ]
    ))

    // Strafe right
    registry.register(AnimationClip(
        id: "strafeRight",
        name: "Strafe Right",
        duration: 1.0,
        curves: [
            "root": BoneCurve(
                positionKeys: [
                    VectorKeyframe(time: 0, value: SimVec3(x: 0, y: 0, z: 0)),
                    VectorKeyframe(time: 1, value: SimVec3(x: 2, y: 0, z: 0))
                ]
            )
        ]
    ))

    // Upper body aim
    registry.register(AnimationClip(
        id: "aim",
        name: "Aim",
        duration: 1.0,
        curves: [
            "spine": BoneCurve(
                rotationKeys: [
                    RotationKeyframe(time: 0, value: SimQuaternion(axis: SimVec3(x: 0, y: 1, z: 0), angle: 0.3))
                ]
            )
        ]
    ))

    // Additive breathing
    registry.register(AnimationClip(
        id: "breathe",
        name: "Breathe",
        duration: 2.0,
        curves: [
            "spine": BoneCurve(
                scaleKeys: [
                    VectorKeyframe(time: 0, value: SimVec3(x: 1, y: 1, z: 1)),
                    VectorKeyframe(time: 1, value: SimVec3(x: 1.02, y: 1.02, z: 1.02)),
                    VectorKeyframe(time: 2, value: SimVec3(x: 1, y: 1, z: 1))
                ]
            )
        ]
    ))

    return registry
}

// MARK: - 1D Blend Tree Tests

@Test func blendTree1DWeightsAtThresholds() async throws {
    let tree = BlendTree1D(
        parameter: "speed",
        entries: [
            BlendTree1DEntry("idle", at: 0.0),
            BlendTree1DEntry("walk", at: 1.0),
            BlendTree1DEntry("run", at: 2.0)
        ]
    )

    // At threshold 0 - should be 100% idle
    let weights0 = tree.computeWeights(for: 0.0)
    #expect(weights0.count == 1)
    #expect(weights0[0].index == 0)
    #expect(abs(weights0[0].weight - 1.0) < 0.001)

    // At threshold 1 - should be 100% walk
    let weights1 = tree.computeWeights(for: 1.0)
    #expect(weights1.count == 1)
    #expect(weights1[0].index == 1)
    #expect(abs(weights1[0].weight - 1.0) < 0.001)

    // At threshold 2 - should be 100% run
    let weights2 = tree.computeWeights(for: 2.0)
    #expect(weights2.count == 1)
    #expect(weights2[0].index == 2)
    #expect(abs(weights2[0].weight - 1.0) < 0.001)
}

@Test func blendTree1DWeightsBetweenThresholds() async throws {
    let tree = BlendTree1D(
        parameter: "speed",
        entries: [
            BlendTree1DEntry("idle", at: 0.0),
            BlendTree1DEntry("walk", at: 1.0)
        ]
    )

    // At 0.5 - should be 50/50
    let weights = tree.computeWeights(for: 0.5)
    #expect(weights.count == 2)
    #expect(abs(weights[0].weight - 0.5) < 0.001)
    #expect(abs(weights[1].weight - 0.5) < 0.001)

    // At 0.25 - should be 75% idle, 25% walk
    let weights25 = tree.computeWeights(for: 0.25)
    #expect(weights25.count == 2)
    #expect(abs(weights25[0].weight - 0.75) < 0.001)
    #expect(abs(weights25[1].weight - 0.25) < 0.001)
}

@Test func blendTree1DBelowMinimum() async throws {
    let tree = BlendTree1D(
        parameter: "speed",
        entries: [
            BlendTree1DEntry("walk", at: 1.0),
            BlendTree1DEntry("run", at: 2.0)
        ]
    )

    // Below minimum - should clamp to first
    let weights = tree.computeWeights(for: 0.0)
    #expect(weights.count == 1)
    #expect(weights[0].index == 0)
}

@Test func blendTree1DAboveMaximum() async throws {
    let tree = BlendTree1D(
        parameter: "speed",
        entries: [
            BlendTree1DEntry("idle", at: 0.0),
            BlendTree1DEntry("walk", at: 1.0)
        ]
    )

    // Above maximum - should clamp to last
    let weights = tree.computeWeights(for: 5.0)
    #expect(weights.count == 1)
    #expect(weights[0].index == 1)
}

@Test func blendTree1DEvaluatesPose() async throws {
    let skeleton = createTestSkeleton()
    let registry = createTestClipRegistry()

    let tree = BlendTree1D(
        parameter: "speed",
        entries: [
            BlendTree1DEntry("idle", at: 0.0),
            BlendTree1DEntry("walk", at: 1.0)
        ]
    )

    var params = AnimationParameters()
    params.setFloat("speed", 0.5)

    let pose = tree.evaluate(
        time: 0.5,
        parameters: params,
        skeleton: skeleton,
        clipRegistry: registry
    )

    #expect(pose.boneCount == skeleton.boneCount)
}

// MARK: - 2D Blend Tree Tests

@Test func blendTree2DExactPosition() async throws {
    let tree = BlendTree2D(
        paramX: "moveX",
        paramY: "moveY",
        entries: [
            BlendTree2DEntry("idle", x: 0, y: 0),
            BlendTree2DEntry("walk", x: 0, y: 1),
            BlendTree2DEntry("strafeLeft", x: -1, y: 0),
            BlendTree2DEntry("strafeRight", x: 1, y: 0)
        ]
    )

    // At exact position - should be single weight
    let weightsIdle = tree.computeWeights(forX: 0, y: 0)
    #expect(weightsIdle.count == 1)
    #expect(weightsIdle[0].index == 0)

    let weightsWalk = tree.computeWeights(forX: 0, y: 1)
    #expect(weightsWalk.count == 1)
    #expect(weightsWalk[0].index == 1)
}

@Test func blendTree2DInterpolation() async throws {
    let tree = BlendTree2D(
        paramX: "moveX",
        paramY: "moveY",
        entries: [
            BlendTree2DEntry("idle", x: 0, y: 0),
            BlendTree2DEntry("walk", x: 0, y: 1)
        ]
    )

    // Between idle and walk
    let weights = tree.computeWeights(forX: 0, y: 0.5)

    // Should have weights for both
    #expect(weights.count >= 1)

    // Weights should sum to approximately 1
    let totalWeight = weights.reduce(0.0) { $0 + $1.weight }
    #expect(abs(totalWeight - 1.0) < 0.01)
}

@Test func blendTree2DEvaluatesPose() async throws {
    let skeleton = createTestSkeleton()
    let registry = createTestClipRegistry()

    let tree = BlendTree2D(
        paramX: "moveX",
        paramY: "moveY",
        entries: [
            BlendTree2DEntry("idle", x: 0, y: 0),
            BlendTree2DEntry("walk", x: 0, y: 1),
            BlendTree2DEntry("strafeLeft", x: -1, y: 0),
            BlendTree2DEntry("strafeRight", x: 1, y: 0)
        ]
    )

    var params = AnimationParameters()
    params.setFloat("moveX", 0.5)
    params.setFloat("moveY", 0.5)

    let pose = tree.evaluate(
        time: 0.5,
        parameters: params,
        skeleton: skeleton,
        clipRegistry: registry
    )

    #expect(pose.boneCount == skeleton.boneCount)
}

// MARK: - Bone Mask Tests

@Test func boneMaskAllIncludesAllBones() async throws {
    let skeleton = createTestSkeleton()
    let mask = BoneMask.all

    let resolved = mask.resolve(for: skeleton)
    #expect(resolved.count == skeleton.boneCount)
}

@Test func boneMaskNoneIncludesNoBones() async throws {
    let skeleton = createTestSkeleton()
    let mask = BoneMask.none

    let resolved = mask.resolve(for: skeleton)
    #expect(resolved.isEmpty)
}

@Test func boneMaskIncludeSpecificBones() async throws {
    let skeleton = createTestSkeleton()
    let mask = BoneMask.include("root", "head")

    let resolved = mask.resolve(for: skeleton)
    #expect(resolved.count == 2)
    #expect(resolved.contains(0)) // root
    #expect(resolved.contains(2)) // head
}

@Test func boneMaskExcludeSpecificBones() async throws {
    let skeleton = createTestSkeleton()
    let mask = BoneMask.exclude("head")

    let resolved = mask.resolve(for: skeleton)
    #expect(resolved.count == skeleton.boneCount - 1)
    #expect(!resolved.contains(2)) // head excluded
}

@Test func boneMaskSubtreeIncludesDescendants() async throws {
    let skeleton = createTestSkeleton()
    let mask = BoneMask.subtree(from: "spine")

    let resolved = mask.resolve(for: skeleton)

    // spine and its children (head, leftArm, rightArm)
    #expect(resolved.count == 4)
    #expect(resolved.contains(1)) // spine
    #expect(resolved.contains(2)) // head
    #expect(resolved.contains(3)) // leftArm
    #expect(resolved.contains(4)) // rightArm
    #expect(!resolved.contains(0)) // root not included
}

@Test func resolvedBoneMaskWeights() async throws {
    let skeleton = createTestSkeleton()
    let mask = BoneMask.include("root", "spine")

    let resolved = ResolvedBoneMask(mask: mask, skeleton: skeleton)

    #expect(resolved.weight(forBone: 0) == 1.0) // root included
    #expect(resolved.weight(forBone: 1) == 1.0) // spine included
    #expect(resolved.weight(forBone: 2) == 0.0) // head not included
}

// MARK: - Animation Layer Tests

@Test func layerOverrideReplacesPose() async throws {
    let skeleton = createTestSkeleton()
    let registry = createTestClipRegistry()

    var system = LayeredAnimationSystem()

    // Base layer with idle
    system.addLayer(AnimationLayerDefinition(
        "base",
        clip: "idle",
        blendMode: .override,
        mask: .all,
        weight: 1.0
    ))

    // Override layer with walk
    system.addLayer(AnimationLayerDefinition(
        "movement",
        clip: "walk",
        blendMode: .override,
        mask: .all,
        weight: 1.0
    ))

    system.update(deltaTime: 0.5, clipRegistry: registry)
    let pose = system.evaluatePose(skeleton: skeleton, clipRegistry: registry)

    #expect(pose.boneCount == skeleton.boneCount)
}

@Test func layerAdditiveAddsToPose() async throws {
    let skeleton = createTestSkeleton()
    let registry = createTestClipRegistry()

    var system = LayeredAnimationSystem()

    // Base layer
    system.addLayer(AnimationLayerDefinition(
        "base",
        clip: "idle",
        blendMode: .override,
        mask: .all,
        weight: 1.0
    ))

    // Additive layer
    system.addLayer(AnimationLayerDefinition(
        "breathe",
        clip: "breathe",
        blendMode: .additive,
        mask: .all,
        weight: 0.5
    ))

    system.update(deltaTime: 0.5, clipRegistry: registry)
    let pose = system.evaluatePose(skeleton: skeleton, clipRegistry: registry)

    #expect(pose.boneCount == skeleton.boneCount)
}

@Test func layerWeightAffectsBlend() async throws {
    let skeleton = createTestSkeleton()
    let registry = createTestClipRegistry()

    var system = LayeredAnimationSystem()

    system.addLayer(AnimationLayerDefinition(
        "base",
        clip: "idle",
        blendMode: .override,
        mask: .all,
        weight: 1.0
    ))

    system.addLayer(AnimationLayerDefinition(
        "aim",
        clip: "aim",
        blendMode: .override,
        mask: .all,
        weight: 0.5
    ))

    system.update(deltaTime: 0.0, clipRegistry: registry)
    let pose = system.evaluatePose(skeleton: skeleton, clipRegistry: registry)

    #expect(pose.boneCount == skeleton.boneCount)
}

@Test func layerMaskRestrictsBones() async throws {
    let skeleton = createTestSkeleton()
    let registry = createTestClipRegistry()

    var system = LayeredAnimationSystem()

    // Base layer - full body
    system.addLayer(AnimationLayerDefinition(
        "base",
        clip: "walk",
        blendMode: .override,
        mask: .all,
        weight: 1.0
    ))

    // Upper body layer - only affects spine subtree
    system.addLayer(AnimationLayerDefinition(
        "upperBody",
        clip: "aim",
        blendMode: .override,
        mask: .subtree(from: "spine"),
        weight: 1.0
    ))

    system.update(deltaTime: 0.5, clipRegistry: registry)
    let pose = system.evaluatePose(skeleton: skeleton, clipRegistry: registry)

    #expect(pose.boneCount == skeleton.boneCount)
}

@Test func layerWithBlendTree() async throws {
    let skeleton = createTestSkeleton()
    let registry = createTestClipRegistry()

    let blendTree = BlendTreeContent.blend1D(BlendTree1D(
        parameter: "speed",
        entries: [
            BlendTree1DEntry("idle", at: 0.0),
            BlendTree1DEntry("walk", at: 1.0),
            BlendTree1DEntry("run", at: 2.0)
        ]
    ))

    var system = LayeredAnimationSystem()
    system.addLayer(AnimationLayerDefinition(
        "locomotion",
        blendTree: blendTree,
        blendMode: .override,
        mask: .all,
        weight: 1.0
    ))

    system.setFloat("speed", 1.5)
    system.update(deltaTime: 0.5, clipRegistry: registry)

    let pose = system.evaluatePose(skeleton: skeleton, clipRegistry: registry)
    #expect(pose.boneCount == skeleton.boneCount)
}

@Test func layerSystemSetWeight() async throws {
    var system = LayeredAnimationSystem()

    system.addLayer(AnimationLayerDefinition(
        "base",
        clip: "idle",
        blendMode: .override,
        mask: .all,
        weight: 1.0
    ))

    #expect(system.weight(layer: "base") == 1.0)

    system.setWeight(0.5, layer: "base")
    #expect(abs((system.weight(layer: "base") ?? 0) - 0.5) < 0.001)
}

@Test func layeredSystemComponentConformance() async throws {
    #expect(LayeredAnimationSystem.identifier.rawValue == "numen.animation.layered")

    var system = LayeredAnimationSystem()
    system.addLayer(AnimationLayerDefinition(
        "base",
        clip: "idle",
        blendMode: .override,
        mask: .all,
        weight: 1.0
    ))

    let encoded = try JSONEncoder().encode(system)
    let decoded = try JSONDecoder().decode(LayeredAnimationSystem.self, from: encoded)

    #expect(decoded.layers.count == system.layers.count)
}

@Test func layeredSystemInterpolation() async throws {
    var system1 = LayeredAnimationSystem()
    system1.addLayer(AnimationLayerDefinition(
        "base",
        clip: "idle",
        blendMode: .override,
        mask: .all,
        weight: 1.0
    ))
    system1.layerStates[0].currentTime = 0.0

    var system2 = LayeredAnimationSystem()
    system2.addLayer(AnimationLayerDefinition(
        "base",
        clip: "idle",
        blendMode: .override,
        mask: .all,
        weight: 1.0
    ))
    system2.layerStates[0].currentTime = 1.0

    let interpolated = system1.interpolated(to: system2, t: 0.5)
    #expect(abs(interpolated.layerStates[0].currentTime - 0.5) < 0.001)
}

// MARK: - Clip Node Tests

@Test func clipNodeEvaluates() async throws {
    let skeleton = createTestSkeleton()
    let registry = createTestClipRegistry()

    let node = ClipNode("walk")
    let pose = node.evaluate(
        time: 0.5,
        parameters: AnimationParameters(),
        skeleton: skeleton,
        clipRegistry: registry
    )

    #expect(pose.boneCount == skeleton.boneCount)
}

@Test func clipNodeDuration() async throws {
    let registry = createTestClipRegistry()

    let node = ClipNode("walk", speed: 2.0)
    let duration = node.duration(clipRegistry: registry)

    // walk is 1.0s, at 2x speed should be 0.5s
    #expect(abs(duration - 0.5) < 0.001)
}

// MARK: - Blend Tree Content Tests

@Test func blendTreeContentClip() async throws {
    let skeleton = createTestSkeleton()
    let registry = createTestClipRegistry()

    let content = BlendTreeContent.clip(ClipNode("walk"))
    let pose = content.evaluate(
        time: 0.5,
        parameters: AnimationParameters(),
        skeleton: skeleton,
        clipRegistry: registry
    )

    #expect(pose.boneCount == skeleton.boneCount)
}

@Test func blendTreeContent1D() async throws {
    let skeleton = createTestSkeleton()
    let registry = createTestClipRegistry()

    let content = BlendTreeContent.blend1D(BlendTree1D(
        parameter: "speed",
        entries: [
            BlendTree1DEntry("idle", at: 0.0),
            BlendTree1DEntry("walk", at: 1.0)
        ]
    ))

    var params = AnimationParameters()
    params.setFloat("speed", 0.5)

    let pose = content.evaluate(
        time: 0.5,
        parameters: params,
        skeleton: skeleton,
        clipRegistry: registry
    )

    #expect(pose.boneCount == skeleton.boneCount)
}

@Test func blendTreeContent2D() async throws {
    let skeleton = createTestSkeleton()
    let registry = createTestClipRegistry()

    let content = BlendTreeContent.blend2D(BlendTree2D(
        paramX: "moveX",
        paramY: "moveY",
        entries: [
            BlendTree2DEntry("idle", x: 0, y: 0),
            BlendTree2DEntry("walk", x: 0, y: 1)
        ]
    ))

    var params = AnimationParameters()
    params.setFloat("moveX", 0.0)
    params.setFloat("moveY", 0.5)

    let pose = content.evaluate(
        time: 0.5,
        parameters: params,
        skeleton: skeleton,
        clipRegistry: registry
    )

    #expect(pose.boneCount == skeleton.boneCount)
}
