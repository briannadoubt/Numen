#if canImport(RealityKit)
import Foundation
import RealityKit
import NumenCore
import NumenRuntime
import NumenSimulation

/// Debug statistics collected during rendering.
public struct PhysicsDebugStats: Sendable {
    public var entityCount: Int = 0
    public var collisionPairCount: Int = 0
    public var groundedEntityCount: Int = 0
    public var contactEventCount: Int = 0
    public var staticSolidCount: Int = 0
}

/// Contact point with age tracking for fade-out.
private struct TrackedContactPoint {
    var entity: Entity
    var normalEntity: Entity
    var age: Int  // Ticks since created
    static let maxAge = 30  // Fade out over ~0.5 seconds at 60fps
}

/// Renders physics debug visuals: collision bounds, velocity vectors, contact points, and ground state.
@MainActor
public final class PhysicsDebugRenderer {
    private var boundingBoxEntities: [EntityID: Entity] = [:]
    private var velocityArrowEntities: [EntityID: Entity] = [:]
    private var groundIndicatorEntities: [EntityID: Entity] = [:]
    private var platformConnectionEntities: [EntityID: Entity] = [:]
    private var staticSolidEntities: [Int: Entity] = [:]  // Keyed by index
    private var trackedContactPoints: [TrackedContactPoint] = []
    private var contactPointPool: [(sphere: Entity, normal: Entity)] = []
    private weak var rootAnchor: Entity?

    /// Latest debug statistics from the last update.
    public private(set) var stats = PhysicsDebugStats()

    private let greenMaterial: RealityKit.Material
    private let yellowMaterial: RealityKit.Material
    private let redMaterial: RealityKit.Material
    private let blueMaterial: RealityKit.Material
    private let orangeMaterial: RealityKit.Material
    private let cyanMaterial: RealityKit.Material
    private let whiteMaterial: RealityKit.Material
    private let purpleMaterial: RealityKit.Material

    /// Cached decoder to avoid allocating new JSONDecoder every frame
    private let jsonDecoder = JSONDecoder()

    public init() {
        if #available(iOS 15.0, macOS 12.0, visionOS 1.0, *) {
            greenMaterial = UnlitMaterial(color: PlatformColor(red: 0.2, green: 0.8, blue: 0.2, alpha: 0.6))
            yellowMaterial = UnlitMaterial(color: PlatformColor(red: 0.9, green: 0.9, blue: 0.1, alpha: 0.7))
            redMaterial = UnlitMaterial(color: PlatformColor(red: 0.9, green: 0.2, blue: 0.2, alpha: 0.7))
            blueMaterial = UnlitMaterial(color: PlatformColor(red: 0.2, green: 0.5, blue: 0.9, alpha: 0.8))
            orangeMaterial = UnlitMaterial(color: PlatformColor(red: 0.9, green: 0.5, blue: 0.1, alpha: 0.8))
            cyanMaterial = UnlitMaterial(color: PlatformColor(red: 0.1, green: 0.8, blue: 0.8, alpha: 0.8))
            whiteMaterial = UnlitMaterial(color: PlatformColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.9))
            purpleMaterial = UnlitMaterial(color: PlatformColor(red: 0.6, green: 0.2, blue: 0.8, alpha: 0.6))
        } else {
            greenMaterial = SimpleMaterial(color: PlatformColor(red: 0.2, green: 0.8, blue: 0.2, alpha: 0.6), isMetallic: false)
            yellowMaterial = SimpleMaterial(color: PlatformColor(red: 0.9, green: 0.9, blue: 0.1, alpha: 0.7), isMetallic: false)
            redMaterial = SimpleMaterial(color: PlatformColor(red: 0.9, green: 0.2, blue: 0.2, alpha: 0.7), isMetallic: false)
            blueMaterial = SimpleMaterial(color: PlatformColor(red: 0.2, green: 0.5, blue: 0.9, alpha: 0.8), isMetallic: false)
            orangeMaterial = SimpleMaterial(color: PlatformColor(red: 0.9, green: 0.5, blue: 0.1, alpha: 0.8), isMetallic: false)
            cyanMaterial = SimpleMaterial(color: PlatformColor(red: 0.1, green: 0.8, blue: 0.8, alpha: 0.8), isMetallic: false)
            whiteMaterial = SimpleMaterial(color: PlatformColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.9), isMetallic: false)
            purpleMaterial = SimpleMaterial(color: PlatformColor(red: 0.6, green: 0.2, blue: 0.8, alpha: 0.6), isMetallic: false)
        }
    }

    /// Call this once when attaching to a scene to establish the debug root.
    public func attach(to anchor: Entity) {
        rootAnchor = anchor
    }

    /// Updates all physics debug visuals based on the current frame.
    /// - Parameters:
    ///   - frame: The current render frame with snapshot data.
    ///   - collisionPairs: Active collision pairs for coloring collision bounds.
    ///   - collisionEvents: Collision events for contact point visualization.
    ///   - staticSolids: Optional static solid bounds to visualize.
    public func update(
        frame: RendererFrame,
        collisionPairs: Set<WorldState.CollisionPair>,
        collisionEvents: [WorldState.CollisionEvent],
        staticSolids: [StaticSolid] = []
    ) {
        guard let root = rootAnchor else { return }

        let snapshot = frame.interpolatedSnapshot ?? frame.snapshot
        var activeEntityIDs = Set<EntityID>()
        var groundedCount = 0

        // Build lookup for entity positions (for platform connections)
        var entityPositions: [EntityID: SimVec3] = [:]

        // Update bounding boxes and velocity arrows for each entity
        for entityState in snapshot.entities {
            activeEntityIDs.insert(entityState.entity)

            let entityData = decodeEntityData(from: entityState)
            let isColliding = isEntityColliding(entityState.entity, in: collisionPairs)
            let isTrigger = entityData.collision?.isTrigger ?? false

            entityPositions[entityState.entity] = entityData.transform.position

            if entityData.isGrounded {
                groundedCount += 1
            }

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

            // Platform connection line when standing on another entity
            updatePlatformConnection(
                for: entityState.entity,
                transform: entityData.transform,
                groundEntityID: entityData.groundEntityID,
                entityPositions: entityPositions,
                under: root
            )
        }

        // Show contact points from collision events
        updateContactPoints(from: collisionEvents, under: root)

        // Show static solid bounds
        updateStaticSolids(staticSolids, under: root)

        // Clean up entities that no longer exist
        cleanupRemovedEntities(activeIDs: activeEntityIDs)

        // Update stats
        stats.entityCount = snapshot.entities.count
        stats.collisionPairCount = collisionPairs.count
        stats.groundedEntityCount = groundedCount
        stats.contactEventCount = collisionEvents.count
        stats.staticSolidCount = staticSolids.count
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
        for (_, entity) in platformConnectionEntities {
            entity.removeFromParent()
        }
        for (_, entity) in staticSolidEntities {
            entity.removeFromParent()
        }
        for tracked in trackedContactPoints {
            tracked.entity.removeFromParent()
            tracked.normalEntity.removeFromParent()
            contactPointPool.append((sphere: tracked.entity, normal: tracked.normalEntity))
        }
        boundingBoxEntities.removeAll()
        velocityArrowEntities.removeAll()
        groundIndicatorEntities.removeAll()
        platformConnectionEntities.removeAll()
        staticSolidEntities.removeAll()
        trackedContactPoints.removeAll()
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

    // MARK: - Platform Connection

    private func updatePlatformConnection(
        for entityID: EntityID,
        transform: SimTransform,
        groundEntityID: EntityID?,
        entityPositions: [EntityID: SimVec3],
        under root: Entity
    ) {
        guard let platformID = groundEntityID,
              let platformPosition = entityPositions[platformID] else {
            // Not standing on a dynamic entity - hide connection
            if let existing = platformConnectionEntities[entityID] {
                existing.isEnabled = false
            }
            return
        }

        let entity = platformConnectionEntities[entityID] ?? createPlatformConnection(for: entityID, under: root)
        platformConnectionEntities[entityID] = entity
        entity.isEnabled = true

        // Position at midpoint between entity and platform
        let startPos = transform.position
        let midpoint = SimVec3(
            x: (startPos.x + platformPosition.x) / 2,
            y: (startPos.y + platformPosition.y) / 2,
            z: (startPos.z + platformPosition.z) / 2
        )
        entity.position = SIMD3<Float>(midpoint.x, midpoint.y, midpoint.z)

        // Calculate distance and orient
        let dx = platformPosition.x - startPos.x
        let dy = platformPosition.y - startPos.y
        let dz = platformPosition.z - startPos.z
        let distance = sqrt(dx * dx + dy * dy + dz * dz)

        // Scale to match distance
        entity.scale = SIMD3<Float>(0.02, 0.02, distance)

        // Rotate to point from entity to platform
        let direction = SIMD3<Float>(dx, dy, dz)
        let forward = SIMD3<Float>(0, 0, 1)
        if distance > 0.001 {
            let normalizedDir = direction / distance
            entity.orientation = simd_quatf(from: forward, to: normalizedDir)
        }
    }

    private func createPlatformConnection(for entityID: EntityID, under root: Entity) -> Entity {
        let mesh = MeshResource.generateBox(size: 1.0)
        let entity = ModelEntity(mesh: mesh, materials: [purpleMaterial])
        entity.name = "PhysicsDebug.Platform.\(entityID.rawValue)"
        root.addChild(entity)
        return entity
    }

    // MARK: - Static Solids

    private func updateStaticSolids(_ solids: [StaticSolid], under root: Entity) {
        // Update or create entities for each solid
        for (index, solid) in solids.enumerated() {
            let entity = staticSolidEntities[index] ?? createStaticSolidBox(index: index, under: root)
            staticSolidEntities[index] = entity
            entity.isEnabled = true

            // Position at bounds center
            let center = solid.bounds.center
            entity.position = SIMD3<Float>(center.x, center.y, center.z)

            // Scale to match bounds size
            let size = solid.bounds.size
            entity.scale = SIMD3<Float>(size.x, size.y, size.z)
        }

        // Hide excess entities
        for index in solids.count..<staticSolidEntities.count {
            staticSolidEntities[index]?.isEnabled = false
        }
    }

    private func createStaticSolidBox(index: Int, under root: Entity) -> Entity {
        let mesh = MeshResource.generateBox(size: 1.0)
        let entity = ModelEntity(mesh: mesh, materials: [purpleMaterial])
        entity.name = "PhysicsDebug.Static.\(index)"
        root.addChild(entity)
        return entity
    }

    // MARK: - Contact Points

    private func updateContactPoints(from events: [WorldState.CollisionEvent], under root: Entity) {
        // Age existing contact points and remove old ones
        trackedContactPoints = trackedContactPoints.compactMap { tracked in
            var updated = tracked
            updated.age += 1

            if updated.age >= TrackedContactPoint.maxAge {
                // Return to pool
                updated.entity.isEnabled = false
                updated.normalEntity.isEnabled = false
                contactPointPool.append((sphere: updated.entity, normal: updated.normalEntity))
                return nil
            }

            // Apply fade-out based on age
            let alpha = 1.0 - Float(updated.age) / Float(TrackedContactPoint.maxAge)
            updated.entity.scale = SIMD3<Float>(repeating: alpha)
            updated.normalEntity.scale = SIMD3<Float>(0.01, 0.01, 0.15 * alpha)

            return updated
        }

        // Show contact points for enter events only (to avoid clutter)
        let enterEvents = events.filter { $0.phase == .enter }

        for event in enterEvents.prefix(20) { // Limit to prevent performance issues
            let pooled = contactPointPool.popLast()
            let sphereEntity: Entity
            let normalEntity: Entity

            if let (sphere, normal) = pooled {
                sphereEntity = sphere
                normalEntity = normal
            } else {
                let (sphere, normal) = createContactPoint(under: root)
                sphereEntity = sphere
                normalEntity = normal
            }

            sphereEntity.isEnabled = true
            normalEntity.isEnabled = true
            sphereEntity.position = SIMD3<Float>(event.contactPoint.x, event.contactPoint.y, event.contactPoint.z)
            sphereEntity.scale = SIMD3<Float>(repeating: 1.0)

            // Position normal line at contact point, pointing in normal direction
            normalEntity.position = SIMD3<Float>(event.contactPoint.x, event.contactPoint.y, event.contactPoint.z)
            normalEntity.scale = SIMD3<Float>(0.01, 0.01, 0.15)

            // Rotate to align with contact normal
            let normal = event.contactNormal
            let forward = SIMD3<Float>(0, 0, 1)
            if normal.length > 0.001 {
                normalEntity.orientation = simd_quatf(from: forward, to: SIMD3<Float>(normal.x, normal.y, normal.z))
            }

            trackedContactPoints.append(TrackedContactPoint(
                entity: sphereEntity,
                normalEntity: normalEntity,
                age: 0
            ))
        }
    }

    private func createContactPoint(under root: Entity) -> (sphere: Entity, normal: Entity) {
        // Sphere for contact point
        let sphereMesh = MeshResource.generateSphere(radius: 0.05)
        let sphereEntity = ModelEntity(mesh: sphereMesh, materials: [yellowMaterial])
        sphereEntity.name = "PhysicsDebug.Contact"
        root.addChild(sphereEntity)

        // Cylinder for normal direction
        let normalMesh = MeshResource.generateBox(size: 1.0)
        let normalEntity = ModelEntity(mesh: normalMesh, materials: [whiteMaterial])
        normalEntity.name = "PhysicsDebug.ContactNormal"
        normalEntity.scale = SIMD3<Float>(0.01, 0.01, 0.15)
        root.addChild(normalEntity)

        return (sphere: sphereEntity, normal: normalEntity)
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

        let removedFromPlatform = platformConnectionEntities.keys.filter { !activeIDs.contains($0) }
        for id in removedFromPlatform {
            platformConnectionEntities.removeValue(forKey: id)?.removeFromParent()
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
        var groundEntityID: EntityID?
    }

    private func decodeEntityData(from state: WorldSnapshot.EntityState) -> EntityData {
        var data = EntityData()

        for component in state.components {
            switch component.identifier.rawValue {
            case "entity.transform":
                if let payload = try? jsonDecoder.decode(TransformPayload.self, from: Data(component.payload.bytes)) {
                    data.transform = payload.transform
                }
            case "entity.motion":
                if let payload = try? jsonDecoder.decode(MotionPayload.self, from: Data(component.payload.bytes)) {
                    data.velocity = payload.kinematics.linearVelocity
                    data.isGrounded = payload.kinematics.isGrounded
                    data.groundNormal = payload.kinematics.groundNormal
                    data.groundEntityID = payload.kinematics.groundEntityID
                }
            case "entity.collision":
                if let payload = try? jsonDecoder.decode(CollisionPayload.self, from: Data(component.payload.bytes)) {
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
