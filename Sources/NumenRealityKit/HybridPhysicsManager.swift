#if canImport(RealityKit)
import Foundation
import RealityKit
import NumenCore
import NumenRuntime
import NumenSimulation

// MARK: - Physics Mode

/// Defines how an entity participates in the physics system.
public enum PhysicsMode: String, Sendable, Codable, Hashable {
    /// Entity is authoritative in NumenSimulation. Drives a RealityKit kinematic body.
    /// Physics is deterministic and affects gameplay.
    case simulated

    /// Entity uses RealityKit physics only for visual effects.
    /// Does not affect gameplay or authoritative simulation.
    case visualOnly

    /// Static geometry. No physics simulation, used as collision geometry only.
    case `static`
}

// MARK: - Hybrid Physics Configuration

/// Configuration for the hybrid physics system.
public struct HybridPhysicsConfiguration: Sendable {
    /// Whether to sync authoritative body transforms to RealityKit kinematic bodies.
    public var syncTransforms: Bool

    /// Whether to sync velocities for prediction/interpolation in RealityKit.
    public var syncVelocities: Bool

    /// Collision group raw value for authoritative bodies in RealityKit.
    /// Visual debris will collide with this group.
    public var authoritativeCollisionGroupRawValue: UInt32

    /// Collision group raw value for visual-only physics.
    public var visualOnlyCollisionGroupRawValue: UInt32

    /// Default physics material for RealityKit bodies.
    public var defaultRestitution: Float
    public var defaultFriction: Float

    /// Get the collision group for authoritative bodies.
    public var authoritativeCollisionGroup: CollisionGroup {
        CollisionGroup(rawValue: authoritativeCollisionGroupRawValue)
    }

    /// Get the collision group for visual-only physics.
    public var visualOnlyCollisionGroup: CollisionGroup {
        CollisionGroup(rawValue: visualOnlyCollisionGroupRawValue)
    }

    public init(
        syncTransforms: Bool = true,
        syncVelocities: Bool = true,
        authoritativeCollisionGroupRawValue: UInt32 = CollisionGroup.default.rawValue,
        visualOnlyCollisionGroupRawValue: UInt32 = 1 << 1,
        defaultRestitution: Float = 0.3,
        defaultFriction: Float = 0.5
    ) {
        self.syncTransforms = syncTransforms
        self.syncVelocities = syncVelocities
        self.authoritativeCollisionGroupRawValue = authoritativeCollisionGroupRawValue
        self.visualOnlyCollisionGroupRawValue = visualOnlyCollisionGroupRawValue
        self.defaultRestitution = defaultRestitution
        self.defaultFriction = defaultFriction
    }

    public static let `default` = HybridPhysicsConfiguration()
}

// MARK: - Hybrid Physics Manager

/// Manages the hybrid physics system where NumenSimulation is authoritative
/// and RealityKit provides visual-only physics effects.
///
/// Key responsibilities:
/// - One-way sync: NumenSimulation → RealityKit (never reverse)
/// - Authoritative bodies are kinematic in RealityKit
/// - Visual debris uses RealityKit physics for cosmetic effects
/// - No RealityKit physics can affect authoritative simulation
@MainActor
public final class HybridPhysicsManager {
    /// Configuration for hybrid physics behavior.
    public var configuration: HybridPhysicsConfiguration

    /// Mapping from EntityID to RealityKit entity for sync.
    private var entityMap: [EntityID: Entity] = [:]

    /// Entities marked as authoritative (driven by NumenSimulation).
    private var authoritativeEntities: Set<EntityID> = []

    /// Cached decoder to avoid allocating new JSONDecoder every frame
    private let jsonDecoder = JSONDecoder()

    /// Weak reference to the scene for adding debris.
    private weak var rootAnchor: Entity?

    /// Debris manager for visual effects.
    public let debrisSystem: VisualDebrisSystem

    public init(configuration: HybridPhysicsConfiguration = .default) {
        self.configuration = configuration
        self.debrisSystem = VisualDebrisSystem(collisionGroup: configuration.visualOnlyCollisionGroup)
    }

    /// Attach to a root anchor for spawning debris and managing physics.
    public func attach(to anchor: Entity) {
        rootAnchor = anchor
        debrisSystem.attach(to: anchor)

        // Register as the debris spawn handler for DSL callbacks
        DebrisSpawnerRegistry.shared.registerHandler { [weak self] request in
            Task { @MainActor in
                self?.handleDebrisSpawnRequest(request)
            }
        }
    }

    /// Handle a debris spawn request from DSL code.
    private func handleDebrisSpawnRequest(_ request: DebrisSpawnRequest) {
        // Convert DSL configuration to RealityKit configuration
        let rkConfig = convertDebrisConfiguration(request.configuration)

        if let direction = request.direction {
            debrisSystem.spawn(
                at: request.position,
                direction: direction,
                spread: request.spread,
                count: request.count,
                configuration: rkConfig
            )
        } else {
            debrisSystem.spawn(
                at: request.position,
                count: request.count,
                configuration: rkConfig
            )
        }
    }

    /// Convert DSL debris configuration to RealityKit debris configuration.
    private func convertDebrisConfiguration(_ dsl: DSLDebrisConfiguration) -> DebrisConfiguration {
        let meshType: DebrisConfiguration.MeshType
        switch dsl.meshType {
        case .box(let size):
            meshType = .box(size: size)
        case .sphere(let radius):
            meshType = .sphere(radius: radius)
        case .random(let minSize, let maxSize):
            meshType = .random(minSize: minSize, maxSize: maxSize)
        }

        return DebrisConfiguration(
            meshType: meshType,
            color: DebrisColor(
                red: dsl.color.red,
                green: dsl.color.green,
                blue: dsl.color.blue,
                alpha: dsl.color.alpha
            ),
            mass: dsl.mass,
            restitution: dsl.restitution,
            friction: dsl.friction,
            velocityRange: dsl.velocityRange,
            upwardBias: dsl.upwardBias,
            angularVelocityRange: dsl.angularVelocityRange,
            lifetime: dsl.lifetime,
            fadeOut: dsl.fadeOut,
            fadeDuration: 0.5
        )
    }

    /// Register a RealityKit entity to be synced from authoritative simulation.
    ///
    /// - Parameters:
    ///   - entity: The RealityKit entity.
    ///   - entityID: The simulation entity ID.
    ///   - mode: How this entity participates in physics.
    public func register(
        _ entity: Entity,
        for entityID: EntityID,
        mode: PhysicsMode
    ) {
        entityMap[entityID] = entity

        switch mode {
        case .simulated:
            authoritativeEntities.insert(entityID)
            configureAsKinematic(entity)

        case .visualOnly:
            configureAsVisualPhysics(entity)

        case .static:
            configureAsStatic(entity)
        }
    }

    /// Unregister an entity from the hybrid physics system.
    public func unregister(_ entityID: EntityID) {
        entityMap.removeValue(forKey: entityID)
        authoritativeEntities.remove(entityID)
    }

    /// Sync authoritative simulation state to RealityKit kinematic bodies.
    ///
    /// Call this each frame after receiving a simulation snapshot.
    public func sync(from snapshot: WorldSnapshot) {
        guard configuration.syncTransforms else { return }

        for entityState in snapshot.entities {
            guard authoritativeEntities.contains(entityState.entity),
                  let rkEntity = entityMap[entityState.entity] else { continue }

            // Extract transform and velocity from snapshot
            let (transform, velocity) = extractPhysicsData(from: entityState)

            // Update RealityKit kinematic body
            syncTransform(transform, to: rkEntity)

            if configuration.syncVelocities {
                syncVelocity(velocity, to: rkEntity)
            }
        }

        // Update debris system
        debrisSystem.update()
    }

    /// Reset all tracked entities.
    public func reset() {
        entityMap.removeAll()
        authoritativeEntities.removeAll()
        debrisSystem.reset()
        DebrisSpawnerRegistry.shared.unregisterHandler()
    }

    // MARK: - Configuration Helpers

    private func configureAsKinematic(_ entity: Entity) {
        // RealityKit kinematic bodies are driven by code, not forces
        guard let modelEntity = entity as? ModelEntity else { return }

        // Generate collision shape from model
        let shape = ShapeResource.generateConvex(from: modelEntity.model?.mesh ?? MeshResource.generateBox(size: 0.5))

        // Configure as kinematic (mode: .kinematic)
        modelEntity.physicsBody = PhysicsBodyComponent(
            shapes: [shape],
            mass: 0,  // Kinematic bodies have infinite mass
            mode: .kinematic
        )

        // Set collision filter so debris can collide
        modelEntity.collision = CollisionComponent(
            shapes: [shape],
            filter: CollisionFilter(
                group: configuration.authoritativeCollisionGroup,
                mask: .all
            )
        )
    }

    private func configureAsVisualPhysics(_ entity: Entity) {
        // Visual-only physics uses RealityKit dynamic simulation
        guard let modelEntity = entity as? ModelEntity else { return }

        let shape = ShapeResource.generateConvex(from: modelEntity.model?.mesh ?? MeshResource.generateBox(size: 0.5))

        modelEntity.physicsBody = PhysicsBodyComponent(
            shapes: [shape],
            mass: 1.0,
            material: PhysicsMaterialResource.generate(
                friction: configuration.defaultFriction,
                restitution: configuration.defaultRestitution
            ),
            mode: .dynamic
        )

        modelEntity.collision = CollisionComponent(
            shapes: [shape],
            filter: CollisionFilter(
                group: configuration.visualOnlyCollisionGroup,
                mask: configuration.authoritativeCollisionGroup  // Collide with authoritative
            )
        )
    }

    private func configureAsStatic(_ entity: Entity) {
        guard let modelEntity = entity as? ModelEntity else { return }

        let shape = ShapeResource.generateConvex(from: modelEntity.model?.mesh ?? MeshResource.generateBox(size: 0.5))

        modelEntity.physicsBody = PhysicsBodyComponent(
            shapes: [shape],
            mass: 0,
            mode: .static
        )

        modelEntity.collision = CollisionComponent(
            shapes: [shape],
            filter: CollisionFilter(
                group: configuration.authoritativeCollisionGroup,
                mask: .all
            )
        )
    }

    // MARK: - Sync Helpers

    private func extractPhysicsData(from state: WorldSnapshot.EntityState) -> (SimTransform, SimVec3) {
        var transform = SimTransform.identity
        var velocity = SimVec3.zero

        for component in state.components {
            switch component.identifier.rawValue {
            case "entity.transform":
                if let payload = try? jsonDecoder.decode(TransformPayload.self, from: Data(component.payload.bytes)) {
                    transform = payload.transform
                }
            case "entity.motion":
                if let payload = try? jsonDecoder.decode(MotionPayload.self, from: Data(component.payload.bytes)) {
                    velocity = payload.kinematics.linearVelocity
                }
            default:
                continue
            }
        }

        return (transform, velocity)
    }

    private func syncTransform(_ transform: SimTransform, to entity: Entity) {
        entity.transform = transform.realityKitTransform()
    }

    private func syncVelocity(_ velocity: SimVec3, to entity: Entity) {
        // PhysicsMotionComponent allows setting velocity on kinematic bodies
        // for interpolation/extrapolation
        guard let modelEntity = entity as? ModelEntity else { return }

        if modelEntity.physicsMotion == nil {
            modelEntity.physicsMotion = PhysicsMotionComponent()
        }

        modelEntity.physicsMotion?.linearVelocity = SIMD3<Float>(velocity.x, velocity.y, velocity.z)
    }

    // MARK: - Payload Types

    private struct TransformPayload: Decodable {
        var transform: SimTransform
    }

    private struct MotionPayload: Decodable {
        var kinematics: EntityState.Kinematics
    }
}

#endif
