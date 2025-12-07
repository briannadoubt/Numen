import Foundation

/// Represents the current pose of a skeleton.
///
/// A pose contains local-space transforms for each bone, representing the
/// current animation state. These transforms are relative to each bone's
/// parent and must be combined with the skeleton hierarchy to compute
/// world-space positions.
@frozen
public struct Pose: Sendable, Codable, Hashable {
    /// Local-space transforms for each bone, indexed to match the skeleton's bone array.
    public var boneTransforms: [BoneTransform]

    public init(boneTransforms: [BoneTransform]) {
        self.boneTransforms = boneTransforms
    }

    /// Creates an identity pose for a skeleton with the specified bone count.
    public static func identity(boneCount: Int) -> Pose {
        Pose(boneTransforms: Array(repeating: .identity, count: boneCount))
    }

    /// Creates a bind pose from a skeleton's default bone transforms.
    public static func bindPose(from skeleton: Skeleton) -> Pose {
        Pose(boneTransforms: skeleton.bones.map { $0.bindPose })
    }

    /// Returns the number of bone transforms in this pose.
    public var boneCount: Int {
        boneTransforms.count
    }

    /// Returns the local-space transform for a bone.
    public func localTransform(boneIndex: Int) -> BoneTransform? {
        guard boneIndex >= 0 && boneIndex < boneTransforms.count else { return nil }
        return boneTransforms[boneIndex]
    }

    /// Sets the local-space transform for a bone.
    public mutating func setLocalTransform(_ transform: BoneTransform, boneIndex: Int) {
        guard boneIndex >= 0 && boneIndex < boneTransforms.count else { return }
        boneTransforms[boneIndex] = transform
    }

    /// Computes the world-space transform for a bone by traversing the hierarchy.
    ///
    /// This walks from the root to the specified bone, composing transforms.
    /// For efficiency when computing multiple bones, use `computeWorldTransforms()`.
    public func worldTransform(boneIndex: Int, skeleton: Skeleton) -> BoneTransform {
        let path = skeleton.pathToRoot(from: boneIndex)
        var worldTransform = BoneTransform.identity

        for index in path {
            guard index < boneTransforms.count else { continue }
            worldTransform = worldTransform.composed(with: boneTransforms[index])
        }

        return worldTransform
    }

    /// Computes world-space transforms for all bones in a single pass.
    ///
    /// This is more efficient than calling `worldTransform` for each bone
    /// when you need transforms for many or all bones.
    public func computeWorldTransforms(skeleton: Skeleton) -> [BoneTransform] {
        guard boneTransforms.count == skeleton.boneCount else {
            return Array(repeating: .identity, count: skeleton.boneCount)
        }

        var worldTransforms = Array(repeating: BoneTransform.identity, count: skeleton.boneCount)

        for (index, bone) in skeleton.bones.enumerated() {
            if let parentIndex = bone.parentIndex {
                worldTransforms[index] = worldTransforms[parentIndex].composed(with: boneTransforms[index])
            } else {
                worldTransforms[index] = boneTransforms[index]
            }
        }

        return worldTransforms
    }

    /// Interpolates between two poses.
    ///
    /// Both poses must have the same number of bone transforms.
    /// Uses slerp for rotation and lerp for position/scale.
    public static func interpolate(_ a: Pose, _ b: Pose, t: Float) -> Pose {
        precondition(a.boneCount == b.boneCount, "Cannot interpolate poses with different bone counts")

        let clampedT = SimMath.clamp01(t)
        var result = [BoneTransform]()
        result.reserveCapacity(a.boneCount)

        for i in 0..<a.boneCount {
            result.append(a.boneTransforms[i].interpolated(to: b.boneTransforms[i], t: clampedT))
        }

        return Pose(boneTransforms: result)
    }

    /// Blends this pose with another pose.
    public func interpolated(to other: Pose, t: Float) -> Pose {
        Pose.interpolate(self, other, t: t)
    }

    /// Additively blends another pose onto this one with a weight.
    ///
    /// Useful for layered animations like adding a "breathing" animation
    /// on top of a base pose.
    public func additiveBlend(with additive: Pose, weight: Float) -> Pose {
        precondition(boneCount == additive.boneCount, "Cannot blend poses with different bone counts")

        let clampedWeight = SimMath.clamp01(weight)
        var result = boneTransforms

        for i in 0..<boneCount {
            // For additive blending, we interpolate from identity to the additive transform
            let additiveContribution = BoneTransform.identity.interpolated(
                to: additive.boneTransforms[i],
                t: clampedWeight
            )
            result[i] = result[i].composed(with: additiveContribution)
        }

        return Pose(boneTransforms: result)
    }
}
