import Foundation
import NumenCore

// MARK: - Blend Tree Node Protocol

/// Protocol for nodes that can be evaluated to produce a pose.
public protocol BlendTreeNode: Sendable, Codable, Hashable {
    /// Evaluates this node at the given time with the provided parameters.
    func evaluate(
        time: Float,
        parameters: AnimationParameters,
        skeleton: Skeleton,
        clipRegistry: AnimationClipRegistry
    ) -> Pose

    /// Returns the duration of the animation(s) this node represents.
    func duration(clipRegistry: AnimationClipRegistry) -> Float
}

// MARK: - Clip Node

/// A leaf node that plays a single animation clip.
@frozen
public struct ClipNode: BlendTreeNode, Sendable, Codable, Hashable {
    /// The clip to play.
    public var clipID: AnimationClipID

    /// Playback speed multiplier.
    public var speed: Float

    public init(clipID: AnimationClipID, speed: Float = 1.0) {
        self.clipID = clipID
        self.speed = speed
    }

    public init(_ clipName: String, speed: Float = 1.0) {
        self.clipID = AnimationClipID(rawValue: clipName)
        self.speed = speed
    }

    public func evaluate(
        time: Float,
        parameters: AnimationParameters,
        skeleton: Skeleton,
        clipRegistry: AnimationClipRegistry
    ) -> Pose {
        guard let clip = clipRegistry.clip(id: clipID) else {
            return Pose.bindPose(from: skeleton)
        }
        let adjustedTime = time * speed
        return clip.evaluate(at: adjustedTime, skeleton: skeleton)
    }

    public func duration(clipRegistry: AnimationClipRegistry) -> Float {
        guard let clip = clipRegistry.clip(id: clipID), speed > 0 else {
            return 0
        }
        return clip.duration / speed
    }
}

// MARK: - 1D Blend Tree

/// A blend tree entry with a threshold value for 1D blending.
@frozen
public struct BlendTree1DEntry: Sendable, Codable, Hashable {
    /// The clip to blend.
    public var clipID: AnimationClipID

    /// The parameter threshold for this clip.
    public var threshold: Float

    /// Playback speed multiplier.
    public var speed: Float

    public init(clipID: AnimationClipID, threshold: Float, speed: Float = 1.0) {
        self.clipID = clipID
        self.threshold = threshold
        self.speed = speed
    }

    public init(_ clipName: String, at threshold: Float, speed: Float = 1.0) {
        self.clipID = AnimationClipID(rawValue: clipName)
        self.threshold = threshold
        self.speed = speed
    }
}

/// A 1D blend tree that interpolates between clips based on a single parameter.
///
/// Clips are positioned along a 1D axis at threshold values. The parameter value
/// determines which clips to blend and their weights.
@frozen
public struct BlendTree1D: BlendTreeNode, Sendable, Codable, Hashable {
    /// The parameter name to use for blending.
    public var parameterName: String

    /// Clips positioned at thresholds along the parameter axis.
    /// Should be sorted by threshold.
    public var entries: [BlendTree1DEntry]

    public init(parameter: String, entries: [BlendTree1DEntry]) {
        self.parameterName = parameter
        self.entries = entries.sorted { $0.threshold < $1.threshold }
    }

    /// Computes blend weights for a given parameter value.
    public func computeWeights(for paramValue: Float) -> [(index: Int, weight: Float)] {
        guard !entries.isEmpty else { return [] }

        // Single entry case
        if entries.count == 1 {
            return [(0, 1.0)]
        }

        // Check for exact threshold match
        for (index, entry) in entries.enumerated() {
            if abs(paramValue - entry.threshold) < 0.0001 {
                return [(index, 1.0)]
            }
        }

        // Below minimum threshold
        if paramValue <= entries[0].threshold {
            return [(0, 1.0)]
        }

        // Above maximum threshold
        if paramValue >= entries[entries.count - 1].threshold {
            return [(entries.count - 1, 1.0)]
        }

        // Find the two adjacent entries
        for i in 0..<(entries.count - 1) {
            let lower = entries[i]
            let upper = entries[i + 1]

            if paramValue >= lower.threshold && paramValue <= upper.threshold {
                let range = upper.threshold - lower.threshold
                if range <= 0 {
                    return [(i, 1.0)]
                }
                let t = (paramValue - lower.threshold) / range
                return [(i, 1.0 - t), (i + 1, t)]
            }
        }

        return [(0, 1.0)]
    }

    public func evaluate(
        time: Float,
        parameters: AnimationParameters,
        skeleton: Skeleton,
        clipRegistry: AnimationClipRegistry
    ) -> Pose {
        let paramValue = parameters.float(parameterName) ?? 0

        let weights = computeWeights(for: paramValue)

        guard !weights.isEmpty else {
            return Pose.bindPose(from: skeleton)
        }

        // Single weight - no blending needed
        if weights.count == 1 {
            let entry = entries[weights[0].index]
            guard let clip = clipRegistry.clip(id: entry.clipID) else {
                return Pose.bindPose(from: skeleton)
            }
            return clip.evaluate(at: time * entry.speed, skeleton: skeleton)
        }

        // Two weights - blend between them
        let (idx1, _) = weights[0]
        let (idx2, w2) = weights[1]

        let entry1 = entries[idx1]
        let entry2 = entries[idx2]

        guard let clip1 = clipRegistry.clip(id: entry1.clipID),
              let clip2 = clipRegistry.clip(id: entry2.clipID) else {
            return Pose.bindPose(from: skeleton)
        }

        let pose1 = clip1.evaluate(at: time * entry1.speed, skeleton: skeleton)
        let pose2 = clip2.evaluate(at: time * entry2.speed, skeleton: skeleton)

        // w2 is the blend factor toward pose2
        return pose1.interpolated(to: pose2, t: w2)
    }

    public func duration(clipRegistry: AnimationClipRegistry) -> Float {
        // Return the maximum duration across all entries
        var maxDuration: Float = 0
        for entry in entries {
            if let clip = clipRegistry.clip(id: entry.clipID) {
                let adjusted = entry.speed > 0 ? clip.duration / entry.speed : 0
                maxDuration = max(maxDuration, adjusted)
            }
        }
        return maxDuration
    }
}

// MARK: - 2D Blend Tree

/// A blend tree entry with a 2D position for blending.
@frozen
public struct BlendTree2DEntry: Sendable, Codable, Hashable {
    /// The clip to blend.
    public var clipID: AnimationClipID

    /// X position in blend space.
    public var x: Float

    /// Y position in blend space.
    public var y: Float

    /// Playback speed multiplier.
    public var speed: Float

    public init(clipID: AnimationClipID, x: Float, y: Float, speed: Float = 1.0) {
        self.clipID = clipID
        self.x = x
        self.y = y
        self.speed = speed
    }

    public init(_ clipName: String, x: Float, y: Float, speed: Float = 1.0) {
        self.clipID = AnimationClipID(rawValue: clipName)
        self.x = x
        self.y = y
        self.speed = speed
    }

    /// Position as a 2D vector.
    public var position: (x: Float, y: Float) {
        (x, y)
    }
}

/// A 2D blend tree that interpolates between clips based on two parameters.
///
/// Clips are positioned in 2D space. The parameter values determine which
/// clips to blend using inverse distance weighting or triangulation.
@frozen
public struct BlendTree2D: BlendTreeNode, Sendable, Codable, Hashable {
    /// The parameter name for the X axis.
    public var parameterX: String

    /// The parameter name for the Y axis.
    public var parameterY: String

    /// Clips positioned in 2D blend space.
    public var entries: [BlendTree2DEntry]

    public init(paramX: String, paramY: String, entries: [BlendTree2DEntry]) {
        self.parameterX = paramX
        self.parameterY = paramY
        self.entries = entries
    }

    /// Computes blend weights using inverse distance weighting.
    public func computeWeights(forX x: Float, y: Float) -> [(index: Int, weight: Float)] {
        guard !entries.isEmpty else { return [] }

        // Single entry case
        if entries.count == 1 {
            return [(0, 1.0)]
        }

        // Check for exact match
        for (index, entry) in entries.enumerated() {
            let dx = x - entry.x
            let dy = y - entry.y
            let distSq = dx * dx + dy * dy
            if distSq < 0.0001 {
                return [(index, 1.0)]
            }
        }

        // Inverse distance weighting
        var weights: [(index: Int, weight: Float)] = []
        var totalWeight: Float = 0

        for (index, entry) in entries.enumerated() {
            let dx = x - entry.x
            let dy = y - entry.y
            let distSq = dx * dx + dy * dy

            // Use inverse square distance for smoother blending
            let w = 1.0 / max(distSq, 0.0001)
            weights.append((index, w))
            totalWeight += w
        }

        // Normalize weights
        if totalWeight > 0 {
            weights = weights.map { ($0.index, $0.weight / totalWeight) }
        }

        // Filter out very small weights for performance
        weights = weights.filter { $0.weight > 0.001 }

        // Re-normalize after filtering
        let filteredTotal = weights.reduce(0.0) { $0 + $1.weight }
        if filteredTotal > 0 && filteredTotal != 1.0 {
            weights = weights.map { ($0.index, $0.weight / filteredTotal) }
        }

        return weights
    }

    public func evaluate(
        time: Float,
        parameters: AnimationParameters,
        skeleton: Skeleton,
        clipRegistry: AnimationClipRegistry
    ) -> Pose {
        let x = parameters.float(parameterX) ?? 0
        let y = parameters.float(parameterY) ?? 0

        let weights = computeWeights(forX: x, y: y)

        guard !weights.isEmpty else {
            return Pose.bindPose(from: skeleton)
        }

        // Single weight - no blending needed
        if weights.count == 1 {
            let entry = entries[weights[0].index]
            guard let clip = clipRegistry.clip(id: entry.clipID) else {
                return Pose.bindPose(from: skeleton)
            }
            return clip.evaluate(at: time * entry.speed, skeleton: skeleton)
        }

        // Multiple weights - blend all poses
        var resultPose: Pose?

        for (index, weight) in weights {
            let entry = entries[index]
            guard let clip = clipRegistry.clip(id: entry.clipID) else {
                continue
            }

            let pose = clip.evaluate(at: time * entry.speed, skeleton: skeleton)

            if let existing = resultPose {
                // Blend this pose into the result
                resultPose = existing.interpolated(to: pose, t: weight / (1.0 - weight + weight))
            } else {
                resultPose = pose
            }
        }

        // Proper multi-pose blending using weighted average
        return blendMultiplePoses(weights: weights, time: time, skeleton: skeleton, clipRegistry: clipRegistry)
    }

    /// Blends multiple poses with weights using proper weighted averaging.
    private func blendMultiplePoses(
        weights: [(index: Int, weight: Float)],
        time: Float,
        skeleton: Skeleton,
        clipRegistry: AnimationClipRegistry
    ) -> Pose {
        guard !weights.isEmpty else {
            return Pose.bindPose(from: skeleton)
        }

        // Build array of poses and their weights
        var posesAndWeights: [(pose: Pose, weight: Float)] = []

        for (index, weight) in weights {
            let entry = entries[index]
            guard let clip = clipRegistry.clip(id: entry.clipID) else {
                continue
            }
            let pose = clip.evaluate(at: time * entry.speed, skeleton: skeleton)
            posesAndWeights.append((pose, weight))
        }

        guard !posesAndWeights.isEmpty else {
            return Pose.bindPose(from: skeleton)
        }

        if posesAndWeights.count == 1 {
            return posesAndWeights[0].pose
        }

        // Blend poses by interpolating bone transforms
        let boneCount = posesAndWeights[0].pose.boneCount
        var resultTransforms = [BoneTransform]()
        resultTransforms.reserveCapacity(boneCount)

        for boneIndex in 0..<boneCount {
            var blendedPosition = SimVec3.zero
            var blendedScale = SimVec3.zero

            // For rotation, we'll use weighted average quaternion
            // Start with first pose's rotation and blend toward others
            var blendedRotation = posesAndWeights[0].pose.boneTransforms[boneIndex].rotation
            var accumulatedWeight = posesAndWeights[0].weight

            for (pose, weight) in posesAndWeights {
                let transform = pose.boneTransforms[boneIndex]
                blendedPosition = blendedPosition + transform.position * weight
                blendedScale = blendedScale + transform.scale * weight
            }

            // Weighted quaternion blending
            for i in 1..<posesAndWeights.count {
                let (pose, weight) = posesAndWeights[i]
                let rotation = pose.boneTransforms[boneIndex].rotation
                let t = weight / (accumulatedWeight + weight)
                blendedRotation = blendedRotation.slerp(to: rotation, t: t)
                accumulatedWeight += weight
            }

            resultTransforms.append(BoneTransform(
                position: blendedPosition,
                rotation: blendedRotation,
                scale: blendedScale
            ))
        }

        return Pose(boneTransforms: resultTransforms)
    }

    public func duration(clipRegistry: AnimationClipRegistry) -> Float {
        var maxDuration: Float = 0
        for entry in entries {
            if let clip = clipRegistry.clip(id: entry.clipID) {
                let adjusted = entry.speed > 0 ? clip.duration / entry.speed : 0
                maxDuration = max(maxDuration, adjusted)
            }
        }
        return maxDuration
    }
}

// MARK: - Blend Tree Wrapper

/// A type-erased wrapper for blend tree nodes.
@frozen
public enum BlendTreeContent: Sendable, Codable, Hashable {
    case clip(ClipNode)
    case blend1D(BlendTree1D)
    case blend2D(BlendTree2D)

    public func evaluate(
        time: Float,
        parameters: AnimationParameters,
        skeleton: Skeleton,
        clipRegistry: AnimationClipRegistry
    ) -> Pose {
        switch self {
        case .clip(let node):
            return node.evaluate(time: time, parameters: parameters, skeleton: skeleton, clipRegistry: clipRegistry)
        case .blend1D(let tree):
            return tree.evaluate(time: time, parameters: parameters, skeleton: skeleton, clipRegistry: clipRegistry)
        case .blend2D(let tree):
            return tree.evaluate(time: time, parameters: parameters, skeleton: skeleton, clipRegistry: clipRegistry)
        }
    }

    public func duration(clipRegistry: AnimationClipRegistry) -> Float {
        switch self {
        case .clip(let node):
            return node.duration(clipRegistry: clipRegistry)
        case .blend1D(let tree):
            return tree.duration(clipRegistry: clipRegistry)
        case .blend2D(let tree):
            return tree.duration(clipRegistry: clipRegistry)
        }
    }
}
