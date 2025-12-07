#if canImport(RealityKit)
import Foundation
import RealityKit
import NumenCore

// MARK: - Pose Synchronizer

/// Synchronizes simulation poses to RealityKit entity transforms.
///
/// The synchronizer handles:
/// - Applying bone transforms from simulation to RealityKit entities
/// - Interpolation between simulation ticks for smooth rendering
/// - Coordinate space transformation if needed
@MainActor
public final class PoseSynchronizer {
    /// The skeleton bridge providing bone-to-entity mapping.
    public let bridge: SkeletonBridge

    /// Previous pose for interpolation.
    private var previousPose: Pose?

    /// Current pose for interpolation.
    private var currentPose: Pose?

    /// Previous simulation tick.
    private var previousTick: UInt64 = 0

    /// Current simulation tick.
    private var currentTick: UInt64 = 0

    /// Coordinate space transform applied to all bone transforms.
    /// Use this to handle different coordinate conventions in assets.
    public var coordinateSpaceTransform: BoneTransform = .identity

    /// Whether interpolation is enabled.
    public var interpolationEnabled: Bool = true

    public init(bridge: SkeletonBridge) {
        self.bridge = bridge
    }

    /// Updates the synchronizer with a new pose from simulation.
    ///
    /// - Parameters:
    ///   - pose: The new pose from simulation.
    ///   - tick: The simulation tick this pose is from.
    public func update(pose: Pose, tick: UInt64) {
        // Shift current to previous
        previousPose = currentPose
        previousTick = currentTick

        // Store new pose
        currentPose = pose
        currentTick = tick
    }

    /// Applies the current pose to RealityKit entities.
    ///
    /// Call this every render frame. When interpolation is enabled,
    /// the `alpha` parameter controls blending between the previous
    /// and current simulation poses.
    ///
    /// - Parameter alpha: Interpolation factor (0.0 = previous, 1.0 = current).
    public func apply(alpha: Float = 1.0) {
        guard bridge.isMapped else { return }

        let poseToApply: Pose
        if interpolationEnabled,
           let prev = previousPose,
           let curr = currentPose,
           alpha < 1.0 {
            poseToApply = prev.interpolated(to: curr, t: alpha)
        } else if let curr = currentPose {
            poseToApply = curr
        } else {
            return
        }

        applyPose(poseToApply)
    }

    /// Applies a pose directly without interpolation.
    ///
    /// - Parameter pose: The pose to apply.
    public func applyPose(_ pose: Pose) {
        guard bridge.isMapped else { return }

        for boneIndex in bridge.mappedBoneIndices {
            guard boneIndex < pose.boneTransforms.count,
                  let entity = bridge.entity(for: boneIndex) else {
                continue
            }

            let boneTransform = pose.boneTransforms[boneIndex]

            // Apply coordinate space transform if needed
            let finalTransform: BoneTransform
            if coordinateSpaceTransform.position != .zero ||
               coordinateSpaceTransform.rotation != .identity ||
               coordinateSpaceTransform.scale != .one {
                finalTransform = coordinateSpaceTransform.composed(with: boneTransform)
            } else {
                finalTransform = boneTransform
            }

            // Apply to RealityKit entity
            entity.transform = Transform(
                scale: SIMD3<Float>(
                    finalTransform.scale.x,
                    finalTransform.scale.y,
                    finalTransform.scale.z
                ),
                rotation: simd_quatf(
                    vector: SIMD4<Float>(
                        finalTransform.rotation.x,
                        finalTransform.rotation.y,
                        finalTransform.rotation.z,
                        finalTransform.rotation.w
                    )
                ),
                translation: SIMD3<Float>(
                    finalTransform.position.x,
                    finalTransform.position.y,
                    finalTransform.position.z
                )
            )
        }
    }

    /// Applies world-space transforms to RealityKit entities.
    ///
    /// Use this when you need to set entities to their world-space positions
    /// rather than local-space transforms.
    ///
    /// - Parameters:
    ///   - pose: The pose to apply.
    ///   - skeleton: The skeleton for hierarchy computation.
    public func applyWorldSpace(pose: Pose, skeleton: Skeleton) {
        guard bridge.isMapped else { return }

        let worldTransforms = pose.computeWorldTransforms(skeleton: skeleton)

        for boneIndex in bridge.mappedBoneIndices {
            guard boneIndex < worldTransforms.count,
                  let entity = bridge.entity(for: boneIndex) else {
                continue
            }

            let worldTransform = worldTransforms[boneIndex]

            // For world-space application, we need to set the entity's
            // world transform, not its local transform
            entity.setPosition(
                SIMD3<Float>(
                    worldTransform.position.x,
                    worldTransform.position.y,
                    worldTransform.position.z
                ),
                relativeTo: nil
            )
            entity.setOrientation(
                simd_quatf(
                    vector: SIMD4<Float>(
                        worldTransform.rotation.x,
                        worldTransform.rotation.y,
                        worldTransform.rotation.z,
                        worldTransform.rotation.w
                    )
                ),
                relativeTo: nil
            )
            entity.setScale(
                SIMD3<Float>(
                    worldTransform.scale.x,
                    worldTransform.scale.y,
                    worldTransform.scale.z
                ),
                relativeTo: nil
            )
        }
    }

    /// Resets the synchronizer, clearing cached poses.
    public func reset() {
        previousPose = nil
        currentPose = nil
        previousTick = 0
        currentTick = 0
    }
}

// MARK: - Animation Bridge Component

/// Component that bridges animation state for a single entity.
///
/// Attach this to entities that need animation synchronization.
/// The renderer will update these components each frame.
@MainActor
public final class AnimationBridgeComponent {
    /// The skeleton bridge for this entity.
    public let bridge: SkeletonBridge

    /// The pose synchronizer for this entity.
    public let synchronizer: PoseSynchronizer

    /// The entity ID this component is attached to.
    public let entityID: EntityID

    /// Whether animation bridging is active.
    public var isActive: Bool = true

    public init(
        entityID: EntityID,
        skeleton: Skeleton,
        remapping: BoneNameRemapping = .identity
    ) {
        self.entityID = entityID
        self.bridge = SkeletonBridge(skeleton: skeleton, remapping: remapping)
        self.synchronizer = PoseSynchronizer(bridge: bridge)
    }

    /// Sets up the bridge with a RealityKit entity.
    ///
    /// - Parameter rootEntity: The root entity containing the skeletal mesh.
    /// - Returns: The number of bones successfully mapped.
    @discardableResult
    public func setup(with rootEntity: Entity) -> Int {
        bridge.map(to: rootEntity)
    }

    /// Updates the bridge with new animation state.
    ///
    /// - Parameters:
    ///   - pose: The current pose from simulation.
    ///   - tick: The simulation tick.
    public func update(pose: Pose, tick: UInt64) {
        guard isActive else { return }
        synchronizer.update(pose: pose, tick: tick)
    }

    /// Applies the current animation state to RealityKit.
    ///
    /// - Parameter alpha: Interpolation factor for smooth rendering.
    public func apply(alpha: Float) {
        guard isActive && bridge.isMapped else { return }
        synchronizer.apply(alpha: alpha)
    }

    /// Resets the bridge component.
    public func reset() {
        synchronizer.reset()
        bridge.reset()
    }
}

// MARK: - Animation Bridge Registry

/// Registry for managing animation bridges across multiple entities.
@MainActor
public final class AnimationBridgeRegistry {
    /// Bridges keyed by entity ID.
    private var bridges: [EntityID: AnimationBridgeComponent] = [:]

    public init() {}

    /// Registers an animation bridge for an entity.
    public func register(_ bridge: AnimationBridgeComponent) {
        bridges[bridge.entityID] = bridge
    }

    /// Returns the bridge for an entity.
    public func bridge(for entityID: EntityID) -> AnimationBridgeComponent? {
        bridges[entityID]
    }

    /// Removes the bridge for an entity.
    @discardableResult
    public func remove(entityID: EntityID) -> AnimationBridgeComponent? {
        bridges.removeValue(forKey: entityID)
    }

    /// Updates all bridges with new poses from simulation.
    ///
    /// - Parameters:
    ///   - poses: Map of entity ID to pose.
    ///   - tick: The simulation tick.
    public func update(poses: [EntityID: Pose], tick: UInt64) {
        for (entityID, pose) in poses {
            bridges[entityID]?.update(pose: pose, tick: tick)
        }
    }

    /// Applies all bridges.
    ///
    /// - Parameter alpha: Interpolation factor.
    public func applyAll(alpha: Float) {
        for bridge in bridges.values {
            bridge.apply(alpha: alpha)
        }
    }

    /// Resets all bridges.
    public func reset() {
        for bridge in bridges.values {
            bridge.reset()
        }
        bridges.removeAll()
    }

    /// Returns all registered entity IDs.
    public var registeredEntityIDs: [EntityID] {
        Array(bridges.keys)
    }

    /// Returns the number of registered bridges.
    public var count: Int {
        bridges.count
    }
}
#endif
