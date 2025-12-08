#if canImport(RealityKit)
import Foundation
import RealityKit
import NumenCore
import NumenRuntime
import NumenRealityKit

#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Entity provider that creates RealityKit entities based on DSL EntityDescriptors.
/// This bridges the declarative DSL to the existing NumenRealityKit system.
@MainActor
public final class DSLEntityProvider: RealityKitEntityProviding {
    /// Map of EntityID to its DSL descriptor for looking up visual configuration.
    private var descriptorRegistry: [EntityID: EntityDescriptor] = [:]

    /// Tracks animation start times for continuous animations.
    private var animationStartTimes: [EntityID: Date] = [:]

    /// Optional hybrid physics manager for RealityKit physics integration.
    public var hybridPhysicsManager: HybridPhysicsManager?

    public init() {}

    /// Initialize with a hybrid physics manager for RealityKit physics integration.
    public init(hybridPhysicsManager: HybridPhysicsManager?) {
        self.hybridPhysicsManager = hybridPhysicsManager
    }

    /// Register descriptors from a compiled scene.
    public func registerDescriptors(_ descriptors: [EntityDescriptor]) {
        for descriptor in descriptors {
            descriptorRegistry[descriptor.id] = descriptor
        }
    }

    /// Clear all registered descriptors.
    public func clearDescriptors() {
        descriptorRegistry.removeAll()
        animationStartTimes.removeAll()
    }

    // MARK: - RealityKitEntityProviding

    public func makeEntity(for state: WorldSnapshot.EntityState, reusing candidate: Entity?) -> Entity {
        // Look up the DSL descriptor for this entity
        guard let descriptor = descriptorRegistry[state.entity] else {
            // Fallback to default entity if no descriptor found
            return makeDefaultEntity(for: state, reusing: candidate)
        }

        let entity = makeEntityFromDescriptor(descriptor, reusing: candidate)

        // Apply visual modifiers
        applyVisualModifiers(descriptor, to: entity)

        // Record animation start time
        if let visual = descriptor.modifiers.visual, !visual.animations.isEmpty {
            animationStartTimes[descriptor.id] = Date()
        }

        // Register with hybrid physics manager if available
        if let hybridManager = hybridPhysicsManager {
            let physicsMode = convertPhysicsMode(descriptor.modifiers.simulation?.physicsMode)
            hybridManager.register(entity, for: state.entity, mode: physicsMode)
        }

        return entity
    }

    /// Convert DSL physics mode to RealityKit physics mode.
    private func convertPhysicsMode(_ dslMode: DSLPhysicsMode?) -> PhysicsMode {
        switch dslMode {
        case .simulated, .none:
            return .simulated
        case .visualOnly:
            return .visualOnly
        case .static:
            return .static
        }
    }

    public func updateEntity(_ entity: Entity, for state: WorldSnapshot.EntityState) {
        guard let descriptor = descriptorRegistry[state.entity] else { return }

        // Update animations
        if let visual = descriptor.modifiers.visual, !visual.animations.isEmpty {
            updateAnimations(descriptor, on: entity)
        }
    }

    // MARK: - Entity Creation

    private func makeEntityFromDescriptor(_ descriptor: EntityDescriptor, reusing candidate: Entity?) -> Entity {
        let entity: Entity

        switch descriptor.primitive {
        case .sphere(let radius, let color):
            let mesh = MeshResource.generateSphere(radius: radius)
            let material = makeMaterial(for: descriptor, defaultColor: color)
            if let modelEntity = candidate as? ModelEntity {
                modelEntity.model = ModelComponent(mesh: mesh, materials: [material])
                entity = modelEntity
            } else {
                entity = ModelEntity(mesh: mesh, materials: [material])
            }

        case .box(let size, let color):
            let mesh = MeshResource.generateBox(size: size)
            let material = makeMaterial(for: descriptor, defaultColor: color)
            if let modelEntity = candidate as? ModelEntity {
                modelEntity.model = ModelComponent(mesh: mesh, materials: [material])
                entity = modelEntity
            } else {
                entity = ModelEntity(mesh: mesh, materials: [material])
            }

        case .box3D(let width, let height, let depth, let color):
            let mesh = MeshResource.generateBox(width: width, height: height, depth: depth)
            let material = makeMaterial(for: descriptor, defaultColor: color)
            if let modelEntity = candidate as? ModelEntity {
                modelEntity.model = ModelComponent(mesh: mesh, materials: [material])
                entity = modelEntity
            } else {
                entity = ModelEntity(mesh: mesh, materials: [material])
            }

        case .ground(let size):
            let mesh = MeshResource.generatePlane(width: size, depth: size)
            let material = makeMaterial(for: descriptor, defaultColor: .gray)
            if let modelEntity = candidate as? ModelEntity {
                modelEntity.model = ModelComponent(mesh: mesh, materials: [material])
                entity = modelEntity
            } else {
                entity = ModelEntity(mesh: mesh, materials: [material])
            }

        case .model(let name):
            // For models, we'd need async loading - use placeholder for now
            let mesh = MeshResource.generateBox(size: 0.5)
            let material = SimpleMaterial(color: .magenta, isMetallic: false)
            if let modelEntity = candidate as? ModelEntity {
                modelEntity.model = ModelComponent(mesh: mesh, materials: [material])
                entity = modelEntity
            } else {
                entity = ModelEntity(mesh: mesh, materials: [material])
            }
            entity.name = "Model:\(name)"
        }

        entity.name = "dsl-entity-\(descriptor.id.rawValue)"
        return entity
    }

    private func makeMaterial(for descriptor: EntityDescriptor, defaultColor: PrimitiveColor) -> RealityKit.Material {
        let visual = descriptor.modifiers.visual

        // Check for PBR material first
        if let pbr = visual?.pbrMaterial {
            let color = pbr.baseColor.platformColor
            if #available(iOS 15.0, macOS 12.0, visionOS 1.0, *) {
                var material = PhysicallyBasedMaterial()
                material.baseColor = .init(tint: color)
                material.roughness = .init(floatLiteral: pbr.roughness)
                material.metallic = .init(floatLiteral: pbr.metallic)

                // Apply opacity
                if let opacity = descriptor.modifiers.opacity {
                    material.blending = .transparent(opacity: .init(floatLiteral: opacity))
                }

                return material
            } else {
                var material = SimpleMaterial(color: color, roughness: .float(pbr.roughness), isMetallic: pbr.metallic > 0.5)
                if let opacity = descriptor.modifiers.opacity {
                    material.color.tint = color.withAlphaComponent(CGFloat(opacity))
                }
                return material
            }
        }

        // Check for unlit material
        if visual?.isUnlit == true {
            let color: PrimitiveColor
            if let materialDesc = descriptor.modifiers.material {
                switch materialDesc {
                case .color(let c): color = c
                case .grid: color = PrimitiveColor(red: 0.3, green: 0.3, blue: 0.3)
                }
            } else {
                color = defaultColor
            }

            if #available(iOS 15.0, macOS 12.0, visionOS 1.0, *) {
                var opacity: Float = 1.0
                if let o = descriptor.modifiers.opacity { opacity = o }
                return UnlitMaterial(color: color.platformColor.withAlphaComponent(CGFloat(opacity)))
            } else {
                var material = SimpleMaterial(color: color.platformColor, isMetallic: false)
                if let opacity = descriptor.modifiers.opacity {
                    material.color.tint = color.platformColor.withAlphaComponent(CGFloat(opacity))
                }
                return material
            }
        }

        // Standard material
        let color: PrimitiveColor
        if let materialDesc = descriptor.modifiers.material {
            switch materialDesc {
            case .color(let c):
                color = c
            case .grid:
                color = PrimitiveColor(red: 0.3, green: 0.3, blue: 0.3)
            }
        } else {
            color = defaultColor
        }

        var material = SimpleMaterial(color: color.platformColor, isMetallic: false)

        // Apply opacity if specified
        if let opacity = descriptor.modifiers.opacity {
            material.color.tint = color.platformColor.withAlphaComponent(CGFloat(opacity))
        }

        return material
    }

    private func makeDefaultEntity(for state: WorldSnapshot.EntityState, reusing candidate: Entity?) -> Entity {
        let mesh = MeshResource.generateBox(size: 0.1)
        let material = SimpleMaterial(color: .magenta, isMetallic: false)

        if let modelEntity = candidate as? ModelEntity {
            modelEntity.model = ModelComponent(mesh: mesh, materials: [material])
            return modelEntity
        } else {
            let entity = ModelEntity(mesh: mesh, materials: [material])
            entity.name = "entity-\(state.entity.rawValue)"
            return entity
        }
    }

    // MARK: - Visual Modifiers

    private func applyVisualModifiers(_ descriptor: EntityDescriptor, to entity: Entity) {
        guard let visual = descriptor.modifiers.visual else { return }

        // Visibility
        entity.isEnabled = visual.isVisible

        // Billboard
        if visual.isBillboard {
            entity.components.set(BillboardComponent())
        }

        // Shadow configuration
        if let shadow = visual.shadow, let modelEntity = entity as? ModelEntity {
            // RealityKit doesn't have direct shadow control per-entity in all versions
            // This is a placeholder for when the API supports it
            _ = shadow // Suppress unused warning
            _ = modelEntity
        }

        // Debug visuals - add overlay entities
        if !visual.debugVisuals.isEmpty {
            applyDebugVisuals(visual.debugVisuals, to: entity, descriptor: descriptor)
        }

        // Highlight effect
        if let highlight = visual.highlight {
            applyHighlightEffect(highlight, to: entity)
        }

        // Outline effect
        if let outline = visual.outline {
            applyOutlineEffect(outline, to: entity)
        }

        // Glow effect
        if let glow = visual.glow {
            applyGlowEffect(glow, to: entity)
        }
    }

    private func applyDebugVisuals(_ visuals: DebugVisuals, to entity: Entity, descriptor: EntityDescriptor) {
        // Collider wireframe
        if visuals.contains(.collider) {
            if let collision = descriptor.modifiers.simulation?.collider {
                let wireframe = makeColliderWireframe(for: collision)
                wireframe.name = "debug.collider"
                entity.addChild(wireframe)
            }
        }

        // Entity label
        if visuals.contains(.label) {
            let label = makeLabelEntity(text: "E#\(descriptor.id.rawValue)")
            label.name = "debug.label"
            label.position = SIMD3<Float>(0, 0.3, 0)
            entity.addChild(label)
        }
    }

    private func makeColliderWireframe(for shape: ColliderShape) -> Entity {
        let material: RealityKit.Material
        if #available(iOS 15.0, macOS 12.0, visionOS 1.0, *) {
            material = UnlitMaterial(color: .green.withAlphaComponent(0.5))
        } else {
            material = SimpleMaterial(color: .green.withAlphaComponent(0.5), isMetallic: false)
        }

        let mesh: MeshResource
        switch shape {
        case .sphere(let radius):
            mesh = MeshResource.generateSphere(radius: radius)
        case .box(let size):
            mesh = MeshResource.generateBox(size: size)
        case .box3D(let w, let h, let d):
            mesh = MeshResource.generateBox(width: w, height: h, depth: d)
        case .capsule(let radius, let height):
            // Approximate as cylinder
            mesh = MeshResource.generateBox(width: radius * 2, height: height, depth: radius * 2)
        case .automatic:
            mesh = MeshResource.generateBox(size: 0.5)
        }

        let entity = ModelEntity(mesh: mesh, materials: [material])
        return entity
    }

    private func makeLabelEntity(text: String) -> Entity {
        let material: RealityKit.Material
        if #available(iOS 15.0, macOS 12.0, visionOS 1.0, *) {
            material = UnlitMaterial(color: .white)
        } else {
            material = SimpleMaterial(color: .white, isMetallic: false)
        }

        let entity = ModelEntity()
        #if !os(tvOS)
        let mesh = MeshResource.generateText(
            text,
            extrusionDepth: 0.001,
            font: .systemFont(ofSize: 0.05),
            containerFrame: .zero,
            alignment: .center,
            lineBreakMode: .byTruncatingTail
        )
        entity.model = ModelComponent(mesh: mesh, materials: [material])
        #endif
        entity.components.set(BillboardComponent())
        return entity
    }

    private func applyHighlightEffect(_ highlight: HighlightEffect, to entity: Entity) {
        let overlayMaterial: RealityKit.Material
        let color = highlight.color.platformColor.withAlphaComponent(CGFloat(0.3 * highlight.intensity))
        if #available(iOS 15.0, macOS 12.0, visionOS 1.0, *) {
            overlayMaterial = UnlitMaterial(color: color)
        } else {
            overlayMaterial = SimpleMaterial(color: color, isMetallic: false)
        }

        let overlay = ModelEntity(mesh: MeshResource.generateBox(size: 1.02), materials: [overlayMaterial])
        overlay.name = "effect.highlight"
        entity.addChild(overlay)
    }

    private func applyOutlineEffect(_ outline: OutlineEffect, to entity: Entity) {
        let outlineMaterial: RealityKit.Material
        let color = outline.color.platformColor
        if #available(iOS 15.0, macOS 12.0, visionOS 1.0, *) {
            outlineMaterial = UnlitMaterial(color: color)
        } else {
            outlineMaterial = SimpleMaterial(color: color, isMetallic: false)
        }

        let scale = 1.0 + outline.width
        let overlay = ModelEntity(mesh: MeshResource.generateBox(size: Float(scale)), materials: [outlineMaterial])
        overlay.name = "effect.outline"
        entity.addChild(overlay)
    }

    private func applyGlowEffect(_ glow: GlowEffect, to entity: Entity) {
        // Glow is approximated with an emissive-looking overlay
        let glowMaterial: RealityKit.Material
        let color = glow.color.platformColor.withAlphaComponent(CGFloat(0.5 * glow.intensity))
        if #available(iOS 15.0, macOS 12.0, visionOS 1.0, *) {
            glowMaterial = UnlitMaterial(color: color)
        } else {
            glowMaterial = SimpleMaterial(color: color, isMetallic: false)
        }

        let overlay = ModelEntity(mesh: MeshResource.generateSphere(radius: 0.55), materials: [glowMaterial])
        overlay.name = "effect.glow"
        entity.addChild(overlay)
    }

    // MARK: - Animations

    private func updateAnimations(_ descriptor: EntityDescriptor, on entity: Entity) {
        guard let visual = descriptor.modifiers.visual,
              let startTime = animationStartTimes[descriptor.id] else { return }

        let elapsed = Float(Date().timeIntervalSince(startTime))

        for animation in visual.animations {
            switch animation {
            case .rotate(let speed, let axis):
                let angle = elapsed * speed * 2 * .pi
                let axisVec = axis.vector
                entity.orientation = simd_quatf(
                    angle: angle,
                    axis: SIMD3<Float>(axisVec.x, axisVec.y, axisVec.z)
                )

            case .bob(let height, let speed):
                let offset = sin(elapsed * speed * 2 * .pi) * height
                // Store original Y and apply offset
                entity.position.y = offset

            case .pulse(let scale, let speed):
                let factor = 1.0 + sin(elapsed * speed * 2 * .pi) * (scale - 1.0) * 0.5
                entity.scale = SIMD3<Float>(repeating: factor)
            }
        }
    }
}

// MARK: - Platform Color Bridging

extension PrimitiveColor {
    #if os(macOS)
    var platformColor: NSColor {
        NSColor(red: CGFloat(red), green: CGFloat(green), blue: CGFloat(blue), alpha: CGFloat(alpha))
    }
    #else
    var platformColor: UIColor {
        UIColor(red: CGFloat(red), green: CGFloat(green), blue: CGFloat(blue), alpha: CGFloat(alpha))
    }
    #endif
}

#endif
