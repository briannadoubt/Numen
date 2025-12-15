#if canImport(SwiftUI) && canImport(RealityKit)
import Foundation
import SwiftUI
import RealityKit
import NumenCore
import NumenRuntime
import NumenRealityKit

#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// A SwiftUI view that hosts a `NumenScene`.
///
/// Usage:
/// ```swift
/// // From a pre-built scene:
/// struct ContentView: View {
///     var body: some View {
///         NumenView(scene: myScene)
///     }
/// }
///
/// // Or with inline content:
/// struct ContentView: View {
///     var body: some View {
///         NumenView {
///             Sphere(radius: 0.2, color: .blue)
///                 .position(y: 1)
///             Ground(size: 10)
///         }
///     }
/// }
/// ```
public struct NumenView: View {
    private let compiledScene: CompiledScene
    private let engineConfiguration: EngineConfiguration
    private let transportFactory: TransportFactory?
    private let sessionHooks: NumenEngine.SessionHooks
    @State private var sceneController: SceneController?
    @State private var engineController: DSLEngineController?
    @State private var cameraController: DSLCameraController?
    @State private var isEngineStarted = false

    /// Create a NumenView from an existing NumenScene.
    ///
    /// - Parameters:
    ///   - scene: The NumenScene to display
    ///   - transportFactory: Optional callback to create network transports for multiplayer.
    ///                       Required when using `.server()` modifier with `.hostAuthority` or `.dedicatedServer`.
    ///   - sessionHooks: Optional session hooks for player spawn/despawn in multiplayer.
    public init(
        scene: NumenScene,
        transportFactory: TransportFactory? = nil,
        sessionHooks: NumenEngine.SessionHooks = NumenEngine.SessionHooks()
    ) {
        self.compiledScene = scene.compile()
        self.engineConfiguration = scene.buildConfiguration()
        self.transportFactory = transportFactory
        self.sessionHooks = sessionHooks
    }

    /// Create a NumenView with declarative scene content.
    public init<Content: NumenContent>(@NumenSceneBuilder content: () -> [Content]) {
        var collector = SceneCollector()
        for c in content() {
            c.collect(into: &collector)
        }
        let scene = NumenScene(descriptors: collector.entities)
        self.compiledScene = scene.compile()
        self.engineConfiguration = scene.buildConfiguration()
        self.transportFactory = nil
        self.sessionHooks = NumenEngine.SessionHooks()
    }

    public var body: some View {
        RealityView { content in
            // Create the scene controller which manages RealityKit entities
            let controller = SceneController(
                compiledScene: compiledScene,
                configuration: engineConfiguration
            )
            let root = controller.createSceneRoot()
            content.add(root)
            sceneController = controller

            // Add lighting to the scene
            addLighting(to: root)

            // Find the player entity (first entity with local input control)
            let playerEntityID = findPlayerEntity()

            // Create camera controller with scene configuration
            let camera = DSLCameraController(
                configuration: compiledScene.configuration.camera,
                targetEntityID: playerEntityID
            )
            let cameraEntity = camera.setup(sceneRoot: root)
            content.add(cameraEntity)
            cameraController = camera

            // Create the engine controller for simulation
            let engine = DSLEngineController(
                compiledScene: compiledScene,
                configuration: engineConfiguration,
                transportFactory: transportFactory,
                sessionHooks: sessionHooks
            )

            // Wire frame updates to both scene controller and camera
            engine.onFrame = { [weak controller, weak camera, weak engine] frame in
                controller?.handleFrame(frame)
                camera?.update(with: frame, inputBridge: engine?.inputBridge)
            }

            engineController = engine

            // Start the engine immediately after setup
            Task {
                await engine.start()
            }
        } update: { content in
            // Update is called on state changes - can be used for dynamic updates
        }
        .focusable()
        #if os(macOS) || os(iOS) || os(visionOS)
        .onKeyPress(phases: [.down, .up]) { event in
            handleKeyEvent(event)
            return .handled
        }
        #endif
        // Tap gesture
        .onTapGesture { location in
            handleTap(at: location)
        }
        // Drag gesture
        .gesture(
            DragGesture()
                .onChanged { value in
                    handleDragChanged(value)
                }
                .onEnded { value in
                    handleDragEnded(value)
                }
        )
        .onDisappear {
            Task {
                await engineController?.stop()
            }
            sceneController?.cleanup()
        }
    }

    /// Add default lighting to the scene.
    private func addLighting(to root: Entity) {
        // Add directional light (sun-like) from above
        let directionalLight = DirectionalLight()
        directionalLight.light.intensity = 3000
        directionalLight.light.color = .white
        directionalLight.look(at: SIMD3<Float>(0, 0, 0), from: SIMD3<Float>(3, 8, 3), relativeTo: nil)
        root.addChild(directionalLight)

        // Add fill light from front-left
        let fillLight = DirectionalLight()
        fillLight.light.intensity = 1000
        fillLight.light.color = .init(white: 0.9, alpha: 1)
        fillLight.look(at: SIMD3<Float>(0, 0, 0), from: SIMD3<Float>(-5, 3, 5), relativeTo: nil)
        root.addChild(fillLight)
    }

    /// Find the player entity (first entity with local input control).
    private func findPlayerEntity() -> EntityID? {
        for descriptor in compiledScene.entities {
            if let input = descriptor.modifiers.input,
               case .local = input.controller {
                return descriptor.id
            }
        }
        // Fallback to first simulated entity
        return compiledScene.entities.first { $0.modifiers.simulation?.isSimulated == true }?.id
    }

    // MARK: - Keyboard Input

    #if os(macOS) || os(iOS) || os(visionOS)
    private func handleKeyEvent(_ event: KeyPress) {
        guard let inputBridge = engineController?.inputBridge else { return }

        // Map SwiftUI key to DSL KeyboardKey
        if let key = mapKeyToKeyboardKey(event.key) {
            let pressed = event.phase == .down
            inputBridge.handleKeyboardEvent(key: key, pressed: pressed)
        }
    }

    private func mapKeyToKeyboardKey(_ key: KeyEquivalent) -> KeyboardKey? {
        switch key {
        // WASD
        case "w": return .w
        case "a": return .a
        case "s": return .s
        case "d": return .d
        // Arrows
        case .upArrow: return .up
        case .downArrow: return .down
        case .leftArrow: return .left
        case .rightArrow: return .right
        // Special
        case .space: return .space
        case .return: return .enter
        case .escape: return .escape
        case .tab: return .tab
        case .delete: return .backspace
        // Letters
        case "b": return .b
        case "c": return .c
        case "e": return .e
        case "f": return .f
        case "g": return .g
        case "h": return .h
        case "i": return .i
        case "j": return .j
        case "k": return .k
        case "l": return .l
        case "m": return .m
        case "n": return .n
        case "o": return .o
        case "p": return .p
        case "q": return .q
        case "r": return .r
        case "t": return .t
        case "u": return .u
        case "v": return .v
        case "x": return .x
        case "y": return .y
        case "z": return .z
        // Numbers
        case "0": return .num0
        case "1": return .num1
        case "2": return .num2
        case "3": return .num3
        case "4": return .num4
        case "5": return .num5
        case "6": return .num6
        case "7": return .num7
        case "8": return .num8
        case "9": return .num9
        default: return nil
        }
    }
    #endif

    // MARK: - Gesture Input

    private func handleTap(at location: CGPoint) {
        guard let inputBridge = engineController?.inputBridge else { return }

        // Convert screen position to world coordinates (simplified - would need proper raycast)
        let worldLocation = SimVec3(x: Float(location.x), y: 0, z: Float(location.y))
        inputBridge.processTap(
            location: worldLocation,
            screenX: Float(location.x),
            screenY: Float(location.y)
        )
    }

    /// Track previous drag position for delta calculation
    @State private var lastDragLocation: CGPoint?

    private func handleDragChanged(_ value: DragGesture.Value) {
        // Calculate delta from last position (not total translation)
        let currentLocation = value.location
        let previousLocation = lastDragLocation ?? value.startLocation
        lastDragLocation = currentLocation

        let deltaX = Float(currentLocation.x - previousLocation.x)
        let deltaY = Float(currentLocation.y - previousLocation.y)

        // Apply look input to camera (if third-person mode uses camera-relative movement)
        let cameraConfig = compiledScene.configuration.camera
        cameraController?.applyLookInput(
            deltaX: deltaX * cameraConfig.lookSensitivity,
            deltaY: deltaY * cameraConfig.lookSensitivity * (cameraConfig.invertY ? -1 : 1)
        )

        // Also forward to input bridge for entities that want drag events
        let delta = DirectionInput(x: deltaX, y: deltaY)
        let velocity = DirectionInput(
            x: Float(value.velocity.width),
            y: Float(value.velocity.height)
        )
        engineController?.inputBridge.processDrag(delta: delta, velocity: velocity, phase: .changed)
    }

    private func handleDragEnded(_ value: DragGesture.Value) {
        lastDragLocation = nil

        let delta = DirectionInput(
            x: Float(value.translation.width),
            y: Float(value.translation.height)
        )
        let velocity = DirectionInput(
            x: Float(value.velocity.width),
            y: Float(value.velocity.height)
        )
        engineController?.inputBridge.processDrag(delta: delta, velocity: velocity, phase: .ended)
    }
}

// MARK: - Scene Controller

/// Manages the lifecycle of a DSL scene, bridging to NumenEngine and RealityKit.
@MainActor
final class SceneController: Sendable {
    private let compiledScene: CompiledScene
    private let configuration: EngineConfiguration
    private let entityProvider: DSLEntityProvider
    private let hybridPhysicsManager: HybridPhysicsManager
    private var rootEntity: Entity?
    private var entityMap: [EntityID: Entity] = [:]

    /// Cached decoder to avoid allocating new JSONDecoder every frame
    private let jsonDecoder = JSONDecoder()

    init(compiledScene: CompiledScene, configuration: EngineConfiguration) {
        self.compiledScene = compiledScene
        self.configuration = configuration
        self.hybridPhysicsManager = HybridPhysicsManager()
        self.entityProvider = DSLEntityProvider(hybridPhysicsManager: hybridPhysicsManager)
    }

    /// Creates the root entity and all child entities from the compiled scene.
    /// Returns the root entity to be added to RealityView content.
    func createSceneRoot() -> Entity {
        let root = Entity()
        root.name = "NumenSceneRoot"

        // Attach hybrid physics manager to root for debris spawning
        hybridPhysicsManager.attach(to: root)

        // Register descriptors with the entity provider for engine integration
        entityProvider.registerDescriptors(compiledScene.entities)

        // Create initial entities from descriptors
        for descriptor in compiledScene.entities {
            let entity = createEntity(from: descriptor)
            entityMap[descriptor.id] = entity
            root.addChild(entity)
        }

        rootEntity = root
        return root
    }

    func cleanup() {
        hybridPhysicsManager.reset()
        entityProvider.clearDescriptors()
        entityMap.removeAll()
        rootEntity?.removeFromParent()
        rootEntity = nil
    }

    /// Get the entity provider for use with NumenRKRenderer.
    /// This allows the existing renderer system to use DSL-defined visuals.
    func getEntityProvider() -> DSLEntityProvider {
        entityProvider
    }

    /// Generate renderer callbacks that update entities based on engine frames.
    /// Use this to connect the DSL scene to a running NumenEngine.
    func makeRendererCallbacks() -> RendererCallbacks {
        RendererCallbacks(
            onEndpointChanged: { [weak self] descriptor in
                // Handle renderer endpoint changes if needed
                _ = self
            },
            onFrame: { [weak self] frame in
                Task { @MainActor in
                    self?.handleFrame(frame)
                }
            }
        )
    }

    func handleFrame(_ frame: RendererFrame) {
        let snapshot = frame.interpolatedSnapshot ?? frame.snapshot

        // Update entity transforms based on snapshot
        for entityState in snapshot.entities {
            guard let entity = entityMap[entityState.entity] else { continue }

            // Extract transform from components
            if let transform = extractTransform(from: entityState) {
                entity.position = transform.position.simd
                entity.orientation = simd_quatf(angle: transform.rotation.radians, axis: SIMD3(0, 1, 0))
                entity.scale = transform.scale.simd
            }
        }

        // Execute tick callbacks for simulatable entities
        let tick = frame.tick
        let deltaTime = 1.0 / Float(configuration.simulation.ticksPerSecond)

        for descriptor in compiledScene.entities {
            guard let sim = descriptor.modifiers.simulation,
                  let callbackID = sim.tickCallbackID else { continue }

            let context = EntityTickContext(
                entityID: descriptor.id,
                tick: tick,
                deltaTime: deltaTime
            )
            TickCallbackRegistry.shared.executeEntityCallbacks(context: context, callbackID: callbackID)
        }

        // Execute scene-level tick callback
        if let sceneCallbackID = compiledScene.sceneTickCallbackID {
            let context = SceneTickContext(
                tick: tick,
                deltaTime: deltaTime,
                entityCount: compiledScene.entities.count
            )
            TickCallbackRegistry.shared.executeSceneCallback(context: context, callbackID: sceneCallbackID)
        }
    }

    private func extractTransform(from entityState: WorldSnapshot.EntityState) -> SimTransform? {
        for component in entityState.components {
            if component.identifier.rawValue == "entity.transform" {
                let data = Data(component.payload.bytes)
                if let decoded = try? jsonDecoder.decode(TransformPayload.self, from: data) {
                    return decoded.transform
                }
            }
        }
        return nil
    }

    private func createEntity(from descriptor: EntityDescriptor) -> Entity {
        let entity: Entity

        switch descriptor.primitive {
        case .sphere(let radius, let color):
            let mesh = MeshResource.generateSphere(radius: radius)
            let material = makeMaterial(for: descriptor, defaultColor: color)
            entity = ModelEntity(mesh: mesh, materials: [material])

        case .box(let size, let color):
            let mesh = MeshResource.generateBox(size: size)
            let material = makeMaterial(for: descriptor, defaultColor: color)
            entity = ModelEntity(mesh: mesh, materials: [material])

        case .box3D(let width, let height, let depth, let color):
            let mesh = MeshResource.generateBox(width: width, height: height, depth: depth)
            let material = makeMaterial(for: descriptor, defaultColor: color)
            entity = ModelEntity(mesh: mesh, materials: [material])

        case .ground(let size):
            let mesh = MeshResource.generatePlane(width: size, depth: size)
            let material = makeMaterial(for: descriptor, defaultColor: .gray)
            entity = ModelEntity(mesh: mesh, materials: [material])

        case .model(let name):
            let mesh = MeshResource.generateBox(size: 0.5)
            let material = SimpleMaterial(color: .magenta, isMetallic: false)
            entity = ModelEntity(mesh: mesh, materials: [material])
            entity.name = "Model:\(name)"
        }

        // Apply initial transform
        entity.position = descriptor.transform.position.simd
        entity.scale = descriptor.transform.scale.simd

        if descriptor.transform.rotation.radians != 0 {
            entity.orientation = simd_quatf(
                angle: descriptor.transform.rotation.radians,
                axis: SIMD3(0, 1, 0)
            )
        }

        entity.name = "dsl-entity-\(descriptor.id.rawValue)"
        return entity
    }

    private func makeMaterial(for descriptor: EntityDescriptor, defaultColor: PrimitiveColor) -> RealityKit.Material {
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

        if let opacity = descriptor.modifiers.opacity {
            material.color.tint = color.platformColor.withAlphaComponent(CGFloat(opacity))
        }

        return material
    }
}

// MARK: - Helper Types

private struct TransformPayload: Decodable {
    var transform: SimTransform
}

// MARK: - SimVec3 to SIMD

extension SimVec3 {
    var simd: SIMD3<Float> {
        SIMD3(x, y, z)
    }
}

// MARK: - DSL Camera Controller

/// Manages camera behavior based on DSL CameraConfiguration.
/// Wraps the underlying CameraRigHelper with DSL-friendly interface.
@MainActor
final class DSLCameraController {
    private let configuration: CameraConfiguration
    private let targetEntityID: EntityID?

    // Camera state
    private var yaw: Float = 0
    private var pitch: Float = -0.3
    private var cameraEntity: Entity?
    private var sceneRoot: Entity?
    private var lastUpdateTime: CFAbsoluteTime = 0

    /// Cached decoder to avoid allocating new JSONDecoder every frame
    private let jsonDecoder = JSONDecoder()

    /// The current camera yaw angle. Used for camera-relative movement.
    var currentYaw: SimAngle {
        SimAngle(radians: yaw)
    }

    init(configuration: CameraConfiguration, targetEntityID: EntityID?) {
        self.configuration = configuration
        self.targetEntityID = targetEntityID

        // Initialize pitch from configuration
        self.pitch = SimMath.clamp(-0.3, min: configuration.pitchLimits.min, max: configuration.pitchLimits.max)
        self.lastUpdateTime = CFAbsoluteTimeGetCurrent()
    }

    /// Set up the camera in the scene. Returns the camera entity to be added to content.
    func setup(sceneRoot: Entity) -> Entity {
        self.sceneRoot = sceneRoot

        // Create camera entity with perspective camera
        let camera = Entity()
        camera.name = "DSLCamera"
        camera.components.set(PerspectiveCameraComponent())
        self.cameraEntity = camera

        // Initial positioning based on mode
        updateCameraPosition(targetPosition: .zero)

        return camera
    }

    /// Apply look input (from mouse/drag/right stick).
    func applyLookInput(deltaX: Float, deltaY: Float) {
        yaw += deltaX
        pitch = SimMath.clamp(
            pitch + deltaY,
            min: configuration.pitchLimits.min,
            max: configuration.pitchLimits.max
        )
    }

    /// Update camera based on renderer frame.
    /// Also updates the input bridge with current camera yaw for camera-relative movement.
    func update(with frame: RendererFrame, inputBridge: InputBridge? = nil) {
        let snapshot = frame.interpolatedSnapshot ?? frame.snapshot

        // Find target entity position
        var targetPosition: SimVec3 = .zero
        if let targetID = targetEntityID,
           let entityState = snapshot.entities.first(where: { $0.entity == targetID }),
           let transform = extractTransform(from: entityState) {
            targetPosition = transform.position
        }

        updateCameraPosition(targetPosition: targetPosition)

        // Update input bridge with camera yaw for camera-relative movement
        if let bridge = inputBridge {
            bridge.cameraYaw = currentYaw
            bridge.useCameraRelativeMovement = configuration.cameraRelativeMovement
        }
    }

    private func updateCameraPosition(targetPosition: SimVec3) {
        guard let camera = cameraEntity else { return }

        let cameraPosition: SIMD3<Float>
        let lookAtPosition: SIMD3<Float>

        switch configuration.mode {
        case .thirdPerson(let distance, let height):
            // Camera orbits around and above the player
            let offsetX = sin(yaw) * distance
            let offsetZ = cos(yaw) * distance
            cameraPosition = SIMD3(
                targetPosition.x + offsetX,
                targetPosition.y + height,
                targetPosition.z + offsetZ
            )
            lookAtPosition = targetPosition.simd + SIMD3(0, 0.5, 0) // Look at chest height

        case .firstPerson(let eyeHeight):
            cameraPosition = SIMD3(
                targetPosition.x,
                targetPosition.y + eyeHeight,
                targetPosition.z
            )
            // Look forward in the direction of yaw
            let lookDir = SIMD3<Float>(sin(yaw), 0, cos(yaw))
            lookAtPosition = cameraPosition + lookDir

        case .orbit(let distance, let elevation):
            let offsetX = sin(yaw) * distance
            let offsetZ = cos(yaw) * distance
            cameraPosition = SIMD3(
                targetPosition.x + offsetX,
                targetPosition.y + elevation,
                targetPosition.z + offsetZ
            )
            lookAtPosition = targetPosition.simd

        case .freeFly:
            // Camera is not attached to any entity
            let forward = SIMD3<Float>(sin(yaw), 0, cos(yaw))
            cameraPosition = SIMD3(0, 2, 5) + forward * 3
            lookAtPosition = SIMD3(0, 0, 0)

        case .fixed(let position, let lookAt):
            cameraPosition = position.simd
            lookAtPosition = lookAt.simd

        case .sideScroll(let distance, let offset):
            cameraPosition = SIMD3(
                targetPosition.x + offset.x,
                targetPosition.y + offset.y + 2,
                targetPosition.z + offset.z + distance
            )
            lookAtPosition = targetPosition.simd + offset.simd
        }

        // Apply framerate-independent smoothing
        let currentTime = CFAbsoluteTimeGetCurrent()
        let deltaTime = Float(currentTime - lastUpdateTime)
        lastUpdateTime = currentTime

        let smoothing = configuration.smoothing
        if smoothing > 0 && deltaTime > 0 && deltaTime < 1.0 {
            // Use exponential smoothing that's framerate-independent
            // smoothing represents how much to retain per frame at 60fps
            // We compute the equivalent blend factor for the actual deltaTime
            let smoothFactor = 1.0 - pow(smoothing, deltaTime * 60.0)
            let currentPos = camera.position
            camera.position = simd_mix(currentPos, cameraPosition, SIMD3(repeating: smoothFactor))
        } else {
            camera.position = cameraPosition
        }

        // Make camera look at target
        camera.look(at: lookAtPosition, from: camera.position, relativeTo: nil)

        // Apply pitch adjustment
        if abs(pitch) > 0.001 {
            let pitchRotation = simd_quatf(angle: pitch, axis: SIMD3(1, 0, 0))
            camera.orientation = camera.orientation * pitchRotation
        }
    }

    private func extractTransform(from entityState: WorldSnapshot.EntityState) -> SimTransform? {
        for component in entityState.components {
            if component.identifier.rawValue == "entity.transform" {
                let data = Data(component.payload.bytes)
                if let decoded = try? jsonDecoder.decode(TransformPayload.self, from: data) {
                    return decoded.transform
                }
            }
        }
        return nil
    }
}
#endif
