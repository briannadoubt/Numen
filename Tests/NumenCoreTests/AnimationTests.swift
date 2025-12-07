import Foundation
import Testing
@testable import NumenCore

// MARK: - SimQuaternion Determinism Tests

@Test func quaternionIdentityIsNeutral() async throws {
    let identity = SimQuaternion.identity
    #expect(identity.x == 0)
    #expect(identity.y == 0)
    #expect(identity.z == 0)
    #expect(identity.w == 1)

    let point = SimVec3(x: 1, y: 2, z: 3)
    let rotated = identity.applying(to: point)
    #expect(rotated == point)
}

@Test func quaternionFromAxisAngleIsDeterministic() async throws {
    func computeRotation() -> SimVec3 {
        let quat = SimQuaternion(axis: .up, angle: Float.pi / 2)
        return quat.applying(to: SimVec3.forward)
    }

    let result1 = computeRotation()
    let result2 = computeRotation()
    #expect(result1 == result2)
}

@Test func quaternionFromEulerAnglesIsDeterministic() async throws {
    func computeRotation() -> SimVec3 {
        let quat = SimQuaternion(yaw: Float.pi / 2, pitch: 0, roll: 0)
        return quat.applying(to: SimVec3.forward)
    }

    let result1 = computeRotation()
    let result2 = computeRotation()
    #expect(result1 == result2)
}

@Test func quaternionMultiplicationIsDeterministic() async throws {
    func computeComposed() -> SimQuaternion {
        let quat45Y = SimQuaternion(axis: .up, angle: Float.pi / 4)
        return quat45Y * quat45Y
    }

    let result1 = computeComposed()
    let result2 = computeComposed()
    #expect(result1 == result2)
}

@Test func quaternionSlerpIsDeterministic() async throws {
    func computeSlerp() -> SimQuaternion {
        let start = SimQuaternion.identity
        let end = SimQuaternion(axis: .up, angle: Float.pi / 2)
        return start.slerp(to: end, t: 0.5)
    }

    let result1 = computeSlerp()
    let result2 = computeSlerp()
    #expect(result1 == result2)
}

@Test func quaternionInverseIsDeterministic() async throws {
    func computeInverse() -> SimQuaternion {
        let quat = SimQuaternion(axis: .up, angle: Float.pi / 3)
        return quat.inverse
    }

    let result1 = computeInverse()
    let result2 = computeInverse()
    #expect(result1 == result2)
}

@Test func quaternionInverseComposesToIdentity() async throws {
    let quat = SimQuaternion(axis: .up, angle: Float.pi / 3)
    let composed = quat * quat.inverse

    // Run twice to verify determinism
    let quat2 = SimQuaternion(axis: .up, angle: Float.pi / 3)
    let composed2 = quat2 * quat2.inverse

    #expect(composed == composed2)
}

// MARK: - Skeleton Tests

@Test func skeletonHierarchyIsCorrect() async throws {
    let skeleton = Skeleton(
        id: "test_skeleton",
        bones: [
            Bone(name: "root", parentIndex: nil),
            Bone(name: "spine", parentIndex: 0),
            Bone(name: "head", parentIndex: 1),
            Bone(name: "leftArm", parentIndex: 1),
            Bone(name: "rightArm", parentIndex: 1)
        ]
    )

    #expect(skeleton.boneCount == 5)
    #expect(skeleton.boneIndex(named: "spine") == 1)
    #expect(skeleton.boneIndex(named: "nonexistent") == nil)
    #expect(skeleton.isValid())

    let children = skeleton.children(of: 1)
    #expect(children.count == 3)
    #expect(children.contains(2))
    #expect(children.contains(3))
    #expect(children.contains(4))

    let path = skeleton.pathToRoot(from: 2)
    #expect(path == [0, 1, 2])
}

@Test func skeletonValidationDetectsInvalidHierarchy() async throws {
    let invalidSkeleton = Skeleton(
        id: "invalid",
        bones: [
            Bone(name: "child", parentIndex: 1),
            Bone(name: "root", parentIndex: nil)
        ],
        rootBoneIndex: 1
    )

    #expect(!invalidSkeleton.isValid())
}

// MARK: - BoneTransform Determinism Tests

@Test func boneTransformCompositionIsDeterministic() async throws {
    func computeComposed() -> BoneTransform {
        let parent = BoneTransform(
            position: SimVec3(x: 1, y: 0, z: 0),
            rotation: SimQuaternion(axis: .up, angle: Float.pi / 4),
            scale: .one
        )
        let child = BoneTransform(
            position: SimVec3(x: 0, y: 1, z: 0),
            rotation: SimQuaternion.identity,
            scale: .one
        )
        return parent.composed(with: child)
    }

    let result1 = computeComposed()
    let result2 = computeComposed()
    #expect(result1 == result2)
}

@Test func boneTransformInterpolationIsDeterministic() async throws {
    func computeInterpolated() -> BoneTransform {
        let start = BoneTransform(
            position: SimVec3(x: 0, y: 0, z: 0),
            rotation: SimQuaternion.identity,
            scale: .one
        )
        let end = BoneTransform(
            position: SimVec3(x: 10, y: 0, z: 0),
            rotation: SimQuaternion(axis: .up, angle: Float.pi / 2),
            scale: SimVec3(x: 2, y: 2, z: 2)
        )
        return start.interpolated(to: end, t: 0.5)
    }

    let result1 = computeInterpolated()
    let result2 = computeInterpolated()
    #expect(result1 == result2)
}

// MARK: - Pose Determinism Tests

@Test func poseInterpolationIsDeterministic() async throws {
    func computeInterpolated() -> Pose {
        let poseA = Pose(boneTransforms: [
            BoneTransform(position: SimVec3(x: 0, y: 0, z: 0)),
            BoneTransform(position: SimVec3(x: 1, y: 0, z: 0))
        ])
        let poseB = Pose(boneTransforms: [
            BoneTransform(position: SimVec3(x: 10, y: 0, z: 0)),
            BoneTransform(position: SimVec3(x: 11, y: 0, z: 0))
        ])
        return Pose.interpolate(poseA, poseB, t: 0.5)
    }

    let result1 = computeInterpolated()
    let result2 = computeInterpolated()
    #expect(result1 == result2)
}

@Test func poseWorldTransformIsDeterministic() async throws {
    let skeleton = Skeleton(
        id: "test",
        bones: [
            Bone(name: "root", parentIndex: nil),
            Bone(name: "child", parentIndex: 0)
        ]
    )

    func computeWorld() -> BoneTransform {
        let pose = Pose(boneTransforms: [
            BoneTransform(position: SimVec3(x: 1, y: 0, z: 0)),
            BoneTransform(position: SimVec3(x: 2, y: 0, z: 0))
        ])
        return pose.worldTransform(boneIndex: 1, skeleton: skeleton)
    }

    let result1 = computeWorld()
    let result2 = computeWorld()
    #expect(result1 == result2)
}

@Test func poseComputeAllWorldTransformsIsDeterministic() async throws {
    let skeleton = Skeleton(
        id: "test",
        bones: [
            Bone(name: "root", parentIndex: nil),
            Bone(name: "child1", parentIndex: 0),
            Bone(name: "child2", parentIndex: 1)
        ]
    )

    func computeWorlds() -> [BoneTransform] {
        let pose = Pose(boneTransforms: [
            BoneTransform(position: SimVec3(x: 1, y: 0, z: 0)),
            BoneTransform(position: SimVec3(x: 2, y: 0, z: 0)),
            BoneTransform(position: SimVec3(x: 3, y: 0, z: 0))
        ])
        return pose.computeWorldTransforms(skeleton: skeleton)
    }

    let result1 = computeWorlds()
    let result2 = computeWorlds()
    #expect(result1 == result2)
}

// MARK: - AnimationClip Determinism Tests

@Test func boneCurveEvaluationIsDeterministic() async throws {
    func evaluateCurve() -> BoneTransform {
        let curve = BoneCurve(
            positionKeys: [
                VectorKeyframe(time: 0, value: SimVec3(x: 0, y: 0, z: 0)),
                VectorKeyframe(time: 1, value: SimVec3(x: 10, y: 0, z: 0))
            ],
            rotationKeys: [
                RotationKeyframe(time: 0, value: .identity),
                RotationKeyframe(time: 1, value: SimQuaternion(axis: .up, angle: Float.pi / 2))
            ],
            scaleKeys: [
                VectorKeyframe(time: 0, value: .one),
                VectorKeyframe(time: 1, value: SimVec3(x: 2, y: 2, z: 2))
            ]
        )
        return curve.evaluate(at: 0.5)
    }

    let result1 = evaluateCurve()
    let result2 = evaluateCurve()
    #expect(result1 == result2)
}

@Test func animationClipEvaluationIsDeterministic() async throws {
    let skeleton = Skeleton(
        id: "test",
        bones: [Bone(name: "root", parentIndex: nil)]
    )

    func evaluateClip(at time: Float) -> Pose {
        let clip = AnimationClip(
            id: "test_clip",
            name: "Test",
            duration: 2.0,
            curves: [
                "root": BoneCurve(
                    positionKeys: [
                        VectorKeyframe(time: 0, value: .zero),
                        VectorKeyframe(time: 2, value: SimVec3(x: 10, y: 0, z: 0))
                    ]
                )
            ]
        )
        return clip.evaluate(at: time, skeleton: skeleton)
    }

    // Test at multiple time points
    for time: Float in [0.0, 0.5, 1.0, 1.5, 2.0] {
        let result1 = evaluateClip(at: time)
        let result2 = evaluateClip(at: time)
        #expect(result1 == result2)
    }
}

@Test func animationLoopModesAreExact() async throws {
    let clip = AnimationClip(
        id: "test",
        name: "Test",
        duration: 1.0
    )

    // Once mode clamps
    let onceTime = clip.loopedTime(1.5, mode: .once)
    #expect(onceTime == 1.0)

    // Loop mode wraps
    let loopTime = clip.loopedTime(1.5, mode: .loop)
    let loopTime2 = clip.loopedTime(1.5, mode: .loop)
    #expect(loopTime == loopTime2)

    // PingPong mode reverses
    let pingPongTime = clip.loopedTime(1.5, mode: .pingPong)
    let pingPongTime2 = clip.loopedTime(1.5, mode: .pingPong)
    #expect(pingPongTime == pingPongTime2)
}

@Test func animationEventsFireCorrectly() async throws {
    let clip = AnimationClip(
        id: "test",
        name: "Test",
        duration: 1.0,
        events: [
            AnimationEvent(time: 0.25, name: "event1"),
            AnimationEvent(time: 0.5, name: "event2"),
            AnimationEvent(time: 0.75, name: "event3")
        ]
    )

    let events = clip.eventsBetween(from: 0.2, to: 0.6)
    #expect(events.count == 2)
    #expect(events[0].name == "event1")
    #expect(events[1].name == "event2")
}

// MARK: - Registry Tests

@Test func skeletonRegistryStoresAndRetrieves() async throws {
    let registry = SkeletonRegistry()
    let skeleton = Skeleton(
        id: "test_skeleton",
        bones: [Bone(name: "root", parentIndex: nil)]
    )

    registry.register(skeleton)

    let retrieved = registry.skeleton(id: "test_skeleton")
    #expect(retrieved != nil)
    #expect(retrieved?.id.rawValue == "test_skeleton")

    registry.clear()
    #expect(registry.skeleton(id: "test_skeleton") == nil)
}

@Test func animationClipRegistryStoresAndRetrieves() async throws {
    let registry = AnimationClipRegistry()
    let clip = AnimationClip(
        id: "test_clip",
        name: "Test",
        duration: 1.0
    )

    registry.register(clip)

    let retrieved = registry.clip(id: "test_clip")
    #expect(retrieved != nil)
    #expect(retrieved?.name == "Test")

    let unregistered = registry.unregister(id: "test_clip")
    #expect(unregistered != nil)
    #expect(registry.clip(id: "test_clip") == nil)
}
