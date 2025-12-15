#if canImport(RealityKit)
import Foundation
import RealityKit
import NumenCore
import NumenSimulation
import NumenRuntime

// MARK: - Animation Rendering System

/// Handles animation rendering for skeletal meshes.
///
/// The animation rendering system:
/// - Tracks animation state for entities with AnimationPlayer components
/// - Bridges simulation poses to RealityKit joint transforms
/// - Interpolates between simulation ticks for smooth rendering
@MainActor
public final class AnimationRenderingSystem {
    /// Active animation contexts keyed by entity ID.
    private var contexts: [EntityID: AnimationContext] = [:]

    /// Skeleton registry for looking up skeletons.
    private let skeletonRegistry: SkeletonRegistry

    /// Animation clip registry for evaluating poses.
    private let clipRegistry: AnimationClipRegistry

    /// Default bone name remapping to use.
    public var defaultRemapping: BoneNameRemapping = .identity

    /// Interpolation alpha for smooth rendering.
    private var interpolationAlpha: Float = 1.0

    /// Previous tick for interpolation.
    private var previousTick: UInt64 = 0

    /// Current tick for interpolation.
    private var currentTick: UInt64 = 0

    /// Cached decoder to avoid allocating new JSONDecoder every frame
    private let jsonDecoder = JSONDecoder()

    public init(
        skeletonRegistry: SkeletonRegistry = .shared,
        clipRegistry: AnimationClipRegistry = .shared
    ) {
        self.skeletonRegistry = skeletonRegistry
        self.clipRegistry = clipRegistry
    }

    /// Updates animation state from a renderer frame.
    ///
    /// Call this every frame with the latest simulation data.
    ///
    /// - Parameter frame: The renderer frame containing entity states.
    public func update(frame: RendererFrame) {
        // Update tick tracking for interpolation
        previousTick = currentTick
        currentTick = frame.tick.rawValue

        // Calculate interpolation alpha
        if let interpolatedSnapshot = frame.interpolatedSnapshot {
            // Use interpolation diagnostics if available
            if let diagnostics = frame.interpolation,
               let range = diagnostics.sourceRange {
                let totalRange = Float(range.upperBound.rawValue - range.lowerBound.rawValue)
                if totalRange > 0 {
                    let progress = Float(interpolatedSnapshot.tick.rawValue - range.lowerBound.rawValue)
                    interpolationAlpha = min(1.0, max(0.0, progress / totalRange))
                } else {
                    interpolationAlpha = 1.0
                }
            } else {
                interpolationAlpha = 1.0
            }
        } else {
            interpolationAlpha = 1.0
        }

        let snapshot = frame.interpolatedSnapshot ?? frame.snapshot

        // Update each entity's animation context
        for entityState in snapshot.entities {
            updateEntityAnimation(entityState, tick: snapshot.tick.rawValue)
        }

        // Apply animations
        applyAnimations()
    }

    /// Registers an entity for animation rendering.
    ///
    /// - Parameters:
    ///   - entityID: The entity ID.
    ///   - realityKitEntity: The RealityKit entity to animate.
    ///   - skeleton: The simulation skeleton.
    ///   - remapping: Optional bone name remapping.
    public func register(
        entityID: EntityID,
        realityKitEntity: Entity,
        skeleton: Skeleton,
        remapping: BoneNameRemapping? = nil
    ) {
        let context = AnimationContext(
            entityID: entityID,
            skeleton: skeleton,
            remapping: remapping ?? defaultRemapping
        )

        context.bridge.map(to: realityKitEntity)
        contexts[entityID] = context
    }

    /// Unregisters an entity from animation rendering.
    ///
    /// - Parameter entityID: The entity ID to unregister.
    public func unregister(entityID: EntityID) {
        contexts.removeValue(forKey: entityID)
    }

    /// Returns whether an entity is registered for animation.
    public func isRegistered(entityID: EntityID) -> Bool {
        contexts[entityID] != nil
    }

    /// Resets all animation state.
    public func reset() {
        contexts.removeAll()
        previousTick = 0
        currentTick = 0
        interpolationAlpha = 1.0
    }

    // MARK: - Private Methods

    private func updateEntityAnimation(_ entityState: WorldSnapshot.EntityState, tick: UInt64) {
        guard let context = contexts[entityState.entity] else { return }

        // Find AnimationPlayer component
        guard let playerComponent = findAnimationPlayerComponent(in: entityState) else {
            return
        }

        // Evaluate current pose
        let pose = playerComponent.evaluatePose(
            skeleton: context.skeleton,
            clipRegistry: clipRegistry
        )

        // Update synchronizer
        context.synchronizer.update(pose: pose, tick: tick)
    }

    private func findAnimationPlayerComponent(
        in entityState: WorldSnapshot.EntityState
    ) -> AnimationPlayer? {
        let componentID = AnimationPlayer.identifier

        for component in entityState.components {
            if component.identifier == componentID {
                let data = Data(component.payload.bytes)
                return try? jsonDecoder.decode(AnimationPlayer.self, from: data)
            }
        }

        return nil
    }

    private func applyAnimations() {
        for context in contexts.values {
            context.synchronizer.apply(alpha: interpolationAlpha)
        }
    }
}

// MARK: - Animation Context

/// Internal context for tracking animation state per entity.
@MainActor
private final class AnimationContext {
    let entityID: EntityID
    let skeleton: Skeleton
    let bridge: SkeletonBridge
    let synchronizer: PoseSynchronizer

    init(entityID: EntityID, skeleton: Skeleton, remapping: BoneNameRemapping) {
        self.entityID = entityID
        self.skeleton = skeleton
        self.bridge = SkeletonBridge(skeleton: skeleton, remapping: remapping)
        self.synchronizer = PoseSynchronizer(bridge: bridge)
    }
}

// MARK: - Scene Manager Extension

/// Configuration for animation rendering.
public struct AnimationRenderingConfiguration: Sendable {
    /// Whether animation rendering is enabled.
    public var isEnabled: Bool

    /// Default bone name remapping to use.
    public var defaultRemapping: BoneNameRemapping

    /// Whether to enable pose interpolation.
    public var interpolationEnabled: Bool

    public init(
        isEnabled: Bool = true,
        defaultRemapping: BoneNameRemapping = .identity,
        interpolationEnabled: Bool = true
    ) {
        self.isEnabled = isEnabled
        self.defaultRemapping = defaultRemapping
        self.interpolationEnabled = interpolationEnabled
    }

    public static let `default` = AnimationRenderingConfiguration()
    public static let disabled = AnimationRenderingConfiguration(isEnabled: false)
}

// MARK: - Animated Entity Provider

/// Entity provider that supports skeletal animation.
///
/// Wraps another entity provider and adds animation support for
/// entities with AnimationPlayer components.
@MainActor
public final class AnimatedEntityProvider: RealityKitEntityProviding {
    /// The underlying entity provider.
    private let baseProvider: RealityKitEntityProviding

    /// The animation rendering system.
    public let animationSystem: AnimationRenderingSystem

    /// USDZ loader for skeletal meshes.
    private let usdzLoader: USDZSkeletonLoader

    /// Loaded skeleton results keyed by asset name.
    private var loadedSkeletons: [String: USDZSkeletonLoader.LoadResult] = [:]

    /// Cached decoder to avoid allocating new JSONDecoder every frame
    private let jsonDecoder = JSONDecoder()

    public init(
        baseProvider: RealityKitEntityProviding = DefaultRealityKitEntityProvider(),
        animationSystem: AnimationRenderingSystem = AnimationRenderingSystem(),
        usdzLoader: USDZSkeletonLoader = USDZSkeletonLoader()
    ) {
        self.baseProvider = baseProvider
        self.animationSystem = animationSystem
        self.usdzLoader = usdzLoader
    }

    public func makeEntity(
        for state: WorldSnapshot.EntityState,
        reusing candidate: Entity?
    ) -> Entity {
        // Check if this entity has a skeletal mesh component
        if let skeletalInfo = findSkeletalMeshInfo(in: state),
           let loadResult = loadedSkeletons[skeletalInfo.assetName] {
            // Clone the loaded entity for this instance
            let entity = loadResult.entity.clone(recursive: true)
            entity.name = "entity-\(state.entity.rawValue)"

            // Register for animation
            animationSystem.register(
                entityID: state.entity,
                realityKitEntity: entity,
                skeleton: loadResult.skeleton,
                remapping: loadResult.bridge.remapping
            )

            return entity
        }

        // Fall back to base provider
        return baseProvider.makeEntity(for: state, reusing: candidate)
    }

    public func updateEntity(_ entity: Entity, for state: WorldSnapshot.EntityState) {
        baseProvider.updateEntity(entity, for: state)
    }

    /// Pre-loads a skeletal mesh asset.
    ///
    /// - Parameters:
    ///   - assetName: Name of the USDZ asset.
    ///   - skeletonID: ID for the skeleton.
    /// - Returns: The load result, or nil if loading failed.
    @discardableResult
    public func preloadSkeletalMesh(
        named assetName: String,
        skeletonID: SkeletonID
    ) async throws -> USDZSkeletonLoader.LoadResult? {
        if let existing = loadedSkeletons[assetName] {
            return existing
        }

        guard let result = try await usdzLoader.load(named: assetName, skeletonID: skeletonID) else {
            return nil
        }

        loadedSkeletons[assetName] = result
        SkeletonRegistry.shared.register(result.skeleton)

        return result
    }

    /// Clears loaded skeletal meshes.
    public func clearLoadedMeshes() {
        loadedSkeletons.removeAll()
    }

    // MARK: - Private

    private struct SkeletalMeshInfo {
        var assetName: String
        var skeletonID: SkeletonID
    }

    private func findSkeletalMeshInfo(in state: WorldSnapshot.EntityState) -> SkeletalMeshInfo? {
        // Look for a skeletal mesh component
        // This would be added by the DSL when configuring animated models
        for component in state.components {
            if component.identifier.rawValue == "numen.render.skeletalMesh" {
                let data = Data(component.payload.bytes)
                if let info = try? jsonDecoder.decode(SkeletalMeshPayload.self, from: data) {
                    return SkeletalMeshInfo(
                        assetName: info.assetName,
                        skeletonID: SkeletonID(rawValue: info.skeletonID)
                    )
                }
            }
        }
        return nil
    }

    private struct SkeletalMeshPayload: Codable {
        var assetName: String
        var skeletonID: String
    }
}
#endif
