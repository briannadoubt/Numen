import Foundation

/// Unique identifier for a skeleton asset, allowing shared skeleton definitions
/// across multiple entity instances.
@frozen
public struct SkeletonID: Sendable, Hashable, Codable, ExpressibleByStringLiteral {
    public typealias StringLiteralType = String

    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public init(stringLiteral value: StringLiteralType) {
        self.init(rawValue: value)
    }
}

/// Represents a bone in a skeletal hierarchy.
///
/// Bones store their bind pose (the default transform in the skeleton's rest position)
/// and their relationship to parent bones. The parent index uses nil for root bones.
@frozen
public struct Bone: Sendable, Codable, Hashable {
    /// Human-readable name of the bone (e.g., "spine", "leftArm", "rightHand").
    public let name: String

    /// Index of the parent bone in the skeleton's bone array. Nil for root bones.
    public let parentIndex: Int?

    /// The transform of this bone relative to its parent in the bind pose (rest position).
    public let bindPose: BoneTransform

    public init(name: String, parentIndex: Int? = nil, bindPose: BoneTransform = .identity) {
        self.name = name
        self.parentIndex = parentIndex
        self.bindPose = bindPose
    }

    /// Returns true if this bone is a root bone (has no parent).
    public var isRoot: Bool {
        parentIndex == nil
    }
}

/// Transform specifically designed for bone hierarchies, using quaternion rotation
/// for full 3D orientation. Unlike SimTransform which only supports yaw rotation,
/// BoneTransform supports arbitrary orientations required for skeletal animation.
@frozen
public struct BoneTransform: Sendable, Codable, Hashable {
    /// Position relative to parent bone.
    public var position: SimVec3

    /// Rotation relative to parent bone.
    public var rotation: SimQuaternion

    /// Scale relative to parent bone.
    public var scale: SimVec3

    public init(
        position: SimVec3 = .zero,
        rotation: SimQuaternion = .identity,
        scale: SimVec3 = .one
    ) {
        self.position = position
        self.rotation = rotation
        self.scale = scale
    }

    public static let identity = BoneTransform()

    /// Composes this transform with a child transform (parent * child ordering).
    public func composed(with child: BoneTransform) -> BoneTransform {
        BoneTransform(
            position: position + rotation.applying(to: child.position * scale),
            rotation: rotation * child.rotation,
            scale: scale * child.scale
        )
    }

    /// Returns the inverse of this transform.
    public func inverted() -> BoneTransform {
        let invRotation = rotation.inverse
        let invScale = SimVec3(
            x: scale.x != 0 ? 1.0 / scale.x : 0,
            y: scale.y != 0 ? 1.0 / scale.y : 0,
            z: scale.z != 0 ? 1.0 / scale.z : 0
        )
        let invPosition = invRotation.applying(to: position * -1) * invScale
        return BoneTransform(position: invPosition, rotation: invRotation, scale: invScale)
    }

    /// Interpolates between two bone transforms.
    /// Uses lerp for position and scale, slerp for rotation.
    public func interpolated(to other: BoneTransform, t: Float) -> BoneTransform {
        BoneTransform(
            position: position.lerp(to: other.position, t: t),
            rotation: rotation.slerp(to: other.rotation, t: t),
            scale: scale.lerp(to: other.scale, t: t)
        )
    }

    /// Applies this transform to a point.
    public func applying(to point: SimVec3) -> SimVec3 {
        rotation.applying(to: point * scale) + position
    }
}

/// Defines a skeletal hierarchy used for character animation.
///
/// A skeleton is shared across all instances of a character type. Individual
/// entity poses reference the skeleton to interpret their bone transforms.
@frozen
public struct Skeleton: Sendable, Codable, Hashable {
    /// Unique identifier for this skeleton.
    public let id: SkeletonID

    /// Array of bones in the skeleton. Order is significant: parent bones
    /// must appear before their children.
    public let bones: [Bone]

    /// Index of the root bone in the bones array (typically 0).
    public let rootBoneIndex: Int

    public init(id: SkeletonID, bones: [Bone], rootBoneIndex: Int = 0) {
        precondition(!bones.isEmpty, "Skeleton must have at least one bone")
        precondition(rootBoneIndex >= 0 && rootBoneIndex < bones.count, "Root bone index out of range")
        self.id = id
        self.bones = bones
        self.rootBoneIndex = rootBoneIndex
    }

    /// Returns the number of bones in the skeleton.
    public var boneCount: Int {
        bones.count
    }

    /// Returns the index of a bone by name, or nil if not found.
    public func boneIndex(named name: String) -> Int? {
        bones.firstIndex { $0.name == name }
    }

    /// Returns the bone at the specified index.
    public func bone(at index: Int) -> Bone? {
        guard index >= 0 && index < bones.count else { return nil }
        return bones[index]
    }

    /// Returns the chain of bone indices from root to the specified bone.
    public func pathToRoot(from boneIndex: Int) -> [Int] {
        var path: [Int] = []
        var currentIndex: Int? = boneIndex
        while let index = currentIndex {
            path.append(index)
            currentIndex = bones[index].parentIndex
        }
        return path.reversed()
    }

    /// Returns all child bone indices for the specified bone.
    public func children(of boneIndex: Int) -> [Int] {
        bones.indices.filter { bones[$0].parentIndex == boneIndex }
    }

    /// Validates that the skeleton hierarchy is well-formed.
    /// Returns true if all parent indices are valid and refer to earlier bones.
    public func isValid() -> Bool {
        for (index, bone) in bones.enumerated() {
            if let parentIndex = bone.parentIndex {
                // Parent must exist and come before child
                guard parentIndex >= 0 && parentIndex < index else { return false }
            }
        }
        // Root bone must actually be a root
        guard bones[rootBoneIndex].isRoot else { return false }
        return true
    }
}

/// Registry for shared skeleton definitions.
///
/// Skeletons are typically loaded once and shared across all entities using
/// that character type. This registry provides centralized access.
public final class SkeletonRegistry: @unchecked Sendable {
    public static let shared = SkeletonRegistry()

    private var skeletons: [SkeletonID: Skeleton] = [:]
    private let lock = NSLock()

    public init() {}

    /// Registers a skeleton definition.
    public func register(_ skeleton: Skeleton) {
        lock.lock()
        defer { lock.unlock() }
        skeletons[skeleton.id] = skeleton
    }

    /// Retrieves a skeleton by ID.
    public func skeleton(id: SkeletonID) -> Skeleton? {
        lock.lock()
        defer { lock.unlock() }
        return skeletons[id]
    }

    /// Removes a skeleton from the registry.
    @discardableResult
    public func unregister(id: SkeletonID) -> Skeleton? {
        lock.lock()
        defer { lock.unlock() }
        return skeletons.removeValue(forKey: id)
    }

    /// Removes all skeletons from the registry.
    public func clear() {
        lock.lock()
        defer { lock.unlock() }
        skeletons.removeAll()
    }
}
