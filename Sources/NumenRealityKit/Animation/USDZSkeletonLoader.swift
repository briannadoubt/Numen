#if canImport(RealityKit)
import Foundation
import RealityKit
import NumenCore

// MARK: - USDZ Skeleton Loader

/// Loads skeletal meshes from USDZ files and extracts skeleton data for simulation.
@MainActor
public final class USDZSkeletonLoader {
    /// Result of loading a USDZ with skeleton.
    public struct LoadResult: Sendable {
        /// The loaded RealityKit entity.
        public let entity: Entity

        /// The extracted simulation skeleton.
        public let skeleton: Skeleton

        /// The skeleton bridge for pose synchronization.
        public let bridge: SkeletonBridge

        /// Bones that could not be mapped.
        public let unmappedBones: [String]
    }

    /// Bone name remapping to use for extraction.
    public var remapping: BoneNameRemapping

    public init(remapping: BoneNameRemapping = .identity) {
        self.remapping = remapping
    }

    /// Loads a USDZ file and extracts skeleton data.
    ///
    /// - Parameters:
    ///   - named: The name of the USDZ file (without extension) in the app bundle.
    ///   - skeletonID: ID to assign to the extracted skeleton.
    /// - Returns: The load result, or nil if loading failed.
    public func load(
        named: String,
        skeletonID: SkeletonID
    ) async throws -> LoadResult? {
        // Load the entity from USDZ
        let entity = try await Entity(named: named)

        return process(entity: entity, skeletonID: skeletonID)
    }

    /// Loads a USDZ file from a URL and extracts skeleton data.
    ///
    /// - Parameters:
    ///   - url: URL to the USDZ file.
    ///   - skeletonID: ID to assign to the extracted skeleton.
    /// - Returns: The load result, or nil if loading failed.
    public func load(
        contentsOf url: URL,
        skeletonID: SkeletonID
    ) async throws -> LoadResult? {
        // Load the entity from URL
        let entity = try await Entity(contentsOf: url)

        return process(entity: entity, skeletonID: skeletonID)
    }

    /// Processes an already-loaded entity to extract skeleton data.
    ///
    /// - Parameters:
    ///   - entity: The loaded RealityKit entity.
    ///   - skeletonID: ID to assign to the extracted skeleton.
    /// - Returns: The load result, or nil if no skeleton found.
    public func process(
        entity: Entity,
        skeletonID: SkeletonID
    ) -> LoadResult? {
        // Extract skeleton from entity hierarchy
        guard let skeleton = SkeletonExtractor.extractSkeleton(
            from: entity,
            skeletonID: skeletonID,
            remapping: remapping
        ) else {
            return nil
        }

        // Create bridge and map to entity
        let bridge = SkeletonBridge(skeleton: skeleton, remapping: remapping)
        bridge.map(to: entity)

        // Find unmapped bones
        let mappedIndices = Set(bridge.mappedBoneIndices)
        let unmappedBones = skeleton.bones.enumerated()
            .filter { !mappedIndices.contains($0.offset) }
            .map { $0.element.name }

        return LoadResult(
            entity: entity,
            skeleton: skeleton,
            bridge: bridge,
            unmappedBones: unmappedBones
        )
    }
}

// MARK: - Animation Clip Extraction

/// Extracts animation clips from RealityKit animation resources.
///
/// Note: RealityKit's animation system is somewhat opaque, so this
/// extraction may not capture all animation data perfectly. For best
/// results, consider using a separate animation pipeline that exports
/// directly to the simulation format.
@MainActor
public enum AnimationClipExtractor {
    /// Extracts available animation names from an entity.
    ///
    /// - Parameter entity: The entity to inspect.
    /// - Returns: Names of available animations.
    public static func availableAnimations(in entity: Entity) -> [String] {
        entity.availableAnimations.map { $0.name ?? "unnamed" }
    }

    /// Creates a simple placeholder animation clip.
    ///
    /// Since RealityKit doesn't expose animation curve data directly,
    /// this creates a placeholder that can be used for timing reference.
    /// Actual bone animation should be extracted through a proper asset
    /// pipeline.
    ///
    /// - Parameters:
    ///   - name: Name for the clip.
    ///   - duration: Duration in seconds.
    ///   - id: Clip ID.
    /// - Returns: A placeholder animation clip.
    public static func createPlaceholder(
        name: String,
        duration: Float,
        id: AnimationClipID
    ) -> AnimationClip {
        AnimationClip(
            id: id,
            name: name,
            duration: duration,
            curves: [:],
            events: [],
            defaultLoopMode: .loop
        )
    }
}

// MARK: - Skeleton Registration Helper

/// Helper for registering skeletons extracted from USDZ files.
public extension SkeletonRegistry {
    /// Registers a skeleton extracted from a USDZ load result.
    ///
    /// - Parameter result: The USDZ load result containing the skeleton.
    @MainActor
    func register(from result: USDZSkeletonLoader.LoadResult) {
        register(result.skeleton)
    }
}
#endif
