#if canImport(RealityKit)
import Foundation
import RealityKit
import NumenCore
import NumenRuntime

@MainActor
public protocol RealityKitEntityProviding: Sendable {
    func makeEntity(for state: WorldSnapshot.EntityState, reusing candidate: Entity?) -> Entity

    /// Allows providers to refresh materials, labels, or other visual state
    /// whenever a snapshot upsert occurs.
    func updateEntity(_ entity: Entity, for state: WorldSnapshot.EntityState)
}

public extension RealityKitEntityProviding {
    func updateEntity(_ entity: Entity, for state: WorldSnapshot.EntityState) {}
}

@MainActor
public struct DefaultRealityKitEntityProvider: RealityKitEntityProviding {
    public init() {}

    public func makeEntity(for state: WorldSnapshot.EntityState, reusing candidate: Entity?) -> Entity {
        let mesh = MeshResource.generateBox(size: 0.1)

        let baseColor = PlatformColor(red: 0.83, green: 0.2, blue: 0.83, alpha: 1.0)
        let material: RealityKit.Material
        if #available(macOS 12.0, iOS 15.0, tvOS 15.0, watchOS 8.0, visionOS 1.0, *) {
            material = SimpleMaterial(color: baseColor, roughness: 0.35, isMetallic: false)
        } else {
            material = SimpleMaterial(color: baseColor, isMetallic: false)
        }

        let entity: ModelEntity
        if let reusable = candidate as? ModelEntity {
            entity = reusable
            entity.model = ModelComponent(mesh: mesh, materials: [material])
        } else {
            entity = ModelEntity(mesh: mesh, materials: [material])
        }

        entity.name = "entity-\(state.entity.rawValue)"
        entity.transform.rotation = simd_quatf(angle: .pi / 8, axis: SIMD3<Float>(0, 1, 0))
        return entity
    }
}

@MainActor
final class RealityKitSceneManager: SceneManaging {
    private let sceneProvider: () -> Scene?
    private var rootAnchor: AnchorEntity?
    private var registry = RealityKitIDRegistry()
    private var reusableEntities: [Entity] = []
    private var lifecycle = EntityLifecycleTracker()
    private var autoCreatedRoot: Bool = false
    private var allowsAutomaticRootCreation: Bool = false
    private var configuration: RealityKitHookConfiguration = RealityKitHookConfiguration()
    private let entityProvider: RealityKitEntityProviding
    private let visualSystem: VisualEffectSystem

    /// Cached decoder to avoid allocating new JSONDecoder every frame
    private let jsonDecoder = JSONDecoder()

    init(
        sceneProvider: @escaping () -> Scene?,
        initialAnchor: AnchorEntity? = nil,
        entityProvider: RealityKitEntityProviding = DefaultRealityKitEntityProvider(),
        visualSystem: VisualEffectSystem = VisualEffectSystem()
    ) {
        self.sceneProvider = sceneProvider
        self.rootAnchor = initialAnchor
        self.entityProvider = entityProvider
        self.visualSystem = visualSystem
    }

    func updateConfiguration(_ configuration: RealityKitHookConfiguration) {
        self.configuration = configuration
    }

    func prepareScene(automaticallyCreatesDefaultScene: Bool) {
        allowsAutomaticRootCreation = automaticallyCreatesDefaultScene
        _ = resolveRootAnchor(allowCreate: allowsAutomaticRootCreation || rootAnchor != nil)
    }

    func apply(frame: RendererFrame) {
        // Use buildInterpolatedSnapshot() which lazily encodes from entities if needed
        let snapshot = frame.buildInterpolatedSnapshot() ?? frame.snapshot
        let shouldCreate = allowsAutomaticRootCreation && (autoCreatedRoot || snapshot.entities.isEmpty == false)
        guard let anchor = resolveRootAnchor(allowCreate: shouldCreate || rootAnchor != nil) else { return }

        let explicitRemovals = Set(frame.delta?.entityChanges.compactMap { change in
            change.operation == .remove ? change.entity : nil
        } ?? [])

        let lifecycleChanges = lifecycle.reconcile(
            snapshot: snapshot,
            explicitRemovals: explicitRemovals,
            graceTicks: configuration.despawnGraceTicks
        )

        despawnEntities(withIDs: lifecycleChanges.despawned)

        for entityState in lifecycleChanges.upserts {
            let entity = upsertEntity(for: entityState, under: anchor)
            // Use pre-decoded transforms from interpolation buffer when available to avoid JSON decoding
            let simTransform = frame.interpolatedTransforms?[entityState.entity] ?? transform(for: entityState)
            entity.transform = simTransform.realityKitTransform()
            visualSystem.applyVisuals(
                for: entityState,
                on: entity,
                frame: frame,
                configuration: configuration.visuals
            )
        }
    }

    func reset() {
        for (_, entity) in registry.activeMappings() {
            entity.removeFromParent()
            reusableEntities.append(entity)
        }
        lifecycle.reset()

        if autoCreatedRoot, let anchor = rootAnchor {
            anchor.removeFromParent()
        }

        rootAnchor = nil
        autoCreatedRoot = false
        allowsAutomaticRootCreation = false
        registry = RealityKitIDRegistry()
    }

    private func resolveRootAnchor(allowCreate: Bool) -> AnchorEntity? {
        if let anchor = rootAnchor {
            if anchor.scene == nil, let scene = sceneProvider() {
                scene.addAnchor(anchor)
            }
            return anchor
        }

        guard let scene = sceneProvider() else {
            return nil
        }

        if let existing = scene.anchors.compactMap({ $0 as? AnchorEntity }).first {
            rootAnchor = existing
            autoCreatedRoot = false
            return existing
        }

        guard allowCreate else { return nil }

        let anchor = AnchorEntity(world: .zero)
        anchor.name = "Numen.Root"
        scene.addAnchor(anchor)
        rootAnchor = anchor
        autoCreatedRoot = true
        return anchor
    }
    
    func installRootAnchor(_ anchor: AnchorEntity) {
        rootAnchor = anchor
        autoCreatedRoot = false
    }

    private func despawnEntities(withIDs ids: [EntityID]) {
        for id in ids {
            guard let entity = registry.remove(id: id) else { continue }
            entity.removeFromParent()
            reusableEntities.append(entity)
        }
    }

    private func upsertEntity(for state: WorldSnapshot.EntityState, under anchor: AnchorEntity) -> Entity {
        if let existing = registry.entity(for: state.entity) {
            if existing.parent == nil {
                anchor.addChild(existing)
            }
            entityProvider.updateEntity(existing, for: state)
            return existing
        }

        return spawnEntity(for: state, under: anchor)
    }

    private func spawnEntity(for state: WorldSnapshot.EntityState, under anchor: AnchorEntity) -> Entity {
        let candidate = reusableEntities.popLast()
        let entity = entityProvider.makeEntity(for: state, reusing: candidate)
        if let candidate, candidate !== entity {
            reusableEntities.append(candidate)
        }
        entity.name = "entity-\(state.entity.rawValue)"
        anchor.addChild(entity)
        registry.register(entity, for: state.entity)
        entityProvider.updateEntity(entity, for: state)
        return entity
    }

    private func transform(for entity: WorldSnapshot.EntityState) -> SimTransform {
        for component in entity.components where component.identifier.rawValue == transformComponentID {
            let data = Data(component.payload.bytes)
            if let decoded = try? jsonDecoder.decode(TransformPayload.self, from: data) {
                return decoded.transform
            }
        }
        return .identity
    }

    private let transformComponentID = "entity.transform"

    private struct TransformPayload: Decodable {
        var transform: SimTransform
    }
}

@MainActor
public extension NumenRKRenderer {
    /// Attaches the renderer to an existing `ARView` and installs a default root
    /// anchor when the engine reports the renderer is ready.
    func attach(to arView: ARView, entityProvider: RealityKitEntityProviding = DefaultRealityKitEntityProvider()) {
        let manager = RealityKitSceneManager(
            sceneProvider: { [weak arView] in
                arView?.scene
            },
            entityProvider: entityProvider
        )
        attachSceneManager(manager)
    }

    /// Opens the renderer against a raw RealityKit scene. Use this for
    /// visionOS `RealityView` setups by passing the view's `scene`.
    func attach(to scene: Scene, entityProvider: RealityKitEntityProviding = DefaultRealityKitEntityProvider()) {
        let manager = RealityKitSceneManager(
            sceneProvider: { [weak scene] in
                scene
            },
            entityProvider: entityProvider
        )
        attachSceneManager(manager)
    }

    /// Installs a caller-provided anchor so apps that manage their own scene graph
    /// can still use the renderer when automatic root creation is disabled.
    func attach(to anchor: AnchorEntity, entityProvider: RealityKitEntityProviding = DefaultRealityKitEntityProvider()) {
        let manager = RealityKitSceneManager(
            sceneProvider: { [weak anchor] in
                anchor?.scene
            },
            initialAnchor: anchor,
            entityProvider: entityProvider
        )
        manager.installRootAnchor(anchor)
        attachSceneManager(manager)
    }

    /// Detaches from the current RealityKit view/scene and clears any entities
    /// the renderer created.
    func detachFromScene() {
        detachScene()
    }
}
#endif
