#if canImport(RealityKit)
import Foundation
import RealityKit
import NumenCore
import NumenRuntime
import NumenSimulation

#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// Namespaced component identifiers used to carry purely visual metadata through snapshots/deltas.
enum VisualComponentIdentifier {
    static let selection: ComponentIdentifier = "visual.selection"
    static let hitFlash: ComponentIdentifier = "visual.hitFlash"
    static let trajectory: ComponentIdentifier = "visual.trajectory"
    static let debug: ComponentIdentifier = "visual.debug"
}

/// Lightweight color wrapper that keeps platform UI types out of snapshot payloads.
struct VisualColor: Sendable, Codable, Equatable {
    var red: Float
    var green: Float
    var blue: Float
    var alpha: Float

    init(red: Float, green: Float, blue: Float, alpha: Float = 1.0) {
        self.red = Self.clamp(red)
        self.green = Self.clamp(green)
        self.blue = Self.clamp(blue)
        self.alpha = Self.clamp(alpha)
    }

    private static func clamp(_ value: Float) -> Float { max(0, min(1, value)) }

    func platformColor() -> PlatformColor {
        PlatformColor(
            red: CGFloat(red),
            green: CGFloat(green),
            blue: CGFloat(blue),
            alpha: CGFloat(alpha)
        )
    }
}

struct SelectionVisual: Sendable, Codable, Equatable {
    var isSelected: Bool
    var color: VisualColor?
    var thickness: Float?

    init(isSelected: Bool = true, color: VisualColor? = nil, thickness: Float? = nil) {
        self.isSelected = isSelected
        self.color = color
        self.thickness = thickness
    }
}

struct HitFlashVisual: Sendable, Codable, Equatable {
    var intensity: Float
    var color: VisualColor?
    var remainingTicks: UInt16?

    init(intensity: Float = 1.0, color: VisualColor? = nil, remainingTicks: UInt16? = nil) {
        self.intensity = max(0, intensity)
        self.color = color
        self.remainingTicks = remainingTicks
    }
}

struct TrajectoryVisual: Sendable, Codable, Equatable {
    var direction: SimVec3
    var length: Float?
    var color: VisualColor?
    var lineWidth: Float?

    init(direction: SimVec3, length: Float? = nil, color: VisualColor? = nil, lineWidth: Float? = nil) {
        self.direction = direction
        self.length = length
        self.color = color
        self.lineWidth = lineWidth
    }
}

struct DebugOverlayVisual: Sendable, Codable, Equatable {
    var command: String?
    var note: String?

    init(command: String? = nil, note: String? = nil) {
        self.command = command
        self.note = note
    }
}

struct VisualMetadata: Sendable, Equatable {
    var selection: SelectionVisual?
    var hitFlash: HitFlashVisual?
    var trajectory: TrajectoryVisual?
    var debug: DebugOverlayVisual?
}

/// Decodes renderer-facing visual metadata from snapshot component payloads.
struct VisualMetadataDecoder {
    private let decoder: JSONDecoder

    init(decoder: JSONDecoder = NumenCodec.JSON.decoder()) {
        self.decoder = decoder
    }

    func decode(from state: WorldSnapshot.EntityState) -> VisualMetadata {
        var metadata = VisualMetadata()
        for component in state.components {
            switch component.identifier {
            case VisualComponentIdentifier.selection:
                metadata.selection = decode(SelectionVisual.self, from: component.payload)
            case VisualComponentIdentifier.hitFlash:
                metadata.hitFlash = decode(HitFlashVisual.self, from: component.payload)
            case VisualComponentIdentifier.trajectory:
                metadata.trajectory = decode(TrajectoryVisual.self, from: component.payload)
            case VisualComponentIdentifier.debug:
                metadata.debug = decode(DebugOverlayVisual.self, from: component.payload)
            default:
                continue
            }
        }
        return metadata
    }

    private func decode<T: Decodable>(_ type: T.Type, from payload: WorldSnapshot.ComponentPayload) -> T? {
        guard payload.bytes.isEmpty == false else { return nil }
        do {
            return try decoder.decode(T.self, from: Data(payload.bytes))
        } catch {
            return nil
        }
    }
}

@MainActor
final class VisualEffectSystem {
    private let metadataDecoder: VisualMetadataDecoder

    init(metadataDecoder: VisualMetadataDecoder = VisualMetadataDecoder()) {
        self.metadataDecoder = metadataDecoder
    }

    func applyVisuals(
        for entityState: WorldSnapshot.EntityState,
        on entity: Entity,
        frame: RendererFrame,
        configuration: VisualOverlayConfiguration
    ) {
        guard configuration.showsSelectionOutlines
            || configuration.showsHitFlashes
            || configuration.showsTrajectoryLines
            || configuration.showsDebugOverlay else {
            tearDownOverlays(on: entity)
            return
        }

        let metadata = metadataDecoder.decode(from: entityState)
        if configuration.showsSelectionOutlines, let selection = metadata.selection, selection.isSelected {
            applySelection(selection, to: entity)
        } else {
            removeOverlay(named: Names.selection, from: entity)
        }

        if configuration.showsHitFlashes, let hit = metadata.hitFlash {
            applyHitFlash(hit, to: entity)
        } else {
            removeOverlay(named: Names.hitFlash, from: entity)
        }

        if configuration.showsTrajectoryLines, let trajectory = metadata.trajectory {
            applyTrajectory(trajectory, to: entity)
        } else {
            removeOverlay(named: Names.trajectory, from: entity)
        }

        if configuration.showsDebugOverlay {
            applyDebugOverlay(metadata.debug, state: entityState, frame: frame, to: entity)
        } else {
            removeOverlay(named: Names.debugOverlay, from: entity)
        }
    }

    private func applySelection(_ selection: SelectionVisual, to entity: Entity) {
        let overlay = overlayEntity(named: Names.selection, under: entity)
        let thickness = max(0.02, selection.thickness ?? 0.04)
        let colorValue = selection.color ?? VisualColor(red: 0.25, green: 0.74, blue: 0.98, alpha: 0.65)

        // Skip mesh recreation if parameters unchanged
        if let cache: SelectionCacheComponent = overlay.components[SelectionCacheComponent.self],
           cache.thickness == thickness, cache.color == colorValue {
            overlay.isEnabled = true
            return
        }

        let color = colorValue.platformColor()
        let material: RealityKit.Material
        if #available(iOS 15.0, macOS 12.0, visionOS 1.0, *) {
            material = UnlitMaterial(color: color)
        } else {
            material = SimpleMaterial(color: color, isMetallic: false)
        }
        overlay.model = ModelComponent(mesh: MeshResource.generateBox(size: 1.0), materials: [material])
        overlay.transform = .init(scale: SIMD3<Float>(repeating: 1 + thickness))
        overlay.position = .zero
        overlay.isEnabled = true
        overlay.components.set(SelectionCacheComponent(thickness: thickness, color: colorValue))
    }

    private func applyHitFlash(_ hit: HitFlashVisual, to entity: Entity) {
        let overlay = overlayEntity(named: Names.hitFlash, under: entity)
        let clamped = max(0.1, min(hit.intensity, 2.0))
        let colorValue = hit.color ?? VisualColor(red: 1, green: 0.35, blue: 0.2, alpha: 0.9)

        // Skip mesh recreation if parameters unchanged
        if let cache: HitFlashCacheComponent = overlay.components[HitFlashCacheComponent.self],
           cache.intensity == clamped, cache.color == colorValue {
            overlay.isEnabled = true
            return
        }

        let tint = colorValue.platformColor()
        let material: RealityKit.Material
        if #available(iOS 15.0, macOS 12.0, visionOS 1.0, *) {
            material = UnlitMaterial(color: tint.withAlphaComponent(CGFloat(min(1.0, clamped))))
        } else {
            material = SimpleMaterial(color: tint.withAlphaComponent(CGFloat(min(1.0, clamped))), isMetallic: false)
        }
        overlay.model = ModelComponent(mesh: MeshResource.generateSphere(radius: 0.55), materials: [material])
        overlay.transform = .identity
        overlay.position = .zero
        overlay.isEnabled = true
        overlay.components.set(HitFlashCacheComponent(intensity: clamped, color: colorValue))
    }

    private func applyTrajectory(_ trajectory: TrajectoryVisual, to entity: Entity) {
        let overlay = overlayEntity(named: Names.trajectory, under: entity)
        let length = max(0.05, trajectory.length ?? trajectory.direction.length)
        let lineWidth = max(0.01, trajectory.lineWidth ?? 0.02)
        let colorValue = trajectory.color ?? VisualColor(red: 0.98, green: 0.85, blue: 0.3, alpha: 0.9)

        // Cache check - only recreate mesh if size/color changed
        // Direction changes are handled via transform rotation, not mesh recreation
        let needsMeshUpdate: Bool
        if let cache: TrajectoryCacheComponent = overlay.components[TrajectoryCacheComponent.self] {
            needsMeshUpdate = cache.length != length || cache.lineWidth != lineWidth || cache.color != colorValue
        } else {
            needsMeshUpdate = true
        }

        if needsMeshUpdate {
            let color = colorValue.platformColor()
            let mesh = MeshResource.generateBox(size: SIMD3<Float>(lineWidth, lineWidth, length))
            let material: RealityKit.Material
            if #available(iOS 15.0, macOS 12.0, visionOS 1.0, *) {
                material = UnlitMaterial(color: color)
            } else {
                material = SimpleMaterial(color: color, isMetallic: false)
            }
            overlay.model = ModelComponent(mesh: mesh, materials: [material])
            overlay.components.set(TrajectoryCacheComponent(length: length, lineWidth: lineWidth, color: colorValue, direction: trajectory.direction))
        }

        // Always update rotation/position since direction changes frequently
        let direction = trajectory.direction.normalized
        overlay.transform.rotation = simd_quatf(from: SIMD3<Float>(0, 0, 1), to: direction)
        overlay.position = SIMD3<Float>(0, 0, length * 0.5)
        overlay.isEnabled = true
    }

    private func applyDebugOverlay(_ debug: DebugOverlayVisual?, state: WorldSnapshot.EntityState, frame: RendererFrame, to entity: Entity) {
        let overlay = overlayEntity(named: Names.debugOverlay, under: entity)
        let text = debugLabel(for: debug, state: state, frame: frame)

        // Avoid recreating RealityKit meshes every frame (they accumulate in the resource cache)
        // by only rebuilding when the label content actually changes.
        if let existing: DebugTextComponent = overlay.components[DebugTextComponent.self], existing.text == text {
            overlay.isEnabled = true
            return
        }

        let material: RealityKit.Material
        if #available(iOS 15.0, macOS 12.0, visionOS 1.0, *) {
            material = UnlitMaterial(color: PlatformColor.white.withAlphaComponent(0.92))
        } else {
            material = SimpleMaterial(color: PlatformColor.white.withAlphaComponent(0.92), isMetallic: false)
        }

        let mesh: MeshResource
#if os(tvOS)
        mesh = MeshResource.generatePlane(width: 0.18, depth: 0.05)
#else
        mesh = MeshResource.generateText(
            text,
            extrusionDepth: 0.0001,
            font: .systemFont(ofSize: 0.05),
            containerFrame: .zero,
            alignment: .left,
            lineBreakMode: .byWordWrapping
        )
#endif
        overlay.model = ModelComponent(mesh: mesh, materials: [material])
        overlay.position = SIMD3<Float>(0, 0.25, 0)
        overlay.components.set(BillboardComponent())
        overlay.isEnabled = true
        overlay.components.set(DebugTextComponent(text: text))
    }

    private func debugLabel(for debug: DebugOverlayVisual?, state: WorldSnapshot.EntityState, frame: RendererFrame) -> String {
        var parts: [String] = []
        parts.append("E#\(state.entity.rawValue)")
        if let command = debug?.command, command.isEmpty == false {
            parts.append("cmd: \(command)")
        } else if case let .manual(label?) = frame.reason {
            parts.append(label)
        } else {
            parts.append("reason: \(frame.reason.label)")
        }
        if let note = debug?.note, note.isEmpty == false {
            parts.append(note)
        }
        return parts.joined(separator: " • ")
    }

    private func tearDownOverlays(on entity: Entity) {
        removeOverlay(named: Names.selection, from: entity)
        removeOverlay(named: Names.hitFlash, from: entity)
        removeOverlay(named: Names.trajectory, from: entity)
        removeOverlay(named: Names.debugOverlay, from: entity)
    }

    private func overlayEntity(named name: String, under entity: Entity) -> ModelEntity {
        if let existing = entity.findEntity(named: name) as? ModelEntity {
            return existing
        }
        let overlay = ModelEntity()
        overlay.name = name
        overlay.transform = .identity
        overlay.position = .zero
        entity.addChild(overlay)
        return overlay
    }

    private func removeOverlay(named name: String, from entity: Entity) {
        guard let overlay = entity.findEntity(named: name) else { return }
        overlay.removeFromParent()
    }
}

private enum Names {
    static let selection = "Numen.Visual.selection"
    static let hitFlash = "Numen.Visual.hitFlash"
    static let trajectory = "Numen.Visual.trajectory"
    static let debugOverlay = "Numen.Visual.debug"
}

struct DebugTextComponent: Component {
    var text: String
}

/// Caching component to avoid recreating meshes when parameters haven't changed.
struct SelectionCacheComponent: Component {
    var thickness: Float
    var color: VisualColor
}

struct HitFlashCacheComponent: Component {
    var intensity: Float
    var color: VisualColor
}

struct TrajectoryCacheComponent: Component {
    var length: Float
    var lineWidth: Float
    var color: VisualColor
    var direction: SimVec3
}

private extension SimVec3 {
    var length: Float { sqrt(x * x + y * y + z * z) }
    var normalized: SIMD3<Float> {
        let l = length
        return l > 0 ? SIMD3<Float>(x / l, y / l, z / l) : SIMD3<Float>(0, 0, 1)
    }
}

private extension SnapshotDeltaGenerator.TriggerReason {
    var label: String {
        switch self {
        case .bootstrapping:
            return "bootstrapping"
        case .forced:
            return "forced"
        case .interval:
            // Don't include tick number to avoid mesh churn
            return "interval"
        case let .manual(label?):
            return label
        case .manual:
            return "manual"
        }
    }
}

private extension VisualColor {
    func withAlphaComponent(_ alpha: Float) -> VisualColor {
        VisualColor(red: red, green: green, blue: blue, alpha: alpha)
    }
}

#endif
