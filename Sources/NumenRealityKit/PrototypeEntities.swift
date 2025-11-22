#if canImport(RealityKit)
import Foundation
import RealityKit
import NumenCore
import NumenRuntime
import NumenSimulation

#if canImport(UIKit)
import UIKit
typealias PlatformColor = UIColor
#elseif canImport(AppKit)
import AppKit
typealias PlatformColor = NSColor
#endif

/// Simple color wrapper that avoids leaking platform UI types into call sites.
public struct PrototypeColor: Sendable, Equatable {
    public var red: Float
    public var green: Float
    public var blue: Float
    public var alpha: Float

    public init(red: Float, green: Float, blue: Float, alpha: Float = 1.0) {
        self.red = PrototypeColor.clamp(red)
        self.green = PrototypeColor.clamp(green)
        self.blue = PrototypeColor.clamp(blue)
        self.alpha = PrototypeColor.clamp(alpha)
    }

    private static func clamp(_ value: Float) -> Float {
        max(0, min(1, value))
    }

    var platformColor: PlatformColor {
        PlatformColor(
            red: CGFloat(red),
            green: CGFloat(green),
            blue: CGFloat(blue),
            alpha: CGFloat(alpha)
        )
    }
}

/// Mesh presets used by the prototype entity provider.
public enum PrototypeMesh: Sendable, Equatable {
    case capsule(height: Float = 0.18, radius: Float = 0.055)
    case cube(edge: Float = 0.14)
    case sphere(radius: Float = 0.08)
    case placeholder(height: Float = 0.16)

    @MainActor
    func meshResource() -> MeshResource {
        switch self {
        case let .capsule(height, radius):
            let extents = SIMD3<Float>(radius * 2, height, radius * 2)
            return MeshResource.generateBox(size: extents)
        case let .cube(edge):
            return MeshResource.generateBox(size: edge)
        case let .sphere(radius):
            return MeshResource.generateSphere(radius: radius)
        case let .placeholder(height):
            let size = SIMD3<Float>(height * 0.2, height * 0.8, height * 0.2)
            return MeshResource.generateBox(size: size)
        }
    }
}

/// Label appearance for prototype entities. The text is billboarded toward the camera by default so
/// debugging overlays remain readable while orbiting the scene.
public struct PrototypeLabelStyle: Sendable, Equatable {
    public var color: PrototypeColor
    public var heightOffset: Float
    public var fontSize: Float
    public var facesCamera: Bool

    public init(
        color: PrototypeColor = PrototypeColor(red: 1, green: 1, blue: 1),
        heightOffset: Float = 0.16,
        fontSize: Float = 0.065,
        facesCamera: Bool = true
    ) {
        self.color = color
        self.heightOffset = heightOffset
        self.fontSize = fontSize
        self.facesCamera = facesCamera
    }
}

/// Describes a prototype prefab plus optional label styling.
public struct PrototypeStyle: Sendable, Equatable {
    public var mesh: PrototypeMesh
    public var color: PrototypeColor
    public var label: PrototypeLabelStyle?

    public init(mesh: PrototypeMesh, color: PrototypeColor, label: PrototypeLabelStyle? = PrototypeLabelStyle()) {
        self.mesh = mesh
        self.color = color
        self.label = label
    }

    public static let player = PrototypeStyle(
        mesh: .capsule(),
        color: PrototypeColor(red: 0.24, green: 0.78, blue: 0.96)
    )

    public static let npc = PrototypeStyle(
        mesh: .cube(edge: 0.12),
        color: PrototypeColor(red: 0.95, green: 0.62, blue: 0.28)
    )

    public static let neutral = PrototypeStyle(
        mesh: .sphere(radius: 0.08),
        color: PrototypeColor(red: 0.68, green: 0.72, blue: 0.78)
    )
}

/// Snapshot + decoded simulation data exposed to label/appearance selectors.
public struct PrototypeEntityContext: Sendable {
    public var snapshot: WorldSnapshot.EntityState
    public var simulation: NumenSimulation.EntityState
}

/// Style selector used by the renderer to decide which prefab/label to spawn.
public struct PrototypePalette: Sendable {
    public var player: PrototypeStyle
    public var npc: PrototypeStyle
    public var neutral: PrototypeStyle
    public var labelStrategy: (@Sendable (PrototypeEntityContext) -> String?)?

    public init(
        player: PrototypeStyle = .player,
        npc: PrototypeStyle = .npc,
        neutral: PrototypeStyle = .neutral,
        labelStrategy: (@Sendable (PrototypeEntityContext) -> String?)? = PrototypePalette.defaultLabel
    ) {
        self.player = player
        self.npc = npc
        self.neutral = neutral
        self.labelStrategy = labelStrategy
    }

    public static let `default` = PrototypePalette()

    public static let defaultLabel: @Sendable (PrototypeEntityContext) -> String? = { context in
        if let player = context.simulation.controllingPlayer, player.isValid {
            return "Player \(player.rawValue)"
        }
        if context.simulation.flags.contains(.isPlayerControlled) {
            return "Player"
        }
        return "NPC \(context.snapshot.entity.rawValue)"
    }

    func style(for context: PrototypeEntityContext) -> PrototypeStyle {
        if context.simulation.controllingPlayer != nil || context.simulation.flags.contains(.isPlayerControlled) {
            return player
        }
        if context.simulation.flags.contains(.isDynamic) || context.simulation.flags.contains(.isVisible) {
            return npc
        }
        return neutral
    }
}

/// Provides capsule/cube placeholder prefabs with configurable palette + labels.
public struct PrototypeEntityProvider: RealityKitEntityProviding {
    private let palette: PrototypePalette
    private let decoder: JSONDecoder

    public init(palette: PrototypePalette = .default, decoder: JSONDecoder = NumenCodec.JSON.decoder()) {
        self.palette = palette
        self.decoder = decoder
    }

    public func makeEntity(for state: WorldSnapshot.EntityState, reusing candidate: Entity?) -> Entity {
        let entity = candidate ?? Entity()
        configure(entity, for: state)
        return entity
    }

    public func updateEntity(_ entity: Entity, for state: WorldSnapshot.EntityState) {
        configure(entity, for: state)
    }

    private func configure(_ entity: Entity, for state: WorldSnapshot.EntityState) {
        let simState = NumenSimulation.EntityState(snapshotEntity: state, decoder: decoder)
        let context = PrototypeEntityContext(snapshot: state, simulation: simState)
        let style = palette.style(for: context)
        let labelText = palette.labelStrategy?(context)

        entity.name = "entity-\(state.entity.rawValue)"
        entity.transform = .identity
        entity.components.remove(ModelComponent.self)

        let body = bodyEntity(for: entity)
        apply(style: style, to: body)
        updateLabel(on: entity, text: labelText, style: style.label)
    }

    private func bodyEntity(for entity: Entity) -> ModelEntity {
        if let existing = entity.findEntity(named: Names.body) as? ModelEntity {
            return existing
        }

        let model = ModelEntity()
        model.name = Names.body
        entity.addChild(model)
        return model
    }

    private func apply(style: PrototypeStyle, to entity: ModelEntity) {
        let mesh = style.mesh.meshResource()
        let material: RealityKit.Material
        if #available(iOS 15.0, macOS 12.0, visionOS 1.0, *) {
            material = UnlitMaterial(color: style.color.platformColor)
        } else {
            material = SimpleMaterial(color: style.color.platformColor, isMetallic: false)
        }
        entity.model = ModelComponent(mesh: mesh, materials: [material])
        entity.transform = .identity
    }

    private func updateLabel(on entity: Entity, text: String?, style: PrototypeLabelStyle?) {
        guard let style, let text, text.isEmpty == false else {
            removeExistingLabel(from: entity)
            return
        }

        let labelEntity = (entity.findEntity(named: Names.label) as? ModelEntity) ?? ModelEntity()
        labelEntity.name = Names.label
        labelEntity.position = SIMD3<Float>(0, style.heightOffset, 0)
        if style.facesCamera {
            labelEntity.components.set(BillboardComponent())
        } else {
            labelEntity.components.remove(BillboardComponent.self)
        }

        let material: RealityKit.Material
        if #available(iOS 15.0, macOS 12.0, visionOS 1.0, *) {
            material = UnlitMaterial(color: style.color.platformColor)
        } else {
            material = SimpleMaterial(color: style.color.platformColor, isMetallic: false)
        }

        let labelMesh: MeshResource
#if os(tvOS)
        labelMesh = MeshResource.generatePlane(width: 0.1, depth: 0.02)
#else
        labelMesh = MeshResource.generateText(
            text,
            extrusionDepth: 0.001,
            font: .systemFont(ofSize: CGFloat(style.fontSize)),
            containerFrame: .zero,
            alignment: .center,
            lineBreakMode: .byWordWrapping
        )
#endif
        labelEntity.model = ModelComponent(mesh: labelMesh, materials: [material])

        if labelEntity.parent == nil {
            entity.addChild(labelEntity)
        }
    }

    private func removeExistingLabel(from entity: Entity) {
        guard let label = entity.findEntity(named: Names.label) else { return }
        label.removeFromParent()
    }
}

public extension NumenRKRenderer {
    func attachPrototypes(to arView: ARView, palette: PrototypePalette = .default) {
        attach(to: arView, entityProvider: PrototypeEntityProvider(palette: palette))
    }

    func attachPrototypes(to scene: Scene, palette: PrototypePalette = .default) {
        attach(to: scene, entityProvider: PrototypeEntityProvider(palette: palette))
    }

    func attachPrototypes(to anchor: AnchorEntity, palette: PrototypePalette = .default) {
        attach(to: anchor, entityProvider: PrototypeEntityProvider(palette: palette))
    }
}

/// Minimal scene utility that spawns two prototype entities for inspection while the real gameplay
/// art arrives. Consumers can pipe the generated frame straight into `NumenRKRenderer.receive(frame:)`
/// to validate the renderer wiring without spinning up the full runtime.
public enum PrototypeSceneDemo {
    public static func sampleSnapshot() -> WorldSnapshot {
        let player = NumenSimulation.EntityState(
            id: 1,
            transform: SimTransform(position: SimVec3(x: -0.2, y: 0, z: 0)),
            flags: [.isPlayerControlled],
            controllingPlayer: 7
        )

        let npc = NumenSimulation.EntityState(
            id: 2,
            transform: SimTransform(position: SimVec3(x: 0.25, y: 0, z: -0.1)),
            flags: [.isVisible]
        )

        return WorldSnapshot(
            tick: Tick(rawValue: 1),
            timestamp: .seconds(0),
            entities: [
                WorldSnapshot.EntityState(entity: player.id, components: player.makeSnapshotComponents()),
                WorldSnapshot.EntityState(entity: npc.id, components: npc.makeSnapshotComponents())
            ]
        )
    }

    public static func sampleFrame(reason: SnapshotDeltaGenerator.TriggerReason = .manual("prototype-demo")) -> RendererFrame {
        let snapshot = sampleSnapshot()
        let metrics = SnapshotDeltaGenerator.SnapshotMetrics(snapshot: snapshot)
        return RendererFrame(
            snapshot: snapshot,
            delta: nil,
            reason: reason,
            metrics: metrics,
            deltaMetrics: nil,
            predictionWindow: nil,
            provenance: .authoritative
        )
    }
}

private enum Names {
    static let body = "Numen.Prototype.body"
    static let label = "Numen.Prototype.label"
}
#endif
