import Foundation
import NumenCore

/// Defines which bones are affected by an animation layer.
///
/// A bone mask specifies a subset of bones that a layer should affect.
/// Bones not in the mask will preserve their values from lower layers.
@frozen
public struct BoneMask: Sendable, Codable, Hashable {
    /// The mask type determining how bones are selected.
    public enum MaskType: Sendable, Codable, Hashable {
        /// All bones are included.
        case all

        /// No bones are included.
        case none

        /// Only specific bones are included (by name).
        case include(bones: Set<String>)

        /// All bones except specific ones are included (by name).
        case exclude(bones: Set<String>)

        /// Include a bone and all its descendants.
        case subtree(rootBone: String)

        /// Include bones from a subtree but exclude specific sub-subtrees.
        case subtreeExcluding(rootBone: String, excluding: Set<String>)
    }

    /// The type of mask.
    public var maskType: MaskType

    public init(_ maskType: MaskType = .all) {
        self.maskType = maskType
    }

    /// Creates a mask that includes all bones.
    public static let all = BoneMask(.all)

    /// Creates a mask that includes no bones.
    public static let none = BoneMask(.none)

    /// Creates a mask that includes only the specified bones.
    public static func include(_ bones: String...) -> BoneMask {
        BoneMask(.include(bones: Set(bones)))
    }

    /// Creates a mask that includes all bones except the specified ones.
    public static func exclude(_ bones: String...) -> BoneMask {
        BoneMask(.exclude(bones: Set(bones)))
    }

    /// Creates a mask that includes a bone and all its descendants.
    public static func subtree(from rootBone: String) -> BoneMask {
        BoneMask(.subtree(rootBone: rootBone))
    }

    /// Creates an upper body mask (spine and above).
    public static let upperBody = BoneMask(.subtree(rootBone: "spine"))

    /// Creates a lower body mask (hips and below, excluding spine).
    public static let lowerBody = BoneMask(.subtreeExcluding(rootBone: "hips", excluding: ["spine"]))

    /// Creates a left arm mask.
    public static let leftArm = BoneMask(.subtree(rootBone: "leftShoulder"))

    /// Creates a right arm mask.
    public static let rightArm = BoneMask(.subtree(rootBone: "rightShoulder"))

    /// Creates a head mask.
    public static let head = BoneMask(.subtree(rootBone: "head"))

    /// Resolves the mask to a set of bone indices for a given skeleton.
    public func resolve(for skeleton: Skeleton) -> Set<Int> {
        switch maskType {
        case .all:
            return Set(0..<skeleton.boneCount)

        case .none:
            return []

        case .include(let bones):
            var indices = Set<Int>()
            for boneName in bones {
                if let index = skeleton.boneIndex(named: boneName) {
                    indices.insert(index)
                }
            }
            return indices

        case .exclude(let bones):
            var indices = Set(0..<skeleton.boneCount)
            for boneName in bones {
                if let index = skeleton.boneIndex(named: boneName) {
                    indices.remove(index)
                }
            }
            return indices

        case .subtree(let rootBone):
            guard let rootIndex = skeleton.boneIndex(named: rootBone) else {
                return []
            }
            return collectSubtree(from: rootIndex, skeleton: skeleton)

        case .subtreeExcluding(let rootBone, let excluding):
            guard let rootIndex = skeleton.boneIndex(named: rootBone) else {
                return []
            }
            let excludeIndices = excluding.compactMap { skeleton.boneIndex(named: $0) }
            return collectSubtree(from: rootIndex, skeleton: skeleton, excluding: Set(excludeIndices))
        }
    }

    /// Collects all bone indices in a subtree, optionally excluding certain subtrees.
    private func collectSubtree(
        from rootIndex: Int,
        skeleton: Skeleton,
        excluding: Set<Int> = []
    ) -> Set<Int> {
        var result = Set<Int>()
        var queue = [rootIndex]

        while !queue.isEmpty {
            let current = queue.removeFirst()

            // Skip if this bone is in the exclusion set
            if excluding.contains(current) {
                continue
            }

            result.insert(current)

            // Add children to queue
            let children = skeleton.children(of: current)
            queue.append(contentsOf: children)
        }

        return result
    }

    /// Returns true if the bone at the given index is included in this mask.
    public func includes(boneIndex: Int, skeleton: Skeleton) -> Bool {
        resolve(for: skeleton).contains(boneIndex)
    }

    /// Returns true if the bone with the given name is included in this mask.
    public func includes(boneName: String, skeleton: Skeleton) -> Bool {
        guard let index = skeleton.boneIndex(named: boneName) else {
            return false
        }
        return includes(boneIndex: index, skeleton: skeleton)
    }
}

// MARK: - Mask Weight Array

/// Pre-computed mask weights for efficient per-bone blending.
///
/// Rather than checking mask membership for each bone during blending,
/// this provides a weight array (0 or 1) that can be used directly.
@frozen
public struct ResolvedBoneMask: Sendable, Codable, Hashable {
    /// Weight for each bone (0.0 = not masked, 1.0 = fully masked).
    public var weights: [Float]

    public init(weights: [Float]) {
        self.weights = weights
    }

    /// Creates a resolved mask from a BoneMask and skeleton.
    public init(mask: BoneMask, skeleton: Skeleton) {
        let included = mask.resolve(for: skeleton)
        var weights = [Float]()
        weights.reserveCapacity(skeleton.boneCount)

        for i in 0..<skeleton.boneCount {
            weights.append(included.contains(i) ? 1.0 : 0.0)
        }

        self.weights = weights
    }

    /// Returns the weight for a specific bone.
    public func weight(forBone index: Int) -> Float {
        guard index >= 0 && index < weights.count else { return 0 }
        return weights[index]
    }

    /// Number of bones in this resolved mask.
    public var boneCount: Int {
        weights.count
    }
}

// MARK: - Pose Masking Extension

extension Pose {
    /// Applies a resolved bone mask to blend between this pose and another.
    ///
    /// For each bone:
    /// - Weight 0.0: Keep this pose's transform
    /// - Weight 1.0: Use other pose's transform
    /// - In between: Blend proportionally
    public func maskedBlend(with other: Pose, mask: ResolvedBoneMask) -> Pose {
        precondition(boneCount == other.boneCount, "Cannot blend poses with different bone counts")
        precondition(boneCount == mask.boneCount, "Mask bone count doesn't match pose")

        var result = boneTransforms

        for i in 0..<boneCount {
            let weight = mask.weight(forBone: i)
            if weight > 0 {
                result[i] = boneTransforms[i].interpolated(to: other.boneTransforms[i], t: weight)
            }
        }

        return Pose(boneTransforms: result)
    }

    /// Applies a masked additive blend.
    ///
    /// For each bone in the mask, additively blends the additive pose.
    public func maskedAdditiveBlend(with additive: Pose, mask: ResolvedBoneMask, weight: Float) -> Pose {
        precondition(boneCount == additive.boneCount, "Cannot blend poses with different bone counts")
        precondition(boneCount == mask.boneCount, "Mask bone count doesn't match pose")

        let clampedWeight = SimMath.clamp01(weight)
        var result = boneTransforms

        for i in 0..<boneCount {
            let maskWeight = mask.weight(forBone: i)
            if maskWeight > 0 {
                let effectiveWeight = clampedWeight * maskWeight
                let additiveContribution = BoneTransform.identity.interpolated(
                    to: additive.boneTransforms[i],
                    t: effectiveWeight
                )
                result[i] = result[i].composed(with: additiveContribution)
            }
        }

        return Pose(boneTransforms: result)
    }
}
