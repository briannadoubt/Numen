#if canImport(RealityKit)
import Foundation
import RealityKit
import NumenCore

// MARK: - Bone Name Remapping

/// Maps bone names between simulation skeleton and RealityKit joint names.
///
/// Different authoring tools use different naming conventions. This table
/// allows mapping between them (e.g., "Hips" vs "mixamorig:Hips").
public struct BoneNameRemapping: Sendable {
    /// Maps simulation bone names to RealityKit joint names.
    public var simulationToRealityKit: [String: String]

    /// Maps RealityKit joint names to simulation bone names.
    public var realityKitToSimulation: [String: String]

    public init(
        simulationToRealityKit: [String: String] = [:],
        realityKitToSimulation: [String: String] = [:]
    ) {
        self.simulationToRealityKit = simulationToRealityKit
        self.realityKitToSimulation = realityKitToSimulation
    }

    /// Creates a remapping from a dictionary of simulation -> RealityKit names.
    /// Automatically generates the reverse mapping.
    public static func from(simulationToRK: [String: String]) -> BoneNameRemapping {
        var rkToSim: [String: String] = [:]
        for (simName, rkName) in simulationToRK {
            rkToSim[rkName] = simName
        }
        return BoneNameRemapping(
            simulationToRealityKit: simulationToRK,
            realityKitToSimulation: rkToSim
        )
    }

    /// Common Mixamo naming convention remapping.
    public static let mixamo = BoneNameRemapping.from(simulationToRK: [
        "root": "mixamorig:Hips",
        "hips": "mixamorig:Hips",
        "spine": "mixamorig:Spine",
        "spine1": "mixamorig:Spine1",
        "spine2": "mixamorig:Spine2",
        "neck": "mixamorig:Neck",
        "head": "mixamorig:Head",
        "leftShoulder": "mixamorig:LeftShoulder",
        "leftArm": "mixamorig:LeftArm",
        "leftForeArm": "mixamorig:LeftForeArm",
        "leftHand": "mixamorig:LeftHand",
        "rightShoulder": "mixamorig:RightShoulder",
        "rightArm": "mixamorig:RightArm",
        "rightForeArm": "mixamorig:RightForeArm",
        "rightHand": "mixamorig:RightHand",
        "leftUpLeg": "mixamorig:LeftUpLeg",
        "leftLeg": "mixamorig:LeftLeg",
        "leftFoot": "mixamorig:LeftFoot",
        "leftToeBase": "mixamorig:LeftToeBase",
        "rightUpLeg": "mixamorig:RightUpLeg",
        "rightLeg": "mixamorig:RightLeg",
        "rightFoot": "mixamorig:RightFoot",
        "rightToeBase": "mixamorig:RightToeBase"
    ])

    /// Identity mapping (no remapping).
    public static let identity = BoneNameRemapping()

    /// Resolves a simulation bone name to a RealityKit joint name.
    public func resolveToRealityKit(_ simulationName: String) -> String {
        simulationToRealityKit[simulationName] ?? simulationName
    }

    /// Resolves a RealityKit joint name to a simulation bone name.
    public func resolveToSimulation(_ realityKitName: String) -> String {
        realityKitToSimulation[realityKitName] ?? realityKitName
    }
}

// MARK: - Skeleton Bridge

/// Bridges a simulation skeleton to RealityKit joint entities.
///
/// The bridge maintains a mapping between simulation bone indices and
/// RealityKit `Entity` instances that represent joints in the scene.
@MainActor
public final class SkeletonBridge {
    /// The simulation skeleton being bridged.
    public let skeleton: Skeleton

    /// Bone name remapping configuration.
    public var remapping: BoneNameRemapping

    /// Maps simulation bone index to RealityKit joint entity.
    private var boneToEntity: [Int: Entity] = [:]

    /// The root entity containing the skeletal mesh.
    private weak var rootEntity: Entity?

    /// Whether the bridge has been successfully mapped.
    public private(set) var isMapped: Bool = false

    public init(skeleton: Skeleton, remapping: BoneNameRemapping = .identity) {
        self.skeleton = skeleton
        self.remapping = remapping
    }

    /// Maps the skeleton to joint entities found in the given root entity hierarchy.
    ///
    /// - Parameter rootEntity: The root entity to search for joints.
    /// - Returns: The number of bones successfully mapped.
    @discardableResult
    public func map(to rootEntity: Entity) -> Int {
        self.rootEntity = rootEntity
        boneToEntity.removeAll()

        // Build a lookup table of entity names to entities
        var entityLookup: [String: Entity] = [:]
        collectEntities(from: rootEntity, into: &entityLookup)

        // Map each bone to its corresponding entity
        for (index, bone) in skeleton.bones.enumerated() {
            let realityKitName = remapping.resolveToRealityKit(bone.name)

            // Try exact match first
            if let entity = entityLookup[realityKitName] {
                boneToEntity[index] = entity
                continue
            }

            // Try case-insensitive match
            let lowercaseName = realityKitName.lowercased()
            for (name, entity) in entityLookup {
                if name.lowercased() == lowercaseName {
                    boneToEntity[index] = entity
                    break
                }
            }

            // Try partial match (entity name contains bone name)
            if boneToEntity[index] == nil {
                for (name, entity) in entityLookup {
                    if name.lowercased().contains(bone.name.lowercased()) {
                        boneToEntity[index] = entity
                        break
                    }
                }
            }
        }

        isMapped = !boneToEntity.isEmpty
        return boneToEntity.count
    }

    /// Returns the RealityKit entity for a bone index.
    public func entity(for boneIndex: Int) -> Entity? {
        boneToEntity[boneIndex]
    }

    /// Returns all mapped bone indices.
    public var mappedBoneIndices: [Int] {
        Array(boneToEntity.keys).sorted()
    }

    /// Returns the number of successfully mapped bones.
    public var mappedBoneCount: Int {
        boneToEntity.count
    }

    /// Returns the mapping coverage as a percentage (0.0 to 1.0).
    public var mappingCoverage: Float {
        guard skeleton.boneCount > 0 else { return 0 }
        return Float(boneToEntity.count) / Float(skeleton.boneCount)
    }

    /// Clears the mapping.
    public func reset() {
        boneToEntity.removeAll()
        rootEntity = nil
        isMapped = false
    }

    // MARK: - Private Helpers

    private func collectEntities(from entity: Entity, into lookup: inout [String: Entity]) {
        if !entity.name.isEmpty {
            lookup[entity.name] = entity
        }

        for child in entity.children {
            collectEntities(from: child, into: &lookup)
        }
    }
}

// MARK: - Skeleton Extraction

/// Extracts skeleton data from a RealityKit entity hierarchy.
@MainActor
public enum SkeletonExtractor {
    /// Extracts a simulation Skeleton from a RealityKit entity hierarchy.
    ///
    /// - Parameters:
    ///   - rootEntity: The root entity to extract from.
    ///   - skeletonID: ID to assign to the created skeleton.
    ///   - rootBoneName: Name of the root bone to start from (nil = auto-detect).
    ///   - remapping: Bone name remapping to apply.
    /// - Returns: The extracted skeleton, or nil if extraction failed.
    public static func extractSkeleton(
        from rootEntity: Entity,
        skeletonID: SkeletonID,
        rootBoneName: String? = nil,
        remapping: BoneNameRemapping = .identity
    ) -> Skeleton? {
        // Find the root bone entity
        let rootBone: Entity?
        if let name = rootBoneName {
            rootBone = findEntity(named: name, in: rootEntity)
        } else {
            // Auto-detect: look for common root bone names
            rootBone = findRootBone(in: rootEntity)
        }

        guard let rootBoneEntity = rootBone else {
            return nil
        }

        // Extract bone hierarchy
        var bones: [Bone] = []
        extractBones(from: rootBoneEntity, parentIndex: nil, into: &bones, remapping: remapping)

        guard !bones.isEmpty else {
            return nil
        }

        return Skeleton(id: skeletonID, bones: bones, rootBoneIndex: 0)
    }

    /// Common root bone names to search for.
    private static let commonRootBoneNames = [
        "root", "Root", "ROOT",
        "hips", "Hips", "HIPS",
        "pelvis", "Pelvis", "PELVIS",
        "mixamorig:Hips",
        "Armature"
    ]

    private static func findRootBone(in entity: Entity) -> Entity? {
        // First, check if the entity itself is a root bone
        for name in commonRootBoneNames {
            if entity.name == name {
                return entity
            }
        }

        // Search children
        for name in commonRootBoneNames {
            if let found = findEntity(named: name, in: entity) {
                return found
            }
        }

        // If no common name found, look for an entity with "joint" in its name
        // or the first child with children (likely a skeleton root)
        return findFirstJointLikeEntity(in: entity)
    }

    private static func findEntity(named name: String, in entity: Entity) -> Entity? {
        if entity.name == name {
            return entity
        }

        for child in entity.children {
            if let found = findEntity(named: name, in: child) {
                return found
            }
        }

        return nil
    }

    private static func findFirstJointLikeEntity(in entity: Entity) -> Entity? {
        // Look for entities that might be joints
        let jointIndicators = ["joint", "bone", "skeleton", "armature"]

        for child in entity.children {
            let lowercaseName = child.name.lowercased()
            for indicator in jointIndicators {
                if lowercaseName.contains(indicator) {
                    return child
                }
            }
        }

        // Recursively search children
        for child in entity.children {
            if let found = findFirstJointLikeEntity(in: child) {
                return found
            }
        }

        return nil
    }

    private static func extractBones(
        from entity: Entity,
        parentIndex: Int?,
        into bones: inout [Bone],
        remapping: BoneNameRemapping
    ) {
        let boneName = remapping.resolveToSimulation(entity.name)
        let currentIndex = bones.count

        // Extract bind pose from entity transform
        let transform = entity.transform
        let bindPose = BoneTransform(
            position: SimVec3(
                x: transform.translation.x,
                y: transform.translation.y,
                z: transform.translation.z
            ),
            rotation: SimQuaternion(
                x: transform.rotation.vector.x,
                y: transform.rotation.vector.y,
                z: transform.rotation.vector.z,
                w: transform.rotation.vector.w
            ),
            scale: SimVec3(
                x: transform.scale.x,
                y: transform.scale.y,
                z: transform.scale.z
            )
        )

        let bone = Bone(name: boneName, parentIndex: parentIndex, bindPose: bindPose)
        bones.append(bone)

        // Recursively extract children
        for child in entity.children {
            extractBones(from: child, parentIndex: currentIndex, into: &bones, remapping: remapping)
        }
    }
}
#endif
