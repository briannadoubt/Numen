#if canImport(RealityKit)
import Foundation
import RealityKit
import NumenCore
import NumenRuntime
import NumenSimulation

/// Renders physics debug visuals: collision bounds, velocity vectors, contact points, and ground state.
@MainActor
public final class PhysicsDebugRenderer {
    private var boundingBoxEntities: [EntityID: Entity] = [:]
    private var velocityArrowEntities: [EntityID: Entity] = [:]
    private var groundIndicatorEntities: [EntityID: Entity] = [:]
    private var contactPointEntities: [Entity] = []
    private var contactPointPool: [Entity] = []
    private weak var rootAnchor: Entity?

    private let greenMaterial: RealityKit.Material
    private let yellowMaterial: RealityKit.Material
    private let redMaterial: RealityKit.Material
    private let blueMaterial: RealityKit.Material
    private let orangeMaterial: RealityKit.Material
    private let cyanMaterial: RealityKit.Material

    public init() {
        if #available(iOS 15.0, macOS 12.0, visionOS 1.0, *) {
            greenMaterial = UnlitMaterial(color: PlatformColor(red: 0.2, green: 0.8, blue: 0.2, alpha: 0.6))
            yellowMaterial = UnlitMaterial(color: PlatformColor(red: 0.9, green: 0.9, blue: 0.1, alpha: 0.7))
            redMaterial = UnlitMaterial(color: PlatformColor(red: 0.9, green: 0.2, blue: 0.2, alpha: 0.7))
            blueMaterial = UnlitMaterial(color: PlatformColor(red: 0.2, green: 0.5, blue: 0.9, alpha: 0.8))
            orangeMaterial = UnlitMaterial(color: PlatformColor(red: 0.9, green: 0.5, blue: 0.1, alpha: 0.8))
            cyanMaterial = UnlitMaterial(color: PlatformColor(red: 0.1, green: 0.8, blue: 0.8, alpha: 0.8))
        } else {
            greenMaterial = SimpleMaterial(color: PlatformColor(red: 0.2, green: 0.8, blue: 0.2, alpha: 0.6), isMetallic: false)
            yellowMaterial = SimpleMaterial(color: PlatformColor(red: 0.9, green: 0.9, blue: 0.1, alpha: 0.7), isMetallic: false)
            redMaterial = SimpleMaterial(color: PlatformColor(red: 0.9, green: 0.2, blue: 0.2, alpha: 0.7), isMetallic: false)
            blueMaterial = SimpleMaterial(color: PlatformColor(red: 0.2, green: 0.5, blue: 0.9, alpha: 0.8), isMetallic: false)
            orangeMaterial = SimpleMaterial(color: PlatformColor(red: 0.9, green: 0.5, blue: 0.1, alpha: 0.8), isMetallic: false)
            cyanMaterial = SimpleMaterial(color: PlatformColor(red: 0.1, green: 0.8, blue: 0.8, alpha: 0.8), isMetallic: false)
        }
    }

    /// Call this once when attaching to a scene to establish the debug root.
    public func attach(to anchor: Entity) {
        rootAnchor = anchor
    }

    /// Updates all physics debug visuals based on the current frame.
    public func update(
        frame: RendererFrame,
        collisionPairs: Set<WorldState.CollisionPair>,
        collisionEvents: [WorldState.CollisionEvent]
    ) {
        guard let root = rootAnchor else { return }

        let snapshot = frame.interpolatedSnapshot ?? frame.snapshot
        var activeEntityIDs = Set<EntityID>()

        // Update bounding boxes and velocity arrows for each entity
        for entityState in snapshot.entities {
            activeEntityIDs.insert(entityState.entity)

            let entityData = decodeEntityData(from: entityState)
            let isColliding = isEntityColliding(entityState.entity, in: collisionPairs)
            let isTrigger = entityData.collision?.isTrigger ?? false

            updateBoundingBox(
                for: entityState.entity,
                transform: entityData.transform,
                collision: entityData.collision,
                isColliding: isColliding,
                isTrigger: isTrigger,
                under: root
            )

            updateVelocityArrow(
                for: entityState.entity,
                transform: entityData.transform,
                velocity: entityData.velocity,
                under: root
            )

            updateGroundIndicator(
                for: entityState.entity,
                transform: entityData.transform,
                isGrounded: entityData.isGrounded,
                groundNormal: entityData.groundNormal,
                under: root
            )
        }

        // Show contact points from collision events
        updateContactPoints(from: collisionEvents, under: root)

        // Clean up entities that no longer exist
        cleanupRemovedEntities(activeIDs: activeEntityIDs)
    }

    /// Removes all debug visuals.
    public func reset() {
        for (_, entity) in boundingBoxEntities {
            entity.removeFromParent()
        }
        for (_, entity) in velocityArrowEntities {
            entity.removeFromParent()
        }
        for (_, entity) in groundIndicatorEntities {
            entity.removeFromParent()
        }
        for entity in contactPointEntities {
            entity.removeFromParent()
            contactPointPool.append(entity)
        }
        boundingBoxEntities.removeAll()
        velocityArrowEntities.removeAll()
        groundIndicatorEntities.removeAll()
        contactPointEntities.removeAll()
    }

    // MARK: - Bounding Box

    private func updateBoundingBox(
        for entityID: EntityID,
        transform: SimTransform,
        collision: EntityState.Collision?,
        isColliding: Bool,
        isTrigger: Bool,
        under root: Entity
    ) {
        guard let collision = collision else {
            // No collision shape - remove any existing debug box
            if let existing = boundingBoxEntities.removeValue(forKey: entityID) {
                existing.removeFromParent()
            }
            return
        }

        let entity = boundingBoxEntities[entityID] ?? createWireframeBox(for: entityID, under: root)
        boundingBoxEntities[entityID] = entity

        // Position at entity center + collision offset
        let center = transform.position + collision.offset
        entity.position = SIMD3<Float>(center.x, center.y, center.z)

        // Scale to match half extents (wireframe is unit sized)
        let scale = collision.halfExtents * 2
        entity.scale = SIMD3<Float>(scale.x, scale.y, scale.z)

        // Color based on state
        let material: RealityKit.Material
        if isTrigger {
            material = redMaterial
        } else if isColliding {
            material = yellowMaterial
        } else {
            material = greenMaterial
        }

        if let modelEntity = entity as? ModelEntity {
            modelEntity.model?.materials = [material]
        }
    }

    private func createWireframeBox(for entityID: EntityID, under root: Entity) -> Entity {
        // Create a wireframe-style box using thin boxes for edges
        let container = Entity()
        container.name = "PhysicsDebug.Bounds.\(entityID.rawValue)"

        // For simplicity, use a transparent box mesh
        // A true wireframe would require 12 edge cylinders, but this is cleaner
        let mesh = MeshResource.generateBox(size: 1.0)
        let modelEntity = ModelEntity(mesh: mesh, materials: [greenMaterial])
        modelEntity.transform = .identity

        // Make it slightly transparent by using the material alpha
        container.addChild(modelEntity)
        root.addChild(container)

        return modelEntity
    }

    // MARK: - Velocity Arrow

    private func updateVelocityArrow(
        for entityID: EntityID,
        transform: SimTransform,
        velocity: SimVec3,
        under root: Entity
    ) {
        let speed = velocity.length
        let minSpeed: Float = 0.1

        if speed < minSpeed {
            // Too slow - hide arrow
            if let existing = velocityArrowEntities[entityID] {
                existing.isEnabled = false
            }
            return
        }

        let entity = velocityArrowEntities[entityID] ?? createVelocityArrow(for: entityID, under: root)
        velocityArrowEntities[entityID] = entity
        entity.isEnabled = true

        // Position at entity center
        entity.position = SIMD3<Float>(transform.position.x, transform.position.y, transform.position.z)

        // Scale length based on speed (capped)
        let arrowLength = min(speed * 0.1, 2.0)
        entity.scale = SIMD3<Float>(0.02, 0.02, arrowLength)

        // Rotate to point in velocity direction
        let direction = velocity.normalized
        let forward = SIMD3<Float>(0, 0, 1)
        if direction.length > 0.001 {
            entity.orientation = simd_quatf(from: forward, to: SIMD3<Float>(direction.x, direction.y, direction.z))
        }

        // Color: blue for horizontal, orange for falling
        let material = velocity.y < -0.5 ? orangeMaterial : blueMaterial
        if let modelEntity = entity as? ModelEntity {
            modelEntity.model?.materials = [material]
        }
    }

    private func createVelocityArrow(for entityID: EntityID, under root: Entity) -> Entity {
        let mesh = MeshResource.generateBox(size: 1.0)
        let entity = ModelEntity(mesh: mesh, materials: [blueMaterial])
        entity.name = "PhysicsDebug.Velocity.\(entityID.rawValue)"
        root.addChild(entity)
        return entity
    }

    // MARK: - Ground Indicator

    private func updateGroundIndicator(
        for entityID: EntityID,
        transform: SimTransform,
        isGrounded: Bool,
        groundNormal: SimVec3?,
        under root: Entity
    ) {
        if !isGrounded {
            if let existing = groundIndicatorEntities[entityID] {
                existing.isEnabled = false
            }
            return
        }

        let entity = groundIndicatorEntities[entityID] ?? createGroundIndicator(for: entityID, under: root)
        groundIndicatorEntities[entityID] = entity
        entity.isEnabled = true

        // Position slightly below entity
        entity.position = SIMD3<Float>(transform.position.x, transform.position.y - 0.5, transform.position.z)

        // Rotate to align with ground normal if available
        if let normal = groundNormal {
            let up = SIMD3<Float>(0, 1, 0)
            entity.orientation = simd_quatf(from: up, to: SIMD3<Float>(normal.x, normal.y, normal.z))
        }
    }

    private func createGroundIndicator(for entityID: EntityID, under root: Entity) -> Entity {
        // Small disc/plane to show grounded state
        let mesh = MeshResource.generatePlane(width: 0.3, depth: 0.3)
        let entity = ModelEntity(mesh: mesh, materials: [cyanMaterial])
        entity.name = "PhysicsDebug.Ground.\(entityID.rawValue)"
        root.addChild(entity)
        return entity
    }

    // MARK: - Contact Points

    private func updateContactPoints(from events: [WorldState.CollisionEvent], under root: Entity) {
        // Return existing contact points to pool
        for entity in contactPointEntities {
            entity.isEnabled = false
            contactPointPool.append(entity)
        }
        contactPointEntities.removeAll()

        // Show contact points for enter events only (to avoid clutter)
        let enterEvents = events.filter { $0.phase == .enter }

        for event in enterEvents.prefix(20) { // Limit to prevent performance issues
            let entity = contactPointPool.popLast() ?? createContactPoint(under: root)
            entity.isEnabled = true
            entity.position = SIMD3<Float>(event.contactPoint.x, event.contactPoint.y, event.contactPoint.z)
            contactPointEntities.append(entity)
        }
    }

    private func createContactPoint(under root: Entity) -> Entity {
        let mesh = MeshResource.generateSphere(radius: 0.05)
        let entity = ModelEntity(mesh: mesh, materials: [yellowMaterial])
        entity.name = "PhysicsDebug.Contact"
        root.addChild(entity)
        return entity
    }

    // MARK: - Cleanup

    private func cleanupRemovedEntities(activeIDs: Set<EntityID>) {
        let removedFromBounds = boundingBoxEntities.keys.filter { !activeIDs.contains($0) }
        for id in removedFromBounds {
            boundingBoxEntities.removeValue(forKey: id)?.removeFromParent()
        }

        let removedFromVelocity = velocityArrowEntities.keys.filter { !activeIDs.contains($0) }
        for id in removedFromVelocity {
            velocityArrowEntities.removeValue(forKey: id)?.removeFromParent()
        }

        let removedFromGround = groundIndicatorEntities.keys.filter { !activeIDs.contains($0) }
        for id in removedFromGround {
            groundIndicatorEntities.removeValue(forKey: id)?.removeFromParent()
        }
    }

    // MARK: - Helpers

    private func isEntityColliding(_ entityID: EntityID, in pairs: Set<WorldState.CollisionPair>) -> Bool {
        pairs.contains { $0.entityA == entityID || $0.entityB == entityID }
    }

    private struct EntityData {
        var transform: SimTransform = .identity
        var velocity: SimVec3 = .zero
        var collision: EntityState.Collision?
        var isGrounded: Bool = false
        var groundNormal: SimVec3?
    }

    private func decodeEntityData(from state: WorldSnapshot.EntityState) -> EntityData {
        var data = EntityData()

        for component in state.components {
            switch component.identifier.rawValue {
            case "entity.transform":
                if let payload = try? JSONDecoder().decode(TransformPayload.self, from: Data(component.payload.bytes)) {
                    data.transform = payload.transform
                }
            case "entity.motion":
                if let payload = try? JSONDecoder().decode(MotionPayload.self, from: Data(component.payload.bytes)) {
                    data.velocity = payload.kinematics.linearVelocity
                    data.isGrounded = payload.kinematics.isGrounded
                    data.groundNormal = payload.kinematics.groundNormal
                }
            case "entity.collision":
                if let payload = try? JSONDecoder().decode(CollisionPayload.self, from: Data(component.payload.bytes)) {
                    data.collision = payload.collision
                }
            default:
                continue
            }
        }

        return data
    }

    private struct TransformPayload: Decodable {
        var transform: SimTransform
    }

    private struct MotionPayload: Decodable {
        var kinematics: EntityState.Kinematics
    }

    private struct CollisionPayload: Decodable {
        var collision: EntityState.Collision
    }
}

private extension SimVec3 {
    var length: Float { sqrt(x * x + y * y + z * z) }
    var normalized: SimVec3 {
        let l = length
        guard l > 0 else { return SimVec3(x: 0, y: 0, z: 1) }
        return SimVec3(x: x / l, y: y / l, z: z / l)
    }
}
#endif
