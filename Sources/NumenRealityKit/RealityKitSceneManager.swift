#if canImport(RealityKit)
import Foundation
import RealityKit
import NumenCore

@MainActor
final class RealityKitSceneManager: SceneManaging {
    private let sceneProvider: () -> Scene?
    private var rootAnchor: AnchorEntity?
    private var entities: [EntityID: Entity] = [:]
    private var autoCreatedRoot: Bool = false
    private var allowsAutomaticRootCreation: Bool = false

    init(sceneProvider: @escaping () -> Scene?, initialAnchor: AnchorEntity? = nil) {
        self.sceneProvider = sceneProvider
        self.rootAnchor = initialAnchor
    }

    func prepareScene(automaticallyCreatesDefaultScene: Bool) {
        allowsAutomaticRootCreation = automaticallyCreatesDefaultScene
        _ = resolveRootAnchor(allowCreate: allowsAutomaticRootCreation || rootAnchor != nil)
    }

    func apply(snapshot: WorldSnapshot) {
        let shouldCreate = allowsAutomaticRootCreation && (autoCreatedRoot || snapshot.entities.isEmpty == false)
        guard let anchor = resolveRootAnchor(allowCreate: shouldCreate || rootAnchor != nil) else { return }

        let activeIDs = Set(snapshot.entities.map { $0.entity })
        pruneEntities(notIn: activeIDs)

        for entityState in snapshot.entities {
            let entity = upsertEntity(for: entityState, under: anchor)
            entity.transform = transform(for: entityState).realityKitTransform()
        }
    }

    func reset() {
        for (_, entity) in entities {
            entity.removeFromParent()
        }
        entities.removeAll()

        if autoCreatedRoot, let anchor = rootAnchor {
            anchor.removeFromParent()
        }

        rootAnchor = nil
        autoCreatedRoot = false
        allowsAutomaticRootCreation = false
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

    private func pruneEntities(notIn activeIDs: Set<EntityID>) {
        for (id, entity) in entities where !activeIDs.contains(id) {
            entity.removeFromParent()
            entities.removeValue(forKey: id)
        }
    }

    private func upsertEntity(for state: WorldSnapshot.EntityState, under anchor: AnchorEntity) -> Entity {
        if let existing = entities[state.entity] {
            if existing.parent == nil {
                anchor.addChild(existing)
            }
            return existing
        }

        let defaultSize: Float = 0.1
        let entity = ModelEntity(mesh: .generateBox(size: defaultSize))
        entity.name = "entity-\(state.entity.rawValue)"
        entity.transform = transform(for: state).realityKitTransform()
        anchor.addChild(entity)
        entities[state.entity] = entity
        return entity
    }

    private func transform(for entity: WorldSnapshot.EntityState) -> SimTransform {
        for component in entity.components where component.identifier.rawValue == transformComponentID {
            let data = Data(component.payload.bytes)
            if let decoded = try? JSONDecoder().decode(TransformPayload.self, from: data) {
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
    func attach(to arView: ARView) {
        let manager = RealityKitSceneManager(sceneProvider: { [weak arView] in
            arView?.scene
        })
        attachSceneManager(manager)
    }

    /// Opens the renderer against a raw RealityKit scene. Use this for
    /// visionOS `RealityView` setups by passing the view's `scene`.
    func attach(to scene: Scene) {
        let manager = RealityKitSceneManager(sceneProvider: { [weak scene] in
            scene
        })
        attachSceneManager(manager)
    }

    /// Installs a caller-provided anchor so apps that manage their own scene graph
    /// can still use the renderer when automatic root creation is disabled.
    func attach(to anchor: AnchorEntity) {
        let manager = RealityKitSceneManager(
            sceneProvider: { [weak anchor] in
                anchor?.scene
            },
            initialAnchor: anchor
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
