import Foundation
import Testing
@testable import NumenDSL
import NumenCore
import NumenNetwork
import NumenSimulation

/// Thread-safe wrapper for mutable values in Sendable closures.
final class LockedValue<T>: @unchecked Sendable {
    private var value: T
    private let lock = NSLock()

    init(_ value: T) {
        self.value = value
    }

    func get() -> T {
        lock.lock()
        defer { lock.unlock() }
        return value
    }

    func set(_ newValue: T) {
        lock.lock()
        defer { lock.unlock() }
        value = newValue
    }
}

@Suite("NumenDSL Core Tests")
struct NumenDSLTests {

    @Test("Scene compiles with basic primitives")
    func sceneCompilesWithPrimitives() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
            Box(size: 0.5, color: .red)
            Ground(size: 10)
        }

        let compiled = scene.compile()

        #expect(compiled.entities.count == 3)
        #expect(compiled.configuration.tickRate == 60) // default
    }

    @Test("Scene modifiers apply correctly")
    func sceneModifiersApply() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
        }
        .tickRate(30)
        .authority(.hostAuthority)

        let compiled = scene.compile()

        #expect(compiled.configuration.tickRate == 30)
        #expect(compiled.configuration.authority == .hostAuthority)
    }

    @Test("Position modifier sets transform")
    func positionModifierSetsTransform() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
                .position(x: 1, y: 2, z: 3)
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!

        #expect(entity.transform.position.x == 1)
        #expect(entity.transform.position.y == 2)
        #expect(entity.transform.position.z == 3)
    }

    @Test("Scale modifier sets transform")
    func scaleModifierSetsTransform() {
        let scene = NumenScene {
            Box(size: 1, color: .red)
                .scale(2.0)
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!

        #expect(entity.transform.scale.x == 2)
        #expect(entity.transform.scale.y == 2)
        #expect(entity.transform.scale.z == 2)
    }

    @Test("Multiple modifiers chain correctly")
    func multipleModifiersChain() {
        let scene = NumenScene {
            Sphere(radius: 0.5, color: .white)
                .position(y: 1)
                .scale(0.5)
                .color(.green)
                .opacity(0.8)
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!

        #expect(entity.transform.position.y == 1)
        #expect(entity.transform.scale.x == 0.5)
        #expect(entity.modifiers.opacity == 0.8)

        if case .color(let color) = entity.modifiers.material {
            #expect(color.green == 1.0)
        } else {
            Issue.record("Expected color material")
        }
    }

    @Test("Empty scene compiles")
    func emptySceneCompiles() {
        let scene = NumenScene {
            // Empty
        }

        let compiled = scene.compile()
        #expect(compiled.entities.isEmpty)
    }

    @Test("Box with dimensions creates correct primitive")
    func boxWithDimensionsWorks() {
        let scene = NumenScene {
            Box(width: 1, height: 2, depth: 3, color: .blue)
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!

        if case .box3D(let w, let h, let d, _) = entity.primitive {
            #expect(w == 1)
            #expect(h == 2)
            #expect(d == 3)
        } else {
            Issue.record("Expected box3D primitive")
        }
    }

    @Test("Model primitive stores name")
    func modelStoresName() {
        let scene = NumenScene {
            Model(named: "spaceship")
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!

        if case .model(let name) = entity.primitive {
            #expect(name == "spaceship")
        } else {
            Issue.record("Expected model primitive")
        }
    }

    @Test("Engine configuration builds correctly")
    func engineConfigurationBuilds() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
        }
        .tickRate(120)
        .authority(.dedicatedServer)
        .interpolationDelay(4)

        let config = scene.buildConfiguration()

        #expect(config.simulation.ticksPerSecond == 120)
        #expect(config.networking.authorityMode == .dedicatedServer)
        #expect(config.simulation.interpolationDelayTicks == 4)
    }
}

@Suite("Result Builder Tests")
struct ResultBuilderTests {

    @Test("Conditional content with if")
    func conditionalWithIf() {
        let showSphere = true

        let scene = NumenScene {
            if showSphere {
                Sphere(radius: 0.2, color: .blue)
            }
        }

        let compiled = scene.compile()
        #expect(compiled.entities.count == 1)
    }

    @Test("Conditional content with if-else")
    func conditionalWithIfElse() {
        let useSphere = false

        let scene = NumenScene {
            if useSphere {
                Sphere(radius: 0.2, color: .blue)
            } else {
                Box(size: 0.5, color: .red)
            }
        }

        let compiled = scene.compile()
        #expect(compiled.entities.count == 1)

        if case .box(_, _) = compiled.entities.first!.primitive {
            // Expected
        } else {
            Issue.record("Expected box primitive")
        }
    }
}

@Suite("Simulation Modifier Tests")
struct SimulationModifierTests {

    @Test(".simulatable() enables simulation")
    func simulatableEnablesSimulation() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
                .simulatable()
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!

        #expect(entity.modifiers.simulation != nil)
        #expect(entity.modifiers.simulation?.isSimulated == true)
    }

    @Test(".velocity() sets initial velocity")
    func velocitySetsInitialVelocity() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
                .simulatable()
                .velocity(x: 1, y: 2, z: 3)
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!
        let sim = entity.modifiers.simulation!

        #expect(sim.initialVelocity.x == 1)
        #expect(sim.initialVelocity.y == 2)
        #expect(sim.initialVelocity.z == 3)
    }

    @Test(".mass() sets entity mass")
    func massSetsEntityMass() {
        let scene = NumenScene {
            Box(size: 1, color: .red)
                .simulatable()
                .mass(5.0)
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!

        #expect(entity.modifiers.simulation?.mass == 5.0)
    }

    @Test(".collider() sets collision shape")
    func colliderSetsCollisionShape() {
        let scene = NumenScene {
            Sphere(radius: 0.5, color: .blue)
                .simulatable()
                .collider(.sphere(radius: 0.5))
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!

        if case .sphere(let radius) = entity.modifiers.simulation?.collider {
            #expect(radius == 0.5)
        } else {
            Issue.record("Expected sphere collider")
        }
    }

    @Test(".collider() with isTrigger")
    func colliderWithTrigger() {
        let scene = NumenScene {
            Box(size: 1, color: .yellow)
                .simulatable()
                .collider(.box(size: 1), isTrigger: true)
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!

        #expect(entity.modifiers.simulation?.isTrigger == true)
    }

    @Test(".speed() sets max speed")
    func speedSetsMaxSpeed() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
                .simulatable()
                .speed(10.0)
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!

        #expect(entity.modifiers.simulation?.maxSpeed == 10.0)
    }

    @Test(".acceleration() sets acceleration rate")
    func accelerationSetsRate() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
                .simulatable()
                .acceleration(5.0)
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!

        #expect(entity.modifiers.simulation?.acceleration == 5.0)
    }

    @Test(".drag() sets velocity damping")
    func dragSetsDamping() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
                .simulatable()
                .drag(0.5)
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!

        #expect(entity.modifiers.simulation?.drag == 0.5)
    }

    @Test(".restitution() sets bounciness")
    func restitutionSetsBounciness() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
                .simulatable()
                .restitution(0.8)
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!

        #expect(entity.modifiers.simulation?.restitution == 0.8)
    }

    @Test(".friction() sets surface friction")
    func frictionSetsSurfaceFriction() {
        let scene = NumenScene {
            Box(size: 1, color: .red)
                .simulatable()
                .friction(0.2)
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!

        #expect(entity.modifiers.simulation?.friction == 0.2)
    }

    @Test("Multiple simulation modifiers chain correctly")
    func multipleSimulationModifiersChain() {
        let scene = NumenScene {
            Sphere(radius: 0.3, color: .green)
                .position(y: 1)
                .simulatable()
                .mass(2.0)
                .speed(8.0)
                .collider(.sphere(radius: 0.3))
                .drag(0.1)
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!
        let sim = entity.modifiers.simulation!

        #expect(sim.isSimulated == true)
        #expect(sim.mass == 2.0)
        #expect(sim.maxSpeed == 8.0)
        #expect(sim.drag == 0.1)
        #expect(entity.transform.position.y == 1)

        if case .sphere(let radius) = sim.collider {
            #expect(radius == 0.3)
        } else {
            Issue.record("Expected sphere collider")
        }
    }

    @Test("Entity without .simulatable() has no simulation modifiers")
    func entityWithoutSimulatableHasNoSimulation() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
                .position(y: 1)
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!

        #expect(entity.modifiers.simulation == nil)
    }

    @Test(".onTick() registers callback")
    func onTickRegistersCallback() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
                .simulatable()
                .onTick { _ in
                    // callback body
                }
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!

        #expect(entity.modifiers.simulation?.tickCallbackID != nil)
    }

    @Test("Scene-level .onTick() registers callback")
    func sceneOnTickRegistersCallback() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
        }
        .onTick { _ in
            // scene tick callback
        }

        let compiled = scene.compile()

        #expect(compiled.sceneTickCallbackID != nil)
    }

    @Test("TickCallbackRegistry stores and retrieves callbacks")
    func tickCallbackRegistryWorks() {
        let registry = TickCallbackRegistry.shared

        // Use a class to track execution since closures need to be Sendable
        final class CallbackTracker: @unchecked Sendable {
            var executed = false
        }
        let tracker = CallbackTracker()

        let id = registry.register { _ in
            tracker.executed = true
        }

        let context = EntityTickContext(
            entityID: EntityID(rawValue: 1),
            tick: Tick(rawValue: 1),
            deltaTime: 1.0 / 60.0
        )

        registry.executeEntityCallbacks(context: context, callbackID: id)

        #expect(tracker.executed == true)
    }

    @Test("SceneTickContext query methods return empty without provider")
    func sceneTickContextQueriesWithoutProvider() {
        let context = SceneTickContext(
            tick: Tick(rawValue: 1),
            deltaTime: 1.0 / 60.0,
            entityCount: 5
        )

        // Without a world query provider, queries return empty/nil
        #expect(context.entities(near: .zero, radius: 10).isEmpty)
        #expect(context.entity(EntityID(rawValue: 1)) == nil)
        #expect(context.raycast(from: .zero, direction: .forward) == nil)
        #expect(context.allEntities.isEmpty)
    }

    @Test("EntityQueryResult computes distance correctly")
    func entityQueryResultDistance() {
        let result = EntityQueryResult(
            id: EntityID(rawValue: 1),
            position: SimVec3(x: 3, y: 0, z: 4)
        )

        // Distance from (3,0,4) to origin should be 5
        let distance = result.distance(to: .zero)
        #expect(abs(distance - 5.0) < 0.001)
    }
}

@Suite("Input Modifier Tests")
struct InputModifierTests {

    @Test(".controllable() sets controller")
    func controllableSetsController() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
                .simulatable()
                .controllable(by: .local)
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!

        #expect(entity.modifiers.input?.controller == .local)
    }

    @Test(".onInput() registers direction callback")
    func onInputRegistersDirectionCallback() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
                .simulatable()
                .controllable(by: .local)
                .onInput(.wasd) { _ in }
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!

        #expect(entity.modifiers.input?.bindings.bindings.count == 1)
        #expect(entity.modifiers.input?.bindings.bindings.first?.inputType == .wasd)
    }

    @Test(".onKey() registers key callback")
    func onKeyRegistersKeyCallback() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
                .simulatable()
                .controllable(by: .local)
                .onKey(.space) { _ in }
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!

        #expect(entity.modifiers.input?.bindings.bindings.count == 1)
        if case .key(let key) = entity.modifiers.input?.bindings.bindings.first?.inputType {
            #expect(key == .space)
        } else {
            Issue.record("Expected key binding")
        }
    }

    @Test("Multiple input bindings chain correctly")
    func multipleInputBindingsChain() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
                .simulatable()
                .controllable(by: .local)
                .onInput(.wasd) { _ in }
                .onKey(.space) { _ in }
                .onInput(.look) { _ in }
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!

        #expect(entity.modifiers.input?.bindings.bindings.count == 3)
    }

    @Test("DirectionInput properties work correctly")
    func directionInputProperties() {
        let input = DirectionInput(x: 0.6, y: 0.8)

        #expect(abs(input.magnitude - 1.0) < 0.001)
        #expect(input.isActive == true)
        #expect(input.asSimVec3.x == 0.6)
        #expect(input.asSimVec3.z == 0.8)
    }

    @Test("InputCommands helpers create correct intents")
    func inputCommandsHelpers() {
        let direction = DirectionInput(x: 1.5, y: -0.5) // Out of range
        let movement = InputCommands.move(direction)

        // Should be clamped
        #expect(movement.x == 1.0)
        #expect(movement.y == -0.5)

        let jump = InputCommands.jump()
        #expect(jump.action == .jump)

        let primary = InputCommands.primaryAction()
        #expect(primary.action == .primary)
    }

    @Test("InputCallbackRegistry executes callbacks")
    func inputCallbackRegistryExecutes() {
        let registry = InputCallbackRegistry.shared

        final class CallbackTracker: @unchecked Sendable {
            var directionReceived: DirectionInput?
            var keyPressed: Bool?
        }
        let tracker = CallbackTracker()

        let directionID = registry.registerDirectionCallback { input in
            tracker.directionReceived = input
        }

        let keyID = registry.registerKeyCallback { pressed in
            tracker.keyPressed = pressed
        }

        registry.executeDirectionCallback(id: directionID, input: DirectionInput(x: 0.5, y: -0.5))
        registry.executeKeyCallback(id: keyID, pressed: true)

        #expect(tracker.directionReceived?.x == 0.5)
        #expect(tracker.directionReceived?.y == -0.5)
        #expect(tracker.keyPressed == true)
    }
}

@Suite("Entity Descriptor Converter Tests")
struct EntityDescriptorConverterTests {
    @Test("Converts basic entity descriptor to EntityState")
    func convertsBasicDescriptor() {
        let converter = EntityDescriptorConverter()

        var descriptor = EntityDescriptor(primitive: .sphere(radius: 0.5, color: .blue))
        descriptor.transform.position = SimVec3(x: 1, y: 2, z: 3)

        let state = converter.convert(descriptor)

        #expect(state.id == descriptor.id)
        #expect(state.transform.position.x == 1)
        #expect(state.transform.position.y == 2)
        #expect(state.transform.position.z == 3)
    }

    @Test("Converts simulatable entity with physics")
    func convertsSimulatableEntity() {
        let converter = EntityDescriptorConverter()

        var descriptor = EntityDescriptor(primitive: .sphere(radius: 0.5, color: .blue))
        descriptor.modifiers.simulation = SimulationModifiers()
        descriptor.modifiers.simulation?.isSimulated = true
        descriptor.modifiers.simulation?.initialVelocity = SimVec3(x: 1, y: 0, z: 0)
        descriptor.modifiers.simulation?.drag = 0.5
        descriptor.modifiers.simulation?.maxSpeed = 10

        let state = converter.convert(descriptor)

        #expect(state.kinematics.linearVelocity.x == 1)
        #expect(state.kinematics.damping == 0.5)
        #expect(state.kinematics.maxSpeedOverride == 10)
        #expect(state.flags.contains(.isDynamic))
    }

    @Test("Converts entity with collider")
    func convertsEntityWithCollider() {
        let converter = EntityDescriptorConverter()

        var descriptor = EntityDescriptor(primitive: .box(size: 1, color: .red))
        descriptor.modifiers.simulation = SimulationModifiers()
        descriptor.modifiers.simulation?.isSimulated = true
        descriptor.modifiers.simulation?.collider = .sphere(radius: 0.5)

        let state = converter.convert(descriptor)

        #expect(state.collision != nil)
        #expect(state.collision?.halfExtents.x == 0.5)
    }

    @Test("Visual-only entity has no dynamic flag")
    func visualOnlyEntityNoDynamic() {
        let converter = EntityDescriptorConverter()

        let descriptor = EntityDescriptor(primitive: .sphere(radius: 0.5, color: .blue))

        let state = converter.convert(descriptor)

        #expect(!state.flags.contains(.isDynamic))
        #expect(state.flags.contains(.isVisible))
    }

    @Test("Batch converts simulatable entities from scene")
    func batchConvertsSimulatableEntities() {
        let converter = EntityDescriptorConverter()

        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
                .simulatable()
            Box(size: 0.5, color: .red)
                // Not simulatable
            Sphere(radius: 0.3, color: .green)
                .simulatable()
        }

        let compiled = scene.compile()
        let states = converter.convertSimulatableEntities(from: compiled)

        #expect(states.count == 2) // Only simulatable ones
    }
}

@Suite("Input Bridge Tests")
struct InputBridgeTests {

    @Test("InputBridge processes keyboard direction input")
    @MainActor
    func inputBridgeProcessesKeyboardDirection() async {
        let bridge = InputBridge()

        final class DirectionTracker: @unchecked Sendable {
            var lastDirection: DirectionInput?
        }
        let tracker = DirectionTracker()

        // Register a WASD callback
        let callbackID = InputCallbackRegistry.shared.registerDirectionCallback { input in
            tracker.lastDirection = input
        }

        let bindings = InputBindings(bindings: [
            InputBindings.InputBinding(inputType: .wasd, callbackID: callbackID)
        ])

        bridge.registerBindings(for: EntityID(rawValue: 1), bindings: bindings, controller: .local)

        // Simulate pressing W
        bridge.handleKeyboardEvent(key: .w, pressed: true)

        #expect(tracker.lastDirection?.y == 1.0)
        #expect(tracker.lastDirection?.x == 0.0)
    }

    @Test("InputBridge generates command payload from direction")
    @MainActor
    func inputBridgeGeneratesCommandPayload() async {
        let bridge = InputBridge()

        // Set movement direction
        bridge.setMovement(DirectionInput(x: 0.5, y: 0.8))

        let payload = bridge.generateCommandPayload()

        #expect(payload != nil)
        // After generating, direction state should be checked but not cleared
        // (direction persists, only actions are cleared)
    }

    @Test("InputBridge accumulates WASD direction correctly")
    @MainActor
    func inputBridgeAccumulatesWASDDirection() async {
        let bridge = InputBridge()

        // Press W and D simultaneously
        bridge.handleKeyboardEvent(key: .w, pressed: true)
        bridge.handleKeyboardEvent(key: .d, pressed: true)

        // Get direction via callback
        final class DirectionTracker: @unchecked Sendable {
            var lastDirection: DirectionInput?
        }
        let tracker = DirectionTracker()

        let callbackID = InputCallbackRegistry.shared.registerDirectionCallback { input in
            tracker.lastDirection = input
        }

        let bindings = InputBindings(bindings: [
            InputBindings.InputBinding(inputType: .wasd, callbackID: callbackID)
        ])

        bridge.registerBindings(for: EntityID(rawValue: 1), bindings: bindings, controller: .local)

        // Process another key event to trigger callback with accumulated state
        bridge.handleKeyboardEvent(key: .w, pressed: true)

        // Should be normalized diagonal
        #expect(tracker.lastDirection != nil)
        if let dir = tracker.lastDirection {
            let magnitude = (dir.x * dir.x + dir.y * dir.y).squareRoot()
            #expect(abs(magnitude - 1.0) < 0.01)
        }
    }

    @Test("InputBridge resets state correctly")
    @MainActor
    func inputBridgeResets() async {
        let bridge = InputBridge()

        bridge.setMovement(DirectionInput(x: 1, y: 0))
        bridge.queueAction(.jump)

        bridge.reset()

        // After reset, no command should be generated
        let payload = bridge.generateCommandPayload()
        #expect(payload == nil)
    }

    @Test("InputBridge processes multi-key input")
    @MainActor
    func inputBridgeProcessesMultiKey() async {
        let bridge = InputBridge()

        final class KeysTracker: @unchecked Sendable {
            var lastInput: KeysInput?
        }
        let tracker = KeysTracker()

        // Register a multi-key callback for W and Space
        let callbackID = InputCallbackRegistry.shared.registerKeysCallback { input in
            tracker.lastInput = input
        }

        let bindings = InputBindings(bindings: [
            InputBindings.InputBinding(inputType: .keys([.w, .space]), callbackID: callbackID)
        ])

        bridge.registerBindings(for: EntityID(rawValue: 1), bindings: bindings, controller: .local)

        // Press W
        bridge.handleKeyboardEvent(key: .w, pressed: true)

        #expect(tracker.lastInput != nil)
        #expect(tracker.lastInput?.isPressed(.w) == true)
        #expect(tracker.lastInput?.isPressed(.space) == false)

        // Press Space
        bridge.handleKeyboardEvent(key: .space, pressed: true)

        #expect(tracker.lastInput?.isPressed(.w) == true)
        #expect(tracker.lastInput?.isPressed(.space) == true)

        // Release W
        bridge.handleKeyboardEvent(key: .w, pressed: false)

        #expect(tracker.lastInput?.isPressed(.w) == false)
        #expect(tracker.lastInput?.isPressed(.space) == true)
    }

    @Test("InputBridge processes tap gesture")
    @MainActor
    func inputBridgeProcessesTap() async {
        let bridge = InputBridge()

        final class TapTracker: @unchecked Sendable {
            var lastTap: TapInput?
        }
        let tracker = TapTracker()

        let callbackID = InputCallbackRegistry.shared.registerTapCallback { input in
            tracker.lastTap = input
        }

        let bindings = InputBindings(bindings: [
            InputBindings.InputBinding(inputType: .tap, callbackID: callbackID)
        ])

        bridge.registerBindings(for: EntityID(rawValue: 1), bindings: bindings, controller: .local)

        bridge.processTap(location: SimVec3(x: 100, y: 0, z: 200), screenX: 100, screenY: 200)

        #expect(tracker.lastTap != nil)
        #expect(tracker.lastTap?.screenPosition.x == 100)
        #expect(tracker.lastTap?.screenPosition.y == 200)
    }

    @Test("InputBridge processes drag gesture")
    @MainActor
    func inputBridgeProcessesDrag() async {
        let bridge = InputBridge()

        final class DragTracker: @unchecked Sendable {
            var lastDrag: DragInput?
        }
        let tracker = DragTracker()

        let callbackID = InputCallbackRegistry.shared.registerDragCallback { input in
            tracker.lastDrag = input
        }

        let bindings = InputBindings(bindings: [
            InputBindings.InputBinding(inputType: .drag, callbackID: callbackID)
        ])

        bridge.registerBindings(for: EntityID(rawValue: 1), bindings: bindings, controller: .local)

        bridge.processDrag(
            delta: DirectionInput(x: 50, y: -30),
            velocity: DirectionInput(x: 100, y: -60),
            phase: .changed
        )

        #expect(tracker.lastDrag != nil)
        #expect(tracker.lastDrag?.delta.x == 50)
        #expect(tracker.lastDrag?.delta.y == -30)
        #expect(tracker.lastDrag?.phase == .changed)
    }

    @Test(".onKeys() registers multi-key callback")
    func onKeysRegistersCallback() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
                .simulatable()
                .controllable(by: .local)
                .onKeys([.w, .a, .s, .d]) { _ in }
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!

        #expect(entity.modifiers.input?.bindings.bindings.count == 1)
        if case .keys(let keys) = entity.modifiers.input?.bindings.bindings.first?.inputType {
            #expect(keys.count == 4)
            #expect(keys.contains(.w))
            #expect(keys.contains(.d))
        } else {
            Issue.record("Expected keys binding")
        }
    }

    @Test(".onTap() registers tap callback")
    func onTapRegistersCallback() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
                .simulatable()
                .onTap { _ in }
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!

        #expect(entity.modifiers.input?.bindings.bindings.count == 1)
        if case .tap = entity.modifiers.input?.bindings.bindings.first?.inputType {
            // Success
        } else {
            Issue.record("Expected tap binding")
        }
    }

    @Test(".onDrag() registers drag callback")
    func onDragRegistersCallback() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
                .simulatable()
                .onDrag { _ in }
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!

        #expect(entity.modifiers.input?.bindings.bindings.count == 1)
        if case .drag = entity.modifiers.input?.bindings.bindings.first?.inputType {
            // Success
        } else {
            Issue.record("Expected drag binding")
        }
    }
}

@Suite("Network Modifier Tests")
struct NetworkModifierTests {

    @Test(".networked() enables network sync")
    func networkedEnablesSync() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
                .simulatable()
                .networked()
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!

        #expect(entity.modifiers.network?.isNetworked == true)
    }

    @Test(".authoritative() sets server authority")
    func authoritativeSetsServerAuthority() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
                .simulatable()
                .networked()
                .authoritative()
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!

        #expect(entity.modifiers.network?.authority == .server)
    }

    @Test(".owned(by:) sets player authority")
    func ownedSetsPlayerAuthority() {
        let playerID = PlayerID(rawValue: 42)

        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
                .simulatable()
                .networked()
                .owned(by: playerID)
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!

        if case .player(let id) = entity.modifiers.network?.authority {
            #expect(id == playerID)
        } else {
            Issue.record("Expected player authority")
        }
    }

    @Test(".shared() sets shared authority")
    func sharedSetsSharedAuthority() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
                .simulatable()
                .networked()
                .shared()
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!

        #expect(entity.modifiers.network?.authority == .shared)
    }

    @Test(".predicted() enables client-side prediction")
    func predictedEnablesPrediction() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
                .simulatable()
                .networked()
                .predicted()
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!

        #expect(entity.modifiers.network?.predictionMode == .predicted)
    }

    @Test(".interpolated() enables interpolation with default delay")
    func interpolatedEnablesInterpolation() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
                .simulatable()
                .networked()
                .interpolated()
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!

        if case .interpolated(let delay) = entity.modifiers.network?.predictionMode {
            #expect(delay == 0) // 0 means use scene default
        } else {
            Issue.record("Expected interpolated prediction mode")
        }
    }

    @Test(".interpolated(delay:) sets custom delay")
    func interpolatedWithCustomDelay() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
                .simulatable()
                .networked()
                .interpolated(delay: 3)
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!

        if case .interpolated(let delay) = entity.modifiers.network?.predictionMode {
            #expect(delay == 3)
        } else {
            Issue.record("Expected interpolated prediction mode")
        }
    }

    @Test(".syncRate() sets sync frequency")
    func syncRateSetsFrequency() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
                .simulatable()
                .networked()
                .syncRate(5)
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!

        #expect(entity.modifiers.network?.syncConfig.syncRate == 5)
    }

    @Test(".relevance(distance:) sets LOD culling distance")
    func relevanceSetsDistance() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
                .simulatable()
                .networked()
                .relevance(distance: 100)
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!

        #expect(entity.modifiers.network?.syncConfig.relevanceDistance == 100)
    }

    @Test(".reliable() marks updates as reliable")
    func reliableSetsFlag() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
                .simulatable()
                .networked()
                .reliable()
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!

        #expect(entity.modifiers.network?.syncConfig.isReliable == true)
    }

    @Test(".snapshotPriority() sets bandwidth priority")
    func snapshotPrioritySetsPriority() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
                .simulatable()
                .networked()
                .snapshotPriority(200)
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!

        #expect(entity.modifiers.network?.syncConfig.priority == 200)
    }

    @Test("Multiple network modifiers chain correctly")
    func multipleNetworkModifiersChain() {
        let playerID = PlayerID(rawValue: 42)

        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
                .simulatable()
                .networked()
                .owned(by: playerID)
                .predicted()
                .syncRate(2)
                .reliable()
                .snapshotPriority(255)
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!
        let network = entity.modifiers.network!

        #expect(network.isNetworked == true)
        if case .player(let id) = network.authority {
            #expect(id == playerID)
        } else {
            Issue.record("Expected player authority")
        }
        #expect(network.predictionMode == PredictionMode.predicted)
        #expect(network.syncConfig.syncRate == 2)
        #expect(network.syncConfig.isReliable == true)
        #expect(network.syncConfig.priority == 255)
    }

    @Test("Scene network event callbacks register")
    func sceneNetworkCallbacksRegister() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
        }
        .onNetworkJoin { _ in }
        .onNetworkLeave { _ in }
        .onNetworkSync { }

        let compiled = scene.compile()

        #expect(compiled.networkCallbacks?.onJoinCallbackID != nil)
        #expect(compiled.networkCallbacks?.onLeaveCallbackID != nil)
        #expect(compiled.networkCallbacks?.onSyncCallbackID != nil)
    }

    @Test("Network modifiers convert to EntityState flags")
    func networkModifiersConvertToFlags() {
        let converter = EntityDescriptorConverter()

        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
                .simulatable()
                .networked()
                .authoritative()
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!
        let state = converter.convert(entity)

        #expect(state.flags.contains(.isAuthoritative))
    }

    @Test("Player-owned network entity sets controllingPlayer")
    func playerOwnedSetsControllingPlayer() {
        let converter = EntityDescriptorConverter()
        let playerID = PlayerID(rawValue: 42)

        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
                .simulatable()
                .networked()
                .owned(by: playerID)
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!
        let state = converter.convert(entity)

        #expect(state.controllingPlayer == playerID)
        #expect(state.flags.contains(EntityState.GameplayFlags.isPlayerControlled))
    }
}

// MARK: - Visual Modifier Tests (10.5)

@Suite("Visual Modifier Tests")
struct VisualModifierTests {

    @Test(".material(pbr:) sets PBR material")
    func pbrMaterialSets() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .white)
                .material(pbr: .gold, roughness: 0.3, metallic: 0.9)
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!

        #expect(entity.modifiers.visual?.pbrMaterial != nil)
        #expect(entity.modifiers.visual?.pbrMaterial?.roughness == 0.3)
        #expect(entity.modifiers.visual?.pbrMaterial?.metallic == 0.9)
    }

    @Test(".unlit() enables unlit material")
    func unlitEnables() {
        let scene = NumenScene {
            Box(size: 0.5, color: .cyan)
                .unlit()
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!

        #expect(entity.modifiers.visual?.isUnlit == true)
    }

    @Test(".texture(named:) stores texture name")
    func textureNamedStores() {
        let scene = NumenScene {
            Box(size: 0.5, color: .white)
                .texture(named: "brick_diffuse")
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!

        #expect(entity.modifiers.visual?.textureName == "brick_diffuse")
    }

    @Test(".animation(.rotate) adds rotation animation")
    func rotateAnimationAdds() {
        let scene = NumenScene {
            Box(size: 0.5, color: .gold)
                .animation(.rotate(speed: 1.0, axis: .y))
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!

        #expect(entity.modifiers.visual?.animations.count == 1)
        if case .rotate(let speed, let axis) = entity.modifiers.visual?.animations.first {
            #expect(speed == 1.0)
            #expect(axis == .y)
        } else {
            Issue.record("Expected rotate animation")
        }
    }

    @Test(".animation(.bob) adds bob animation")
    func bobAnimationAdds() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .gold)
                .animation(.bob(height: 0.2, speed: 2.0))
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!

        #expect(entity.modifiers.visual?.animations.count == 1)
        if case .bob(let height, let speed) = entity.modifiers.visual?.animations.first {
            #expect(height == 0.2)
            #expect(speed == 2.0)
        } else {
            Issue.record("Expected bob animation")
        }
    }

    @Test(".animation(.pulse) adds pulse animation")
    func pulseAnimationAdds() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .red)
                .animation(.pulse(scale: 1.2, speed: 0.5))
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!

        #expect(entity.modifiers.visual?.animations.count == 1)
        if case .pulse(let scale, let speed) = entity.modifiers.visual?.animations.first {
            #expect(scale == 1.2)
            #expect(speed == 0.5)
        } else {
            Issue.record("Expected pulse animation")
        }
    }

    @Test("Multiple animations can be chained")
    func multipleAnimationsChain() {
        let scene = NumenScene {
            Box(size: 0.3, color: .gold)
                .animation(.bob(height: 0.1, speed: 1.0))
                .animation(.rotate(speed: 0.5, axis: .y))
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!

        #expect(entity.modifiers.visual?.animations.count == 2)
    }

    @Test(".highlight() adds highlight effect")
    func highlightAdds() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
                .highlight(color: .yellow, intensity: 0.8)
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!

        #expect(entity.modifiers.visual?.highlight != nil)
        #expect(entity.modifiers.visual?.highlight?.color == .yellow)
        #expect(entity.modifiers.visual?.highlight?.intensity == 0.8)
    }

    @Test(".outline() adds outline effect")
    func outlineAdds() {
        let scene = NumenScene {
            Box(size: 0.5, color: .blue)
                .outline(color: .white, width: 0.05)
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!

        #expect(entity.modifiers.visual?.outline != nil)
        #expect(entity.modifiers.visual?.outline?.color == .white)
        #expect(entity.modifiers.visual?.outline?.width == 0.05)
    }

    @Test(".glow() adds glow effect")
    func glowAdds() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .cyan)
                .glow(color: .cyan, intensity: 1.5)
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!

        #expect(entity.modifiers.visual?.glow != nil)
        #expect(entity.modifiers.visual?.glow?.color == .cyan)
        #expect(entity.modifiers.visual?.glow?.intensity == 1.5)
    }

    @Test(".visible() controls visibility")
    func visibleControls() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .red)
                .visible(false)
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!

        #expect(entity.modifiers.visual?.isVisible == false)
    }

    @Test(".billboard() enables billboard mode")
    func billboardEnables() {
        let scene = NumenScene {
            Box(size: 0.1, color: .white)
                .billboard()
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!

        #expect(entity.modifiers.visual?.isBillboard == true)
    }

    @Test(".shadow() configures shadow")
    func shadowConfigures() {
        let scene = NumenScene {
            Sphere(radius: 0.5, color: .gray)
                .shadow(.castsOnly)
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!

        #expect(entity.modifiers.visual?.shadow?.castsShadow == true)
        #expect(entity.modifiers.visual?.shadow?.receivesShadow == false)
    }

    @Test(".showCollider() enables collider debug visual")
    func showColliderEnables() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
                .simulatable()
                .showCollider()
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!

        #expect(entity.modifiers.visual?.debugVisuals.contains(.collider) == true)
    }

    @Test(".showVelocity() enables velocity debug visual")
    func showVelocityEnables() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
                .simulatable()
                .showVelocity()
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!

        #expect(entity.modifiers.visual?.debugVisuals.contains(.velocity) == true)
    }

    @Test(".showPath() enables path debug visual")
    func showPathEnables() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
                .simulatable()
                .showPath()
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!

        #expect(entity.modifiers.visual?.debugVisuals.contains(.path) == true)
    }

    @Test(".showLabel() enables label debug visual")
    func showLabelEnables() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
                .showLabel()
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!

        #expect(entity.modifiers.visual?.debugVisuals.contains(.label) == true)
    }

    @Test(".debugVisuals() sets multiple debug options")
    func debugVisualsMultiple() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
                .simulatable()
                .debugVisuals([.collider, .velocity, .label])
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!

        #expect(entity.modifiers.visual?.debugVisuals.contains(.collider) == true)
        #expect(entity.modifiers.visual?.debugVisuals.contains(.velocity) == true)
        #expect(entity.modifiers.visual?.debugVisuals.contains(.label) == true)
        #expect(entity.modifiers.visual?.debugVisuals.contains(.path) == false)
    }

    @Test("Visual modifiers chain with other modifiers")
    func visualModifiersChainWithOthers() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
                .position(y: 1)
                .simulatable()
                .material(pbr: .gold, roughness: 0.2, metallic: 0.8)
                .animation(.rotate(speed: 1, axis: .y))
                .highlight(color: .yellow)
                .showCollider()
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!

        // Transform
        #expect(entity.transform.position.y == 1)

        // Simulation
        #expect(entity.modifiers.simulation?.isSimulated == true)

        // Visual
        #expect(entity.modifiers.visual?.pbrMaterial != nil)
        #expect(entity.modifiers.visual?.animations.count == 1)
        #expect(entity.modifiers.visual?.highlight != nil)
        #expect(entity.modifiers.visual?.debugVisuals.contains(.collider) == true)
    }

    @Test("RotationAxis.custom creates correct vector")
    func rotationAxisCustom() {
        let axis = RotationAxis.custom(x: 1, y: 1, z: 0)
        let vec = axis.vector

        #expect(vec.x == 1)
        #expect(vec.y == 1)
        #expect(vec.z == 0)
    }
}

// MARK: - Lifecycle Modifier Tests (10.6)

@Suite("Lifecycle Modifier Tests")
struct LifecycleModifierTests {

    @Test(".tag() sets entity tag")
    func tagSetsTag() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
                .tag("player")
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!

        #expect(entity.modifiers.lifecycle?.tag == "player")
    }

    @Test(".onSpawn() registers spawn callback")
    func onSpawnRegisters() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
                .onSpawn { context in
                    // Callback is registered and can access context
                    _ = context.entityID
                    _ = context.position
                }
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!

        #expect(entity.modifiers.lifecycle?.onSpawnCallbackID != nil)
    }

    @Test(".onDespawn() registers despawn callback")
    func onDespawnRegisters() {
        let scene = NumenScene {
            Box(size: 0.5, color: .red)
                .onDespawn { context in
                    // Callback is registered and can access context
                    _ = context.tick
                    _ = context.position
                }
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!

        #expect(entity.modifiers.lifecycle?.onDespawnCallbackID != nil)
    }

    @Test(".onCollision() registers collision callback")
    func onCollisionRegisters() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
                .simulatable()
                .onCollision { context, info in
                    // Callback is registered - verify it can access context and info
                    _ = context.entityID
                    _ = info.otherEntityID
                }
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!

        #expect(entity.modifiers.lifecycle?.onCollisionCallbackID != nil)
    }

    @Test(".trigger() marks entity as trigger volume")
    func triggerMarks() {
        let scene = NumenScene {
            Box(size: 1.0, color: .green)
                .simulatable()
                .trigger()
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!

        #expect(entity.modifiers.lifecycle?.isTrigger == true)
    }

    @Test(".onTriggerEnter() registers trigger callback and marks as trigger")
    func onTriggerEnterRegisters() {
        let scene = NumenScene {
            Box(size: 1.0, color: .gold)
                .simulatable()
                .onTriggerEnter { context, info in
                    // Callback is registered - verify it can access context and info
                    _ = context.tick
                    _ = info.eventType
                }
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!

        #expect(entity.modifiers.lifecycle?.isTrigger == true)
        #expect(entity.modifiers.lifecycle?.onTriggerEnterCallbackID != nil)
    }

    @Test(".onTriggerExit() registers exit callback")
    func onTriggerExitRegisters() {
        let scene = NumenScene {
            Box(size: 1.0, color: .cyan)
                .simulatable()
                .onTriggerExit { context, info in
                    // Callback is registered
                    _ = context.entityID
                    _ = info.otherEntityID
                }
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!

        #expect(entity.modifiers.lifecycle?.isTrigger == true)
        #expect(entity.modifiers.lifecycle?.onTriggerExitCallbackID != nil)
    }

    @Test("Scene .onStart() registers scene start callback")
    func sceneOnStartRegisters() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
        }
        .onStart { context in
            // Callback is registered and can execute
            _ = context.entityCount
        }

        let compiled = scene.compile()

        #expect(compiled.lifecycleCallbacks?.onStartCallbackID != nil)
    }

    @Test("Scene .onStop() registers scene stop callback")
    func sceneOnStopRegisters() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
        }
        .onStop { context in
            // Callback is registered and can execute
            _ = context.tick
        }

        let compiled = scene.compile()

        #expect(compiled.lifecycleCallbacks?.onStopCallbackID != nil)
    }

    @Test("EntityTagRegistry registers and finds entities")
    func tagRegistryWorks() {
        let registry = EntityTagRegistry.shared
        let entityID = EntityID(rawValue: 123)

        registry.register(entityID: entityID, tag: "test_player")

        #expect(registry.entityID(for: "test_player") == entityID)
        #expect(registry.tag(for: entityID) == "test_player")

        registry.unregister(entityID: entityID)

        #expect(registry.entityID(for: "test_player") == nil)
        #expect(registry.tag(for: entityID) == nil)
    }

    @Test("Lifecycle modifiers chain with other modifiers")
    func lifecycleModifiersChain() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
                .position(y: 1)
                .simulatable()
                .tag("player")
                .onSpawn { _ in }
                .onCollision { _, _ in }
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!

        // Transform
        #expect(entity.transform.position.y == 1)

        // Simulation
        #expect(entity.modifiers.simulation?.isSimulated == true)

        // Lifecycle
        #expect(entity.modifiers.lifecycle?.tag == "player")
        #expect(entity.modifiers.lifecycle?.onSpawnCallbackID != nil)
        #expect(entity.modifiers.lifecycle?.onCollisionCallbackID != nil)
    }

    @Test("SpawnContext can spawn entities from descriptor")
    func spawnContextSpawnsDescriptor() {
        let spawnedID = LockedValue<EntityID?>(nil)

        let context = SpawnContext(
            spawnHandler: { descriptor in
                spawnedID.set(descriptor.id)
                return descriptor.id
            },
            despawnHandler: { _ in true }
        )

        let descriptor = EntityDescriptor(
            primitive: .sphere(radius: 0.3, color: .red)
        )

        let result = context.spawn(descriptor)

        #expect(result == descriptor.id)
        #expect(spawnedID.get() == descriptor.id)
    }

    @Test("SpawnContext can spawn entities from content builder")
    func spawnContextSpawnsContent() {
        let spawnedPosition = LockedValue<Float?>(nil)

        let context = SpawnContext(
            spawnHandler: { descriptor in
                spawnedPosition.set(descriptor.transform.position.x)
                return descriptor.id
            },
            despawnHandler: { _ in true }
        )

        let sphere = Sphere(radius: 0.5, color: .gold)
            .position(x: 5, y: 0, z: 5)

        let result = context.spawn(sphere)

        #expect(result != nil)
        #expect(spawnedPosition.get() == 5)
    }

    @Test("SpawnContext can despawn by tag")
    func spawnContextDespawnsByTag() {
        let despawnedID = LockedValue<EntityID?>(nil)

        let entityID = EntityID(rawValue: 456)
        EntityTagRegistry.shared.register(entityID: entityID, tag: "test_coin")

        let context = SpawnContext(
            spawnHandler: { _ in nil },
            despawnHandler: { id in
                despawnedID.set(id)
                return true
            }
        )

        let result = context.despawn(tagged: "test_coin")

        #expect(result == true)
        #expect(despawnedID.get() == entityID)

        // Cleanup
        EntityTagRegistry.shared.unregister(entityID: entityID)
    }

    @Test("CollisionInfo stores all collision data")
    func collisionInfoStores() {
        let info = CollisionInfo(
            otherEntityID: EntityID(rawValue: 7),
            contactPoint: SimVec3(x: 1, y: 2, z: 3),
            normal: SimVec3(x: 0, y: 1, z: 0),
            penetrationDepth: 0.25,
            otherTag: "wall"
        )

        #expect(info.otherEntityID.rawValue == 7)
        #expect(info.contactPoint.x == 1)
        #expect(info.normal.y == 1)
        #expect(info.penetrationDepth == 0.25)
        #expect(info.otherTag == "wall")
    }

    @Test("TriggerInfo stores event type correctly")
    func triggerInfoStores() {
        let enter = TriggerInfo(eventType: .enter, otherEntityID: EntityID(rawValue: 1))
        let exit = TriggerInfo(eventType: .exit, otherEntityID: EntityID(rawValue: 2))
        let stay = TriggerInfo(eventType: .stay, otherEntityID: EntityID(rawValue: 3), otherTag: "player")

        #expect(enter.eventType == .enter)
        #expect(exit.eventType == .exit)
        #expect(stay.eventType == .stay)
        #expect(stay.otherTag == "player")
    }
}

// MARK: - Physics Constraints DSL Tests (15.1)

@Suite("Physics Constraints DSL Tests")
struct PhysicsConstraintsDSLTests {

    @Test(".hingeJoint() creates hinge joint descriptor")
    func hingeJointCreatesDescriptor() {
        @EntityRefBinding var anchor: EntityRef?

        let scene = NumenScene {
            Box(size: 1, color: .gray)
                .simulatable()
                .ref($anchor)

            Box(size: 0.5, color: .red)
                .simulatable()
                .hingeJoint(to: anchor, axis: .y)
        }

        let compiled = scene.compile()

        #expect(compiled.joints.count == 1)
        let joint = compiled.joints.first!

        if case .hinge(let axis, _) = joint.jointType {
            #expect(axis.y == 1)
        } else {
            Issue.record("Expected hinge joint")
        }
    }

    @Test(".hingeJoint() with limits creates constrained joint")
    func hingeJointWithLimits() {
        @EntityRefBinding var anchor: EntityRef?

        let scene = NumenScene {
            Box(size: 1, color: .gray)
                .simulatable()
                .ref($anchor)

            Box(size: 0.5, color: .red)
                .simulatable()
                .hingeJoint(to: anchor, axis: .y, limits: .degrees(min: -90, max: 90))
        }

        let compiled = scene.compile()
        let joint = compiled.joints.first!

        if case .hinge(_, let limits) = joint.jointType {
            #expect(limits != nil)
            #expect(limits!.min == -Float.pi / 2)
            #expect(limits!.max == Float.pi / 2)
        } else {
            Issue.record("Expected hinge joint with limits")
        }
    }

    @Test(".ballJoint() creates ball joint descriptor")
    func ballJointCreatesDescriptor() {
        @EntityRefBinding var anchor: EntityRef?

        let scene = NumenScene {
            Sphere(radius: 0.2, color: .gray)
                .simulatable()
                .ref($anchor)

            Sphere(radius: 0.3, color: .blue)
                .simulatable()
                .ballJoint(to: anchor)
        }

        let compiled = scene.compile()

        #expect(compiled.joints.count == 1)
        if case .ball = compiled.joints.first!.jointType {
            // Success
        } else {
            Issue.record("Expected ball joint")
        }
    }

    @Test(".ballJoint() with swing limit")
    func ballJointWithSwingLimit() {
        @EntityRefBinding var anchor: EntityRef?

        let scene = NumenScene {
            Sphere(radius: 0.2, color: .gray)
                .simulatable()
                .ref($anchor)

            Sphere(radius: 0.3, color: .blue)
                .simulatable()
                .ballJoint(to: anchor, swingLimitDegrees: 45)
        }

        let compiled = scene.compile()
        let joint = compiled.joints.first!

        if case .ball(let swingLimit, _) = joint.jointType {
            #expect(swingLimit != nil)
            #expect(abs(swingLimit! - Float.pi / 4) < 0.01)
        } else {
            Issue.record("Expected ball joint")
        }
    }

    @Test(".sliderJoint() creates slider joint descriptor")
    func sliderJointCreatesDescriptor() {
        @EntityRefBinding var rail: EntityRef?

        let scene = NumenScene {
            Box(size: 0.1, color: .gray)
                .simulatable()
                .ref($rail)

            Box(size: 0.3, color: .green)
                .simulatable()
                .sliderJoint(to: rail, axis: .x)
        }

        let compiled = scene.compile()

        #expect(compiled.joints.count == 1)
        if case .slider(let axis, _) = compiled.joints.first!.jointType {
            #expect(axis.x == 1)
        } else {
            Issue.record("Expected slider joint")
        }
    }

    @Test(".distanceJoint() creates distance joint descriptor")
    func distanceJointCreatesDescriptor() {
        @EntityRefBinding var anchor: EntityRef?

        let scene = NumenScene {
            Sphere(radius: 0.1, color: .gray)
                .simulatable()
                .ref($anchor)

            Sphere(radius: 0.2, color: .orange)
                .simulatable()
                .distanceJoint(to: anchor, distance: 2.0)
        }

        let compiled = scene.compile()

        #expect(compiled.joints.count == 1)
        if case .distance(let dist, _, _) = compiled.joints.first!.jointType {
            #expect(dist == 2.0)
        } else {
            Issue.record("Expected distance joint")
        }
    }

    @Test(".distanceJoint() with min/max range")
    func distanceJointWithRange() {
        @EntityRefBinding var anchor: EntityRef?

        let scene = NumenScene {
            Sphere(radius: 0.1, color: .gray)
                .simulatable()
                .ref($anchor)

            Sphere(radius: 0.2, color: .orange)
                .simulatable()
                .distanceJoint(to: anchor, minDistance: 1.0, maxDistance: 3.0)
        }

        let compiled = scene.compile()
        let joint = compiled.joints.first!

        if case .distance(_, let minDist, let maxDist) = joint.jointType {
            #expect(minDist == 1.0)
            #expect(maxDist == 3.0)
        } else {
            Issue.record("Expected distance joint with range")
        }
    }

    @Test(".springJoint() creates spring joint descriptor")
    func springJointCreatesDescriptor() {
        @EntityRefBinding var anchor: EntityRef?

        let scene = NumenScene {
            Sphere(radius: 0.1, color: .gray)
                .simulatable()
                .ref($anchor)

            Sphere(radius: 0.3, color: .yellow)
                .simulatable()
                .springJoint(to: anchor, stiffness: 100, damping: 5, restLength: 2)
        }

        let compiled = scene.compile()

        #expect(compiled.joints.count == 1)
        if case .spring(let stiffness, let damping, let restLength) = compiled.joints.first!.jointType {
            #expect(stiffness == 100)
            #expect(damping == 5)
            #expect(restLength == 2)
        } else {
            Issue.record("Expected spring joint")
        }
    }

    @Test(".fixedJoint() creates fixed joint descriptor")
    func fixedJointCreatesDescriptor() {
        @EntityRefBinding var parent: EntityRef?

        let scene = NumenScene {
            Box(size: 1, color: .gray)
                .simulatable()
                .ref($parent)

            Box(size: 0.3, color: .purple)
                .simulatable()
                .fixedJoint(to: parent)
        }

        let compiled = scene.compile()

        #expect(compiled.joints.count == 1)
        if case .fixed = compiled.joints.first!.jointType {
            // Success
        } else {
            Issue.record("Expected fixed joint")
        }
    }

    @Test(".breakable() adds break force to joint")
    func breakableAddsBreakForce() {
        @EntityRefBinding var anchor: EntityRef?

        let scene = NumenScene {
            Box(size: 1, color: .gray)
                .simulatable()
                .ref($anchor)

            Box(size: 0.5, color: .red)
                .simulatable()
                .hingeJoint(to: anchor, axis: .y)
                .breakable(force: 1000, torque: 500)
        }

        let compiled = scene.compile()
        let joint = compiled.joints.first!

        #expect(joint.breakForce == 1000)
        #expect(joint.breakTorque == 500)
    }

    @Test("Joint with nil target connects to world")
    func jointWithNilTargetConnectsToWorld() {
        let scene = NumenScene {
            Sphere(radius: 0.3, color: .blue)
                .simulatable()
                .springJoint(to: nil, stiffness: 50, damping: 2, restLength: 1)
        }

        let compiled = scene.compile()
        let joint = compiled.joints.first!

        #expect(joint.bodyA == nil)
    }

    @Test("Joint stores anchor points")
    func jointStoresAnchorPoints() {
        @EntityRefBinding var anchor: EntityRef?

        let scene = NumenScene {
            Box(size: 1, color: .gray)
                .simulatable()
                .ref($anchor)

            Box(size: 0.5, color: .red)
                .simulatable()
                .hingeJoint(
                    to: anchor,
                    axis: .y,
                    anchorA: SimVec3(x: 0, y: 0.5, z: 0),
                    anchorB: SimVec3(x: 0, y: -0.25, z: 0)
                )
        }

        let compiled = scene.compile()
        let joint = compiled.joints.first!

        #expect(joint.anchorA.y == 0.5)
        #expect(joint.anchorB.y == -0.25)
    }

    @Test("Multiple joints can be attached to one entity")
    func multipleJointsOnEntity() {
        @EntityRefBinding var anchorA: EntityRef?
        @EntityRefBinding var anchorB: EntityRef?

        let scene = NumenScene {
            Box(size: 0.5, color: .gray)
                .simulatable()
                .ref($anchorA)

            Box(size: 0.5, color: .gray)
                .position(x: 3)
                .simulatable()
                .ref($anchorB)

            Box(size: 0.3, color: .red)
                .position(x: 1.5)
                .simulatable()
                .springJoint(to: anchorA, stiffness: 100, damping: 5, restLength: 1.5)
                .springJoint(to: anchorB, stiffness: 100, damping: 5, restLength: 1.5)
        }

        let compiled = scene.compile()

        #expect(compiled.joints.count == 2)
    }

    @Test("JointLimits.degrees converts to radians")
    func jointLimitsDegreesConverts() {
        let limits = JointLimits.degrees(min: -90, max: 90)

        #expect(abs(limits.min - (-Float.pi / 2)) < 0.001)
        #expect(abs(limits.max - Float.pi / 2) < 0.001)
    }

    @Test("SimAxis enum provides correct vectors")
    func simAxisVectors() {
        #expect(SimAxis.x.vector.x == 1)
        #expect(SimAxis.x.vector.y == 0)
        #expect(SimAxis.x.vector.z == 0)

        #expect(SimAxis.y.vector.x == 0)
        #expect(SimAxis.y.vector.y == 1)
        #expect(SimAxis.y.vector.z == 0)

        #expect(SimAxis.z.vector.x == 0)
        #expect(SimAxis.z.vector.y == 0)
        #expect(SimAxis.z.vector.z == 1)
    }

    @Test("JointDescriptorConverter converts hinge joint")
    func converterConvertsHingeJoint() {
        let converter = JointDescriptorConverter()

        let descriptor = JointDescriptor(
            bodyB: EntityID(rawValue: 2),
            bodyA: EntityRef(id: EntityID(rawValue: 1)),
            jointType: .hinge(axis: SimVec3(x: 0, y: 1, z: 0), limits: nil)
        )

        let result = converter.convert(descriptor)

        #expect(result != nil)
        #expect(result?.bodyB.rawValue == 2)
        #expect(result?.bodyA?.rawValue == 1)
    }

    @Test("JointDescriptorConverter converts all joints from scene")
    func converterConvertsAllJoints() {
        let converter = JointDescriptorConverter()

        @EntityRefBinding var anchor: EntityRef?

        let scene = NumenScene {
            Box(size: 1, color: .gray)
                .simulatable()
                .ref($anchor)

            Box(size: 0.3, color: .red)
                .simulatable()
                .hingeJoint(to: anchor, axis: .y)

            Sphere(radius: 0.2, color: .blue)
                .simulatable()
                .springJoint(to: anchor, stiffness: 50, damping: 2, restLength: 1)
        }

        let compiled = scene.compile()
        let constraints = converter.convertAll(from: compiled)

        #expect(constraints.count == 2)
    }
}

// MARK: - Physics Mode Modifier Tests (13.10)

@Suite("Physics Mode Modifier Tests")
struct PhysicsModeModifierTests {

    @Test(".physicsMode(.simulated) sets simulated mode")
    func physicsModeSimulated() {
        let scene = NumenScene {
            Box(size: 0.5, color: .red)
                .simulatable()
                .rigidBody(mass: 10)
                .physicsMode(.simulated)
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!

        #expect(entity.modifiers.simulation?.physicsMode == .simulated)
        #expect(entity.modifiers.simulation?.isSimulated == true)
    }

    @Test(".physicsMode(.visualOnly) sets visual-only mode and disables simulation")
    func physicsModeVisualOnly() {
        let scene = NumenScene {
            Box(size: 0.1, color: .gray)
                .simulatable()
                .physicsMode(.visualOnly)
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!

        #expect(entity.modifiers.simulation?.physicsMode == .visualOnly)
        #expect(entity.modifiers.simulation?.isSimulated == false)
    }

    @Test(".physicsMode(.static) sets static mode")
    func physicsModeStatic() {
        let scene = NumenScene {
            Ground(size: 20)
                .simulatable()
                .physicsMode(.static)
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!

        #expect(entity.modifiers.simulation?.physicsMode == .static)
    }

    @Test("DSLPhysicsMode has correct raw values")
    func dslPhysicsModeRawValues() {
        #expect(DSLPhysicsMode.simulated.rawValue == "simulated")
        #expect(DSLPhysicsMode.visualOnly.rawValue == "visualOnly")
        #expect(DSLPhysicsMode.static.rawValue == "static")
    }

    @Test("DSLPhysicsMode is codable")
    func dslPhysicsModeCodable() throws {
        let modes: [DSLPhysicsMode] = [.simulated, .visualOnly, .static]

        for mode in modes {
            let encoded = try JSONEncoder().encode(mode)
            let decoded = try JSONDecoder().decode(DSLPhysicsMode.self, from: encoded)
            #expect(decoded == mode)
        }
    }

    @Test("Physics mode defaults to simulated")
    func physicsModeDefaultsToSimulated() {
        let scene = NumenScene {
            Box(size: 0.5, color: .red)
                .simulatable()
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!

        #expect(entity.modifiers.simulation?.physicsMode == .simulated)
    }

    @Test("Physics mode chains with other modifiers")
    func physicsModeChains() {
        let scene = NumenScene {
            Sphere(radius: 0.3, color: .blue)
                .position(y: 2)
                .simulatable()
                .rigidBody(mass: 5)
                .friction(0.5)
                .physicsMode(.simulated)
                .tag("ball")
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!

        // Position
        #expect(entity.transform.position.y == 2)

        // Rigid body
        #expect(entity.modifiers.simulation?.rigidBody?.mass == 5)

        // Physics mode
        #expect(entity.modifiers.simulation?.physicsMode == .simulated)

        // Tag
        #expect(entity.modifiers.lifecycle?.tag == "ball")
    }
}

// MARK: - Entity Attributes DSL Tests (15.2)

@Suite("Entity Attributes DSL Tests")
struct EntityAttributesDSLTests {

    @Test(".attribute(.health) sets health attribute")
    func attributeHealthSets() {
        let scene = NumenScene {
            Sphere(radius: 0.3, color: .red)
                .simulatable()
                .attribute(.health, value: 100)
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!

        #expect(entity.modifiers.attributes != nil)
        #expect(entity.modifiers.attributes?.attributes.count == 1)

        let config = entity.modifiers.attributes?.attributes.first
        #expect(config?.key == .health)
        #expect(config?.initialValue == 100)
    }

    @Test(".attribute() with min/max bounds")
    func attributeWithMinMax() {
        let scene = NumenScene {
            Sphere(radius: 0.3, color: .red)
                .simulatable()
                .attribute(.health, value: 100, min: 0, max: 100)
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!
        let config = entity.modifiers.attributes?.attributes.first

        #expect(config?.minimum == 0)
        #expect(config?.maximum == 100)
    }

    @Test(".attribute() with regeneration")
    func attributeWithRegen() {
        let scene = NumenScene {
            Sphere(radius: 0.3, color: .blue)
                .simulatable()
                .attribute(.mana, value: 50, max: 100, regen: 5.0)
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!
        let config = entity.modifiers.attributes?.attributes.first

        #expect(config?.key == .mana)
        #expect(config?.initialValue == 50)
        #expect(config?.maximum == 100)
        #expect(config?.regenPerSecond == 5.0)
    }

    @Test(".attribute() with full configuration")
    func attributeFullConfig() {
        let scene = NumenScene {
            Sphere(radius: 0.3, color: .green)
                .simulatable()
                .attribute(.stamina, value: 80, min: 0, max: 100, regen: 10.0)
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!
        let config = entity.modifiers.attributes?.attributes.first

        #expect(config?.key == .stamina)
        #expect(config?.initialValue == 80)
        #expect(config?.minimum == 0)
        #expect(config?.maximum == 100)
        #expect(config?.regenPerSecond == 10.0)
    }

    @Test("Custom string-based attribute key")
    func customStringAttribute() {
        let scene = NumenScene {
            Box(size: 1, color: .gray)
                .simulatable()
                .attribute("fuel", value: 100, min: 0, max: 100)
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!
        let config = entity.modifiers.attributes?.attributes.first

        #expect(config?.key.rawValue == "fuel")
        #expect(config?.initialValue == 100)
    }

    @Test("Custom string-based attribute with regen")
    func customStringAttributeWithRegen() {
        let scene = NumenScene {
            Box(size: 1, color: .gray)
                .simulatable()
                .attribute("shield", value: 50, max: 100, regen: 2.0)
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!
        let config = entity.modifiers.attributes?.attributes.first

        #expect(config?.key.rawValue == "shield")
        #expect(config?.regenPerSecond == 2.0)
    }

    @Test("Multiple chained attributes")
    func multipleAttributes() {
        let scene = NumenScene {
            Sphere(radius: 0.5, color: .white)
                .simulatable()
                .attribute(AttributeKey.health, value: 100, max: 100, regen: 0)
                .attribute(AttributeKey.mana, value: 50, max: 100, regen: 2.0)
                .attribute(AttributeKey.stamina, value: 100, max: 100, regen: 10.0)
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!

        #expect(entity.modifiers.attributes?.attributes.count == 3)

        // Find each attribute by key
        let healthConfig = entity.modifiers.attributes?.attributes.first { $0.key == AttributeKey.health }
        let manaConfig = entity.modifiers.attributes?.attributes.first { $0.key == AttributeKey.mana }
        let staminaConfig = entity.modifiers.attributes?.attributes.first { $0.key == AttributeKey.stamina }

        #expect(healthConfig?.initialValue == 100)
        #expect(manaConfig?.initialValue == 50)
        #expect(manaConfig?.regenPerSecond == 2.0)
        #expect(staminaConfig?.regenPerSecond == 10.0)
    }

    @Test("Built-in attribute keys exist")
    func builtInAttributeKeys() {
        #expect(AttributeKey.health.rawValue == "health")
        #expect(AttributeKey.mana.rawValue == "mana")
        #expect(AttributeKey.stamina.rawValue == "stamina")
        #expect(AttributeKey.energy.rawValue == "energy")
    }

    @Test("AttributeKey is ExpressibleByStringLiteral")
    func attributeKeyStringLiteral() {
        let key: AttributeKey = "customKey"
        #expect(key.rawValue == "customKey")
    }

    @Test("AttributeValueSnapshot percentage calculation")
    func attributeValueSnapshotPercentage() {
        let snapshot = AttributeValueSnapshot(
            current: 75,
            minimum: 0,
            maximum: 100,
            regenPerSecond: 0
        )

        #expect(snapshot.percentage == 0.75)
        #expect(snapshot.isDepleted == false)
        #expect(snapshot.isFull == false)
    }

    @Test("AttributeValueSnapshot depleted state")
    func attributeValueSnapshotDepleted() {
        let snapshot = AttributeValueSnapshot(
            current: 0,
            minimum: 0,
            maximum: 100,
            regenPerSecond: 5
        )

        #expect(snapshot.isDepleted == true)
        #expect(snapshot.isFull == false)
        #expect(snapshot.percentage == 0)
    }

    @Test("AttributeValueSnapshot full state")
    func attributeValueSnapshotFull() {
        let snapshot = AttributeValueSnapshot(
            current: 100,
            minimum: 0,
            maximum: 100,
            regenPerSecond: 0
        )

        #expect(snapshot.isDepleted == false)
        #expect(snapshot.isFull == true)
        #expect(snapshot.percentage == 1.0)
    }

    @Test("Attributes convert to EntityState")
    func attributesConvertToEntityState() {
        let converter = EntityDescriptorConverter()

        let scene = NumenScene {
            Sphere(radius: 0.3, color: .red)
                .simulatable()
                .attribute(.health, value: 100, min: 0, max: 100)
                .attribute(.mana, value: 50, max: 100, regen: 5.0)
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!
        let state = converter.convert(entity)

        // Check that attributes are in the EntityState
        let healthKey = EntityState.AttributeKey(rawValue: "health")
        let manaKey = EntityState.AttributeKey(rawValue: "mana")

        let healthValue = state.attributes.value(for: healthKey)
        let manaValue = state.attributes.value(for: manaKey)

        #expect(healthValue != nil)
        #expect(healthValue?.current == 100)
        #expect(healthValue?.minimum == 0)
        #expect(healthValue?.maximum == 100)

        #expect(manaValue != nil)
        #expect(manaValue?.current == 50)
        #expect(manaValue?.maximum == 100)
        #expect(manaValue?.regenPerSecond == 5.0)
    }

    @Test("Attribute modifier chains with other modifiers")
    func attributeModifierChains() {
        let scene = NumenScene {
            Sphere(radius: 0.3, color: .red)
                .position(y: 1)
                .simulatable()
                .collider(.sphere(radius: 0.3))
                .attribute(AttributeKey.health, value: 100, max: 100, regen: 0)
                .tag("player")
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!

        // Position
        #expect(entity.transform.position.y == 1)

        // Simulation
        #expect(entity.modifiers.simulation?.isSimulated == true)

        // Collider
        if case .sphere(let radius) = entity.modifiers.simulation?.collider {
            #expect(radius == 0.3)
        } else {
            Issue.record("Expected sphere collider")
        }

        // Attribute
        #expect(entity.modifiers.attributes?.attributes.count == 1)

        // Tag
        #expect(entity.modifiers.lifecycle?.tag == "player")
    }

    @Test("EntityLifecycleContext attribute methods exist")
    func entityLifecycleContextAttributeMethods() {
        // Test that the context can be created with attribute query
        let context = EntityLifecycleContext(
            entityID: EntityID(rawValue: 1),
            tick: Tick(rawValue: 1),
            position: .zero,
            attributeQuery: nil
        )

        // Without a provider, attribute returns nil
        #expect(context.attribute(.health) == nil)
        #expect(context.attributeValue(.health) == nil)
    }

    @Test("AttributeConfiguration stores all values")
    func attributeConfigurationStoresValues() {
        let config = AttributeConfiguration(
            key: .health,
            value: 80,
            min: 10,
            max: 150,
            regen: 3.0
        )

        #expect(config.key == .health)
        #expect(config.initialValue == 80)
        #expect(config.minimum == 10)
        #expect(config.maximum == 150)
        #expect(config.regenPerSecond == 3.0)
    }

    @Test("AttributeModifiersStorage upserts correctly")
    func attributeModifiersStorageUpserts() {
        var storage = AttributeModifiersStorage()

        storage.upsert(AttributeConfiguration(key: .health, value: 100))
        #expect(storage.attributes.count == 1)

        // Update same key
        storage.upsert(AttributeConfiguration(key: .health, value: 80, max: 120))
        #expect(storage.attributes.count == 1)
        #expect(storage.attributes.first?.initialValue == 80)
        #expect(storage.attributes.first?.maximum == 120)

        // Add different key
        storage.upsert(AttributeConfiguration(key: .mana, value: 50))
        #expect(storage.attributes.count == 2)
    }
}

// MARK: - Animation DSL Tests (Phase 15.3)

@Suite("Animation DSL Advanced Tests")
struct AnimationDSLAdvancedTests {

    // MARK: - 1D Blend Tree Tests

    @Test("blendTree1D creates blend tree with nodes")
    func blendTree1DCreatesNodes() {
        // Create a 1D blend tree directly to test its storage
        let tree = BlendTree1D(
            parameter: "speed",
            entries: [
                BlendTree1DEntry("idle", at: 0.0),
                BlendTree1DEntry("walk", at: 0.5),
                BlendTree1DEntry("run", at: 1.0)
            ]
        )

        #expect(tree.parameterName == "speed")
        #expect(tree.entries.count == 3)

        // Entries should be sorted by threshold
        #expect(tree.entries[0].threshold == 0.0)
        #expect(tree.entries[0].clipID.rawValue == "idle")
        #expect(tree.entries[1].threshold == 0.5)
        #expect(tree.entries[1].clipID.rawValue == "walk")
        #expect(tree.entries[2].threshold == 1.0)
        #expect(tree.entries[2].clipID.rawValue == "run")
    }

    @Test("blendTree1D computes weights correctly")
    func blendTree1DComputesWeights() {
        let tree = BlendTree1D(
            parameter: "speed",
            entries: [
                BlendTree1DEntry("idle", at: 0.0),
                BlendTree1DEntry("walk", at: 0.5),
                BlendTree1DEntry("run", at: 1.0)
            ]
        )

        // At threshold values - single weight
        let weights0 = tree.computeWeights(for: 0.0)
        #expect(weights0.count == 1)
        #expect(weights0[0].index == 0)
        #expect(weights0[0].weight == 1.0)

        let weights1 = tree.computeWeights(for: 1.0)
        #expect(weights1.count == 1)
        #expect(weights1[0].index == 2)

        // Between thresholds - two weights blended
        let weights025 = tree.computeWeights(for: 0.25)
        #expect(weights025.count == 2)
        #expect(weights025[0].index == 0)
        #expect(weights025[1].index == 1)
        // 0.25 is halfway between 0.0 and 0.5
        #expect(abs(weights025[0].weight - 0.5) < 0.001)
        #expect(abs(weights025[1].weight - 0.5) < 0.001)

        // Below minimum
        let weightsBelowMin = tree.computeWeights(for: -0.5)
        #expect(weightsBelowMin.count == 1)
        #expect(weightsBelowMin[0].index == 0)

        // Above maximum
        let weightsAboveMax = tree.computeWeights(for: 2.0)
        #expect(weightsAboveMax.count == 1)
        #expect(weightsAboveMax[0].index == 2)
    }

    @Test("BlendNode creates valid simulation entry")
    func blendNodeCreatesEntry() {
        let node = BlendNode(threshold: 0.75, animation: "jog", speed: 1.5)

        let entry = node.entry
        #expect(entry.threshold == 0.75)
        #expect(entry.clipID.rawValue == "jog")
        #expect(entry.speed == 1.5)
    }

    // MARK: - 2D Blend Tree Tests

    @Test("blendTree2D creates blend tree with nodes")
    func blendTree2DCreatesNodes() {
        // Create a 2D blend tree directly to store it
        let tree = BlendTree2D(
            paramX: "moveX",
            paramY: "moveY",
            entries: [
                BlendTree2DEntry("idle", x: 0, y: 0),
                BlendTree2DEntry("forward", x: 0, y: 1),
                BlendTree2DEntry("backward", x: 0, y: -1),
                BlendTree2DEntry("strafeLeft", x: -1, y: 0),
                BlendTree2DEntry("strafeRight", x: 1, y: 0)
            ]
        )

        #expect(tree.parameterX == "moveX")
        #expect(tree.parameterY == "moveY")
        #expect(tree.entries.count == 5)
    }

    @Test("blendTree2D computes weights with inverse distance")
    func blendTree2DComputesWeights() {
        let tree = BlendTree2D(
            paramX: "x",
            paramY: "y",
            entries: [
                BlendTree2DEntry("center", x: 0, y: 0),
                BlendTree2DEntry("right", x: 1, y: 0),
                BlendTree2DEntry("up", x: 0, y: 1)
            ]
        )

        // At exact position
        let weightsCenter = tree.computeWeights(forX: 0, y: 0)
        #expect(weightsCenter.count == 1)
        #expect(weightsCenter[0].index == 0)
        #expect(weightsCenter[0].weight == 1.0)

        // Equidistant from center and right
        let weightsMid = tree.computeWeights(forX: 0.5, y: 0)
        #expect(weightsMid.count >= 2)

        // All weights should sum to 1.0
        let totalWeight = weightsMid.reduce(0.0) { $0 + $1.weight }
        #expect(abs(totalWeight - 1.0) < 0.001)
    }

    @Test("BlendNode2D creates valid simulation entry")
    func blendNode2DCreatesEntry() {
        let node = BlendNode2D(x: -0.5, y: 0.7, animation: "diagonalMove", speed: 0.9)

        let entry = node.entry
        #expect(entry.x == -0.5)
        #expect(entry.y == 0.7)
        #expect(entry.clipID.rawValue == "diagonalMove")
        #expect(entry.speed == 0.9)
    }

    // MARK: - Bone Mask Preset Tests

    @Test("BoneMaskPreset converts to simulation masks")
    func boneMaskPresetConverts() {
        #expect(BoneMaskPreset.fullBody.simulationMask.maskType == .all)

        let upperBody = BoneMaskPreset.upperBody.simulationMask
        if case .subtree(let root) = upperBody.maskType {
            #expect(root == "spine")
        } else {
            Issue.record("Expected subtree mask")
        }

        let custom = BoneMaskPreset.custom(["leftHand", "rightHand"])
        if case .include(let bones) = custom.simulationMask.maskType {
            #expect(bones.contains("leftHand"))
            #expect(bones.contains("rightHand"))
        } else {
            Issue.record("Expected include mask")
        }
    }

    // MARK: - Animation Layer Tests

    @Test("animationLayer creates layer configuration")
    func animationLayerCreatesConfiguration() {
        let scene = NumenScene {
            Model(named: "character")
                .animationLayer("base") {
                    LayerClip("idle", loops: true)
                }
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!

        let layers = entity.modifiers.animation?.advancedLayers
        #expect(layers?.count == 1)

        let baseLayer = layers?.first
        #expect(baseLayer?.name == "base")
        #expect(baseLayer?.mask == .fullBody)
        #expect(baseLayer?.blendMode == .override)
        #expect(baseLayer?.weight == 1.0)
    }

    @Test("animationLayer with mask and blendMode")
    func animationLayerWithMaskAndBlendMode() {
        let scene = NumenScene {
            Model(named: "character")
                .animationLayer("upper", mask: .upperBody, blendMode: .override, weight: 0.8) {
                    LayerClip("wave")
                }
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!

        let layers = entity.modifiers.animation?.advancedLayers
        let layer = layers?.first

        #expect(layer?.mask == .upperBody)
        #expect(layer?.blendMode == .override)
        #expect(layer?.weight == 0.8)
    }

    @Test("multiple animation layers stack correctly")
    func multipleAnimationLayersStack() {
        let scene = NumenScene {
            Model(named: "character")
                .animationLayer("base") {
                    LayerClip("idle")
                }
                .animationLayer("upper", mask: .upperBody) {
                    LayerClip("wave")
                }
                .animationLayer("head", mask: .head, weight: 0.5) {
                    LayerClip("lookAround")
                }
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!

        let layers = entity.modifiers.animation?.advancedLayers
        #expect(layers?.count == 3)
        #expect(layers?[0].name == "base")
        #expect(layers?[1].name == "upper")
        #expect(layers?[2].name == "head")
    }

    @Test("LayerStateMachine creates state machine content")
    func layerStateMachineCreatesContent() {
        // Pre-build state machine to avoid nested result builder issues
        var smDef = AnimationStateMachineDefinition()
        AnimState("idle", clip: "idle").apply(to: &smDef)
        AnimState("walk", clip: "walk").apply(to: &smDef)
        AnimTransition(from: "idle", to: "walk").when("isMoving", equals: true).apply(to: &smDef)

        let scene = NumenScene {
            Model(named: "character")
                .animationLayer("locomotion") {
                    LayerStateMachine(definition: smDef)
                }
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!

        let layers = entity.modifiers.animation?.advancedLayers
        let layer = layers?.first
        #expect(layer != nil)

        if case .stateMachine(let def) = layer?.content {
            #expect(def.states.count == 2)
            #expect(def.transitions.count == 1)
        } else {
            Issue.record("Expected state machine content")
        }
    }

    @Test("LayerBlendTree1D creates blend tree content")
    func layerBlendTree1DCreatesContent() {
        // Use pre-built tree init to avoid nested result builder issues
        let tree = BlendTree1D(
            parameter: "speed",
            entries: [
                BlendTree1DEntry("idle", at: 0),
                BlendTree1DEntry("run", at: 1)
            ]
        )

        let scene = NumenScene {
            Model(named: "character")
                .animationLayer("locomotion") {
                    LayerBlendTree1D(tree: tree)
                }
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!

        let layers = entity.modifiers.animation?.advancedLayers
        let layer = layers?.first

        if case .blendTree(.blend1D(let resultTree)) = layer?.content {
            #expect(resultTree.parameterName == "speed")
            #expect(resultTree.entries.count == 2)
        } else {
            Issue.record("Expected 1D blend tree content")
        }
    }

    @Test("LayerBlendTree2D creates blend tree content")
    func layerBlendTree2DCreatesContent() {
        // Use pre-built tree init to avoid nested result builder issues
        let tree = BlendTree2D(
            paramX: "moveX",
            paramY: "moveY",
            entries: [
                BlendTree2DEntry("idle", x: 0, y: 0),
                BlendTree2DEntry("forward", x: 0, y: 1)
            ]
        )

        let scene = NumenScene {
            Model(named: "character")
                .animationLayer("locomotion") {
                    LayerBlendTree2D(tree: tree)
                }
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!

        let layers = entity.modifiers.animation?.advancedLayers
        let layer = layers?.first

        if case .blendTree(.blend2D(let resultTree)) = layer?.content {
            #expect(resultTree.parameterX == "moveX")
            #expect(resultTree.parameterY == "moveY")
            #expect(resultTree.entries.count == 2)
        } else {
            Issue.record("Expected 2D blend tree content")
        }
    }

    // MARK: - Animation Parameter Tests

    @Test("animationParameter sets float initial value")
    func animationParameterSetsFloat() {
        let scene = NumenScene {
            Model(named: "character")
                .animationParameter("speed", value: 0.5 as Float)
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!

        let params = entity.modifiers.animation?.initialParameters
        #expect(params?.float("speed") == 0.5)
    }

    @Test("animationParameter sets boolean value")
    func animationParameterSetsBool() {
        let scene = NumenScene {
            Model(named: "character")
                .animationParameter("isMoving", value: true)
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!

        let params = entity.modifiers.animation?.initialParameters
        #expect(params?.bool("isMoving") == true)
    }

    @Test("animationParameter sets integer value")
    func animationParameterSetsInt() {
        let scene = NumenScene {
            Model(named: "character")
                .animationParameter("direction", value: 3)
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!

        let params = entity.modifiers.animation?.initialParameters
        #expect(params?.int("direction") == 3)
    }

    @Test("multiple animation parameters can be set")
    func multipleAnimationParameters() {
        let scene = NumenScene {
            Model(named: "character")
                .animationParameter("speed", value: 0.0 as Float)
                .animationParameter("isGrounded", value: true)
                .animationParameter("weaponType", value: 2)
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!

        let params = entity.modifiers.animation?.initialParameters
        #expect(params?.float("speed") == 0.0)
        #expect(params?.bool("isGrounded") == true)
        #expect(params?.int("weaponType") == 2)
    }

    // MARK: - Additive Animation Tests

    @Test("additiveAnimation creates additive layer config")
    func additiveAnimationCreatesConfig() {
        let scene = NumenScene {
            Model(named: "character")
                .additiveAnimation("breathing", weight: 0.5)
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!

        let additives = entity.modifiers.animation?.additiveAnimations
        #expect(additives?.count == 1)

        let additive = additives?.first
        #expect(additive?.clipName == "breathing")
        #expect(additive?.weight == 0.5)
        #expect(additive?.mask == .fullBody)
        #expect(additive?.loops == true)
    }

    @Test("additiveAnimation with mask and loops")
    func additiveAnimationWithMaskAndLoops() {
        let scene = NumenScene {
            Model(named: "character")
                .additiveAnimation("hitReaction", weight: 1.0, mask: .upperBody, loops: false)
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!

        let additive = entity.modifiers.animation?.additiveAnimations?.first
        #expect(additive?.mask == .upperBody)
        #expect(additive?.loops == false)
    }

    @Test("multiple additive animations stack")
    func multipleAdditiveAnimationsStack() {
        let scene = NumenScene {
            Model(named: "character")
                .additiveAnimation("breathing", weight: 0.3)
                .additiveAnimation("idle_sway", weight: 0.2)
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!

        let additives = entity.modifiers.animation?.additiveAnimations
        #expect(additives?.count == 2)
        #expect(additives?[0].clipName == "breathing")
        #expect(additives?[1].clipName == "idle_sway")
    }

    @Test("AdditiveAnimationConfiguration creates layer definition")
    func additiveConfigCreatesLayerDefinition() {
        let config = AdditiveAnimationConfiguration(
            clipName: "breathing",
            weight: 0.5,
            mask: .upperBody,
            loops: true
        )

        let layerDef = config.layerDefinition
        #expect(layerDef.id.rawValue == "additive_breathing")
        #expect(layerDef.blendMode == .additive)
        #expect(layerDef.defaultWeight == 0.5)

        if case .clip(let clipID, let loops, _) = layerDef.content {
            #expect(clipID.rawValue == "breathing")
            #expect(loops == true)
        } else {
            Issue.record("Expected clip content")
        }
    }

    // MARK: - Bone Mask Modifier Tests

    @Test("boneMask modifier updates last layer")
    func boneMaskUpdatesLastLayer() {
        let scene = NumenScene {
            Model(named: "character")
                .animationLayer("arms") {
                    LayerClip("wave")
                }
                .boneMask(.custom(["leftArm", "rightArm"]))
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!

        let layers = entity.modifiers.animation?.advancedLayers
        let layer = layers?.first

        if case .custom(let bones) = layer?.mask {
            #expect(bones.contains("leftArm"))
            #expect(bones.contains("rightArm"))
        } else {
            Issue.record("Expected custom mask")
        }
    }

    // MARK: - Combined Animation Features Tests

    @Test("combined animation features work together")
    func combinedAnimationFeatures() {
        // Pre-build components to avoid nested result builder issues
        let tree = BlendTree1D(
            parameter: "speed",
            entries: [
                BlendTree1DEntry("idle", at: 0),
                BlendTree1DEntry("run", at: 1)
            ]
        )

        var smDef = AnimationStateMachineDefinition()
        AnimState("none", clip: "empty").apply(to: &smDef)
        AnimState("wave", clip: "wave").apply(to: &smDef)
        AnimTransition(from: "none", to: "wave").whenTrigger("wave").apply(to: &smDef)

        let scene = NumenScene {
            Model(named: "character")
                .animationLayer("base") {
                    LayerBlendTree1D(tree: tree)
                }
                .animationLayer("upper", mask: .upperBody) {
                    LayerStateMachine(definition: smDef)
                }
                .additiveAnimation("breathing", weight: 0.3)
                .animationParameter("speed", value: 0.0 as Float)
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!

        // Check layers
        let layers = entity.modifiers.animation?.advancedLayers
        #expect(layers?.count == 2)

        // Check additive
        let additives = entity.modifiers.animation?.additiveAnimations
        #expect(additives?.count == 1)

        // Check parameters
        let params = entity.modifiers.animation?.initialParameters
        #expect(params?.float("speed") == 0.0)
    }

    @Test("createLayeredSystem builds from configuration")
    func createLayeredSystemBuilds() {
        var modifiers = AnimationModifiers()

        modifiers.advancedLayers = [
            AnimationLayerConfiguration(
                name: "base",
                mask: .fullBody,
                blendMode: .override,
                weight: 1.0,
                content: .clip(clipID: AnimationClipID(rawValue: "idle"), loops: true, speed: 1.0)
            )
        ]
        modifiers.additiveAnimations = [
            AdditiveAnimationConfiguration(clipName: "breathing", weight: 0.5)
        ]
        modifiers.initialParameters = AnimationParameters()
        modifiers.initialParameters?.setFloat("speed", 0.5)

        let system = modifiers.createLayeredSystem()
        #expect(system != nil)
        #expect(system?.layers.count == 2) // base + additive
        #expect(system?.parameters.float("speed") == 0.5)
    }

    // MARK: - AnimationLayerConfiguration Tests

    @Test("AnimationLayerConfiguration converts to definition")
    func animationLayerConfigurationConverts() {
        let config = AnimationLayerConfiguration(
            name: "test",
            mask: .upperBody,
            blendMode: .additive,
            weight: 0.7,
            content: .clip(clipID: AnimationClipID(rawValue: "test_clip"), loops: false, speed: 1.5)
        )

        let def = config.definition
        #expect(def.id.rawValue == "test")
        #expect(def.blendMode == .additive)
        #expect(def.defaultWeight == 0.7)

        // Check mask conversion
        if case .subtree(let root) = def.mask.maskType {
            #expect(root == "spine")
        } else {
            Issue.record("Expected subtree mask for upper body")
        }
    }

    // MARK: - Animation Parameter Binding Tests

    @Test("AnimationParameterBinding stores static float value")
    func animationParameterBindingStaticFloat() {
        let binding = AnimationParameterBinding(name: "speed", value: 0.5 as Float)

        #expect(binding.name == "speed")
        #expect(binding.isBound == false)
        #expect(binding.initialValue == .float(0.5))
    }

    @Test("AnimationParameterBinding stores bound source")
    func animationParameterBindingBoundSource() {
        let binding = AnimationParameterBinding(
            name: "speed",
            boundTo: .velocityHorizontalMagnitude,
            scale: 0.1,
            offset: 0.05
        )

        #expect(binding.name == "speed")
        #expect(binding.isBound == true)
        #expect(binding.initialValue == nil)

        if case .bound(let source, let scale, let offset) = binding.value {
            #expect(source == .velocityHorizontalMagnitude)
            #expect(scale == 0.1)
            #expect(offset == 0.05)
        } else {
            Issue.record("Expected bound value")
        }
    }

    @Test(".animationParameter(boundTo:) stores binding in modifiers")
    func animationParameterBoundToStoresBinding() {
        let scene = NumenScene {
            Model(named: "character")
                .animationParameter("speed", boundTo: .velocityHorizontalMagnitude, scale: 0.1)
                .animationParameter("moveX", boundTo: .inputX)
                .animationParameter("isGrounded", boundTo: .isGrounded)
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!

        let bindings = entity.modifiers.animation?.parameterBindings
        #expect(bindings?.count == 3)

        // Check first binding (speed)
        if let speedBinding = bindings?.first(where: { $0.name == "speed" }) {
            #expect(speedBinding.isBound == true)
            if case .bound(let source, let scale, _) = speedBinding.value {
                #expect(source == .velocityHorizontalMagnitude)
                #expect(scale == 0.1)
            } else {
                Issue.record("Expected bound value for speed")
            }
        } else {
            Issue.record("Expected speed binding")
        }

        // Check moveX binding
        if let moveXBinding = bindings?.first(where: { $0.name == "moveX" }) {
            if case .bound(let source, let scale, let offset) = moveXBinding.value {
                #expect(source == .inputX)
                #expect(scale == 1.0)  // Default scale
                #expect(offset == 0.0)  // Default offset
            } else {
                Issue.record("Expected bound value for moveX")
            }
        } else {
            Issue.record("Expected moveX binding")
        }

        // Check isGrounded binding
        if let groundedBinding = bindings?.first(where: { $0.name == "isGrounded" }) {
            if case .bound(let source, _, _) = groundedBinding.value {
                #expect(source == .isGrounded)
            } else {
                Issue.record("Expected bound value for isGrounded")
            }
        } else {
            Issue.record("Expected isGrounded binding")
        }
    }

    @Test("AnimationParameterBindingSource has all expected cases")
    func animationParameterBindingSourceCases() {
        // Verify all binding sources are distinct
        let sources: [AnimationParameterBindingSource] = [
            .velocityMagnitude,
            .velocityX,
            .velocityY,
            .velocityZ,
            .velocityHorizontalMagnitude,
            .inputX,
            .inputY,
            .inputMagnitude,
            .isGrounded,
            .attribute("custom")
        ]

        // All sources should be unique
        for i in 0..<sources.count {
            for j in (i + 1)..<sources.count {
                #expect(sources[i] != sources[j])
            }
        }
    }

    @Test("bound and static parameters can be mixed")
    func boundAndStaticParametersMixed() {
        let scene = NumenScene {
            Model(named: "character")
                .animationParameter("speed", boundTo: .velocityHorizontalMagnitude)
                .animationParameter("blend", value: 0.5 as Float)  // Static value
                .animationParameter("isRunning", value: false)
        }

        let compiled = scene.compile()
        let entity = compiled.entities.first!

        // Check bound parameter
        let bindings = entity.modifiers.animation?.parameterBindings
        #expect(bindings?.count == 1)  // Only bound parameters in bindings list

        // Check static parameters
        let params = entity.modifiers.animation?.initialParameters
        #expect(params?.float("blend") == 0.5)
        #expect(params?.bool("isRunning") == false)
    }

    @Test(".attribute binding source works with custom attributes")
    func attributeBindingSource() {
        let binding = AnimationParameterBinding(
            name: "damage",
            boundTo: .attribute("combat.damage"),
            scale: 0.01  // Convert 0-100 damage to 0-1
        )

        #expect(binding.isBound == true)
        if case .bound(let source, _, _) = binding.value {
            if case .attribute(let name) = source {
                #expect(name == "combat.damage")
            } else {
                Issue.record("Expected attribute source")
            }
        }
    }
}

// MARK: - World Configuration DSL Tests (15.4)

@Suite("World Configuration DSL Tests")
struct WorldConfigurationDSLTests {

    @Test(".randomSeed sets deterministic random seed")
    func randomSeedModifier() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
        }
        .randomSeed(12345)

        let compiled = scene.compile()
        #expect(compiled.configuration.randomSeed == 12345)

        let config = scene.buildConfiguration()
        #expect(config.simulation.randomSeed == 12345)
    }

    @Test(".maxEntities sets entity capacity limit")
    func maxEntitiesModifier() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
        }
        .maxEntities(1000)

        let compiled = scene.compile()
        #expect(compiled.configuration.maxEntities == 1000)

        let config = scene.buildConfiguration()
        #expect(config.simulation.maxEntityCount == 1000)
    }

    @Test(".groundThreshold sets slope detection threshold")
    func groundThresholdModifier() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
        }
        .groundThreshold(cos: 0.5)

        let compiled = scene.compile()
        #expect(compiled.configuration.groundThresholdCosine == 0.5)

        let config = scene.buildConfiguration()
        #expect(config.simulation.groundThresholdCosine == 0.5)
    }

    @Test(".solverQuality sets physics solver presets")
    func solverQualityPresetModifiers() {
        // Test fast preset
        let fastScene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
        }
        .solverQuality(.fast)

        let fastConfig = fastScene.buildConfiguration()
        #expect(fastConfig.simulation.solver.velocityIterations == 4)
        #expect(fastConfig.simulation.solver.positionIterations == 2)

        // Test high quality preset
        let hqScene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
        }
        .solverQuality(.highQuality)

        let hqConfig = hqScene.buildConfiguration()
        #expect(hqConfig.simulation.solver.velocityIterations == 10)
        #expect(hqConfig.simulation.solver.positionIterations == 4)

        // Test custom preset
        let customScene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
        }
        .solverQuality(.custom(velocityIterations: 8, positionIterations: 3))

        let customConfig = customScene.buildConfiguration()
        #expect(customConfig.simulation.solver.velocityIterations == 8)
        #expect(customConfig.simulation.solver.positionIterations == 3)
    }

    @Test(".solverIterations sets custom iteration counts")
    func solverIterationsModifier() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
        }
        .solverIterations(velocity: 12, position: 5)

        let config = scene.buildConfiguration()
        #expect(config.simulation.solver.velocityIterations == 12)
        #expect(config.simulation.solver.positionIterations == 5)
    }

    @Test(".solverStabilization sets Baumgarte factor")
    func solverStabilizationModifier() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
        }
        .solverStabilization(baumgarte: 0.3)

        let config = scene.buildConfiguration()
        #expect(config.simulation.solver.baumgarte == 0.3)
    }

    @Test(".solverWarmStarting enables/disables warm starting")
    func solverWarmStartingModifier() {
        let disabledScene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
        }
        .solverWarmStarting(enabled: false)

        let disabledConfig = disabledScene.buildConfiguration()
        #expect(disabledConfig.simulation.solver.warmStarting == false)

        let enabledScene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
        }
        .solverWarmStarting(enabled: true)

        let enabledConfig = enabledScene.buildConfiguration()
        #expect(enabledConfig.simulation.solver.warmStarting == true)
    }

    @Test(".inputParameters sets global input defaults")
    func inputParametersModifier() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
        }
        .inputParameters(maxSpeedDefault: 15.0, dampingDefault: 0.95)

        let config = scene.buildConfiguration()
        #expect(config.simulation.inputDefaults.maxSpeed == 15.0)
        #expect(config.simulation.inputDefaults.damping == 0.95)
    }

    @Test("Multiple world configuration modifiers combine correctly")
    func combinedWorldConfigurationModifiers() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
        }
        .randomSeed(42)
        .maxEntities(500)
        .groundThreshold(cos: 0.6)
        .solverQuality(.highQuality)
        .solverStabilization(baumgarte: 0.25)
        .inputParameters(maxSpeedDefault: 8.0, dampingDefault: 0.99)

        let config = scene.buildConfiguration()

        // All values should be set
        #expect(config.simulation.randomSeed == 42)
        #expect(config.simulation.maxEntityCount == 500)
        #expect(config.simulation.groundThresholdCosine == 0.6)
        #expect(config.simulation.solver.velocityIterations == 10)  // highQuality
        #expect(config.simulation.solver.positionIterations == 4)   // highQuality
        #expect(config.simulation.solver.baumgarte == 0.25)         // overridden
        #expect(config.simulation.inputDefaults.maxSpeed == 8.0)
        #expect(config.simulation.inputDefaults.damping == 0.99)
    }

    @Test("Default values are used when modifiers not applied")
    func defaultValuesWithoutModifiers() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
        }

        let config = scene.buildConfiguration()

        // Defaults
        #expect(config.simulation.randomSeed == 0)
        #expect(config.simulation.maxEntityCount == 2_048)
        #expect(config.simulation.groundThresholdCosine == 0.707)
        #expect(config.simulation.solver.velocityIterations == 8)  // balanced default
        #expect(config.simulation.solver.positionIterations == 3)
        #expect(config.simulation.solver.warmStarting == true)
        #expect(config.simulation.inputDefaults.maxSpeed == 10.0)
        #expect(config.simulation.inputDefaults.damping == 0.98)
    }

    @Test("SolverQualityPreset enum values are correct")
    func solverQualityPresetEnumValues() {
        #expect(SolverQualityPreset.fast == .fast)
        #expect(SolverQualityPreset.balanced == .balanced)
        #expect(SolverQualityPreset.highQuality == .highQuality)
        #expect(SolverQualityPreset.custom(velocityIterations: 5, positionIterations: 2) ==
                SolverQualityPreset.custom(velocityIterations: 5, positionIterations: 2))
    }

    @Test("InputParameterDefaults has correct default values")
    func inputParameterDefaultsDefaultValues() {
        let defaults = InputParameterDefaults()
        #expect(defaults.maxSpeed == 10.0)
        #expect(defaults.damping == 0.98)
    }
}

// MARK: - Network Configuration DSL Tests (15.5)

@Suite("Network Configuration DSL Tests")
struct NetworkConfigurationDSLTests {

    @Test(".bandwidth sets maximum bytes per tick")
    func bandwidthModifier() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
        }
        .bandwidth(maxBytesPerTick: 4096)

        let compiled = scene.compile()
        #expect(compiled.configuration.maxBytesPerTick == 4096)

        let config = scene.buildConfiguration()
        #expect(config.networking.snapshotBroadcast.maxBytesPerTick == 4096)
    }

    @Test(".snapshotRate sets snapshot cadence")
    func snapshotRateModifier() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
        }
        .snapshotRate(ticksPerSnapshot: 2)

        let compiled = scene.compile()
        #expect(compiled.configuration.snapshotCadenceTicks == 2)

        let config = scene.buildConfiguration()
        #expect(config.networking.snapshotBroadcast.cadenceOverrideTicks == 2)
    }

    @Test(".networkLOD sets distance-based decimation")
    func networkLODModifier() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
        }
        .networkLOD(falloffDistance: 50.0, farTickStride: 4)

        let compiled = scene.compile()
        #expect(compiled.configuration.networkLOD?.falloffDistance == 50.0)
        #expect(compiled.configuration.networkLOD?.farTickStride == 4)

        let config = scene.buildConfiguration()
        #expect(config.networking.snapshotBroadcast.lodFalloffDistance == 50.0)
        #expect(config.networking.snapshotBroadcast.farDistanceTickStride == 4)
    }

    @Test(".prioritizeByProximity sets entity prioritization")
    func prioritizeByProximityModifier() {
        let disabledScene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
        }
        .prioritizeByProximity(false)

        let disabledConfig = disabledScene.buildConfiguration()
        #expect(disabledConfig.networking.snapshotBroadcast.prioritizeByProximity == false)

        let enabledScene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
        }
        .prioritizeByProximity(true)

        let enabledConfig = enabledScene.buildConfiguration()
        #expect(enabledConfig.networking.snapshotBroadcast.prioritizeByProximity == true)
    }

    @Test(".sessionTimeout sets idle client timeout")
    func sessionTimeoutModifier() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
        }
        .sessionTimeout(seconds: 30)

        let compiled = scene.compile()
        #expect(compiled.configuration.sessionTimeoutSeconds == 30)

        let config = scene.buildConfiguration()
        #expect(config.networking.sessionRouting.idleTimeoutSeconds == 30)
    }

    @Test(".commandThrottle sets max commands per tick")
    func commandThrottleModifier() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
        }
        .commandThrottle(maxPerTick: 10)

        let compiled = scene.compile()
        #expect(compiled.configuration.maxCommandsPerTick == 10)

        let config = scene.buildConfiguration()
        #expect(config.networking.sessionRouting.maxCommandsPerTick == 10)
    }

    @Test(".compressionThreshold sets delta compression ratio")
    func compressionThresholdModifier() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
        }
        .compressionThreshold(ratio: 0.8)

        let compiled = scene.compile()
        #expect(compiled.configuration.compressionThresholdRatio == 0.8)

        let config = scene.buildConfiguration()
        #expect(config.networking.snapshotBroadcast.minimumCompressionSavingsRatio == 0.8)
    }

    @Test("Multiple network configuration modifiers combine correctly")
    func combinedNetworkConfigurationModifiers() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
        }
        .server(host: "0.0.0.0", port: 9000)
        .bandwidth(maxBytesPerTick: 8192)
        .snapshotRate(ticksPerSnapshot: 1)
        .networkLOD(falloffDistance: 100.0, farTickStride: 3)
        .prioritizeByProximity(true)
        .sessionTimeout(seconds: 60)
        .commandThrottle(maxPerTick: 15)
        .compressionThreshold(ratio: 0.75)

        let config = scene.buildConfiguration()

        #expect(config.networking.snapshotBroadcast.maxBytesPerTick == 8192)
        #expect(config.networking.snapshotBroadcast.cadenceOverrideTicks == 1)
        #expect(config.networking.snapshotBroadcast.lodFalloffDistance == 100.0)
        #expect(config.networking.snapshotBroadcast.farDistanceTickStride == 3)
        #expect(config.networking.snapshotBroadcast.prioritizeByProximity == true)
        #expect(config.networking.snapshotBroadcast.minimumCompressionSavingsRatio == 0.75)
        #expect(config.networking.sessionRouting.idleTimeoutSeconds == 60)
        #expect(config.networking.sessionRouting.maxCommandsPerTick == 15)
    }

    @Test("Default network values are used when modifiers not applied")
    func defaultNetworkValuesWithoutModifiers() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
        }

        let config = scene.buildConfiguration()

        // Defaults from SnapshotBroadcastConfiguration
        #expect(config.networking.snapshotBroadcast.maxBytesPerTick == .max)
        #expect(config.networking.snapshotBroadcast.cadenceOverrideTicks == nil)
        #expect(config.networking.snapshotBroadcast.lodFalloffDistance == 0)
        #expect(config.networking.snapshotBroadcast.farDistanceTickStride == 1)
        #expect(config.networking.snapshotBroadcast.prioritizeByProximity == true)
        #expect(config.networking.snapshotBroadcast.minimumCompressionSavingsRatio == 0)

        // Defaults from SessionRoutingConfiguration
        #expect(config.networking.sessionRouting.maxCommandsPerTick == 32)
        #expect(config.networking.sessionRouting.idleTimeoutSeconds == 15)
    }

    @Test("NetworkLODConfiguration has correct default values")
    func networkLODConfigurationDefaults() {
        let lod = NetworkLODConfiguration()
        #expect(lod.falloffDistance == 100.0)
        #expect(lod.farTickStride == 3)
    }

    @Test("Network and world configuration modifiers work together")
    func networkAndWorldConfigurationTogether() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
        }
        .authority(.hostAuthority)
        .server(host: "0.0.0.0", port: 9000)
        // World config
        .randomSeed(12345)
        .solverQuality(.highQuality)
        // Network config
        .bandwidth(maxBytesPerTick: 4096)
        .sessionTimeout(seconds: 45)

        let config = scene.buildConfiguration()

        // Authority and endpoint
        #expect(config.networking.authorityMode == .hostAuthority)
        #expect(config.networking.commandEndpoint?.port == 9000)

        // World config
        #expect(config.simulation.randomSeed == 12345)
        #expect(config.simulation.solver.velocityIterations == 10)

        // Network config
        #expect(config.networking.snapshotBroadcast.maxBytesPerTick == 4096)
        #expect(config.networking.sessionRouting.idleTimeoutSeconds == 45)
    }
}

// MARK: - Prediction Configuration DSL Tests (15.6)

@Suite("Prediction Configuration DSL Tests")
struct PredictionConfigurationDSLTests {

    @Test(".prediction(enabled:) toggles prediction")
    func predictionEnabledModifier() {
        let enabledScene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
        }
        .prediction(enabled: true)

        let enabledConfig = enabledScene.buildConfiguration()
        #expect(enabledConfig.prediction.isPredictionEnabled == true)

        let disabledScene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
        }
        .prediction(enabled: false)

        let disabledConfig = disabledScene.buildConfiguration()
        #expect(disabledConfig.prediction.isPredictionEnabled == false)
    }

    @Test(".prediction(maxTicks:) sets lookahead limit")
    func predictionMaxTicksModifier() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
        }
        .prediction(maxTicks: 8)

        let compiled = scene.compile()
        #expect(compiled.configuration.maxPredictionTicks == 8)

        let config = scene.buildConfiguration()
        #expect(config.prediction.maxPredictionTicks == 8)
    }

    @Test(".reconciliation(lookbackTicks:) sets rollback window")
    func reconciliationLookbackModifier() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
        }
        .reconciliation(lookbackTicks: 16)

        let compiled = scene.compile()
        #expect(compiled.configuration.reconciliationLookbackTicks == 16)

        let config = scene.buildConfiguration()
        #expect(config.prediction.reconciliationLookbackTicks == 16)
    }

    @Test(".correctionSmoothing(ticks:) sets blending duration")
    func correctionSmoothingModifier() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
        }
        .correctionSmoothing(ticks: 4)

        let compiled = scene.compile()
        #expect(compiled.configuration.correctionSmoothingTicks == 4)

        let config = scene.buildConfiguration()
        #expect(config.prediction.correctionSmoothingTicks == 4)
    }

    @Test(".correctionThreshold(position:) sets snap threshold")
    func correctionThresholdModifier() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
        }
        .correctionThreshold(position: 0.5)

        let compiled = scene.compile()
        #expect(compiled.configuration.correctionPositionThreshold == 0.5)

        let config = scene.buildConfiguration()
        #expect(config.prediction.correctionPositionThreshold == 0.5)
    }

    @Test(".prediction(enabled:maxTicks:reconciliation:) sets full config")
    func predictionFullConfigModifier() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
        }
        .prediction(
            enabled: true,
            maxTicks: 10,
            reconciliation: ReconciliationConfiguration(
                lookbackTicks: 20,
                smoothingTicks: 5,
                positionThreshold: 0.3
            )
        )

        let config = scene.buildConfiguration()

        #expect(config.prediction.isPredictionEnabled == true)
        #expect(config.prediction.maxPredictionTicks == 10)
        #expect(config.prediction.allowsStateReconciliation == true)
        #expect(config.prediction.reconciliationLookbackTicks == 20)
        #expect(config.prediction.correctionSmoothingTicks == 5)
        #expect(config.prediction.correctionPositionThreshold == 0.3)
    }

    @Test("Multiple prediction modifiers combine correctly")
    func combinedPredictionModifiers() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
        }
        .prediction(enabled: true)
        .prediction(maxTicks: 12)
        .reconciliation(lookbackTicks: 24)
        .correctionSmoothing(ticks: 6)
        .correctionThreshold(position: 0.2)

        let config = scene.buildConfiguration()

        #expect(config.prediction.isPredictionEnabled == true)
        #expect(config.prediction.maxPredictionTicks == 12)
        #expect(config.prediction.reconciliationLookbackTicks == 24)
        #expect(config.prediction.correctionSmoothingTicks == 6)
        #expect(config.prediction.correctionPositionThreshold == 0.2)
    }

    @Test("Default prediction values are used when modifiers not applied")
    func defaultPredictionValuesWithoutModifiers() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
        }

        let config = scene.buildConfiguration()

        // PredictionConfiguration defaults
        #expect(config.prediction.isPredictionEnabled == true)
        #expect(config.prediction.allowsStateReconciliation == true)
        #expect(config.prediction.maxPredictionTicks == 6)
        #expect(config.prediction.reconciliationLookbackTicks == 12)
        #expect(config.prediction.correctionSmoothingTicks == 2)
        #expect(config.prediction.correctionPositionThreshold == 0.05)
    }

    @Test("ReconciliationConfiguration has correct default values")
    func reconciliationConfigurationDefaults() {
        let config = ReconciliationConfiguration.default
        #expect(config.lookbackTicks == 12)
        #expect(config.smoothingTicks == 2)
        #expect(config.positionThreshold == 0.05)
    }

    @Test("Prediction disabled waits for server confirmation")
    func predictionDisabledForTurnBased() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
        }
        .prediction(enabled: false)

        let config = scene.buildConfiguration()
        #expect(config.prediction.isPredictionEnabled == false)
    }

    @Test("Prediction and network configuration work together")
    func predictionAndNetworkTogether() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
        }
        .authority(.hostAuthority)
        .server(host: "localhost", port: 9000)
        // Network config
        .bandwidth(maxBytesPerTick: 4096)
        .sessionTimeout(seconds: 30)
        // Prediction config
        .prediction(enabled: true, maxTicks: 8)
        .correctionSmoothing(ticks: 4)

        let config = scene.buildConfiguration()

        // Network
        #expect(config.networking.authorityMode == .hostAuthority)
        #expect(config.networking.snapshotBroadcast.maxBytesPerTick == 4096)
        #expect(config.networking.sessionRouting.idleTimeoutSeconds == 30)

        // Prediction
        #expect(config.prediction.isPredictionEnabled == true)
        #expect(config.prediction.maxPredictionTicks == 8)
        #expect(config.prediction.correctionSmoothingTicks == 4)
    }
}

// MARK: - Physics Behavior DSL Tests (15.7)

@Suite("Physics Behavior DSL Tests")
struct PhysicsBehaviorDSLTests {

    // MARK: - Sleep Configuration Tests

    @Test(".sleep(threshold:) sets sleep velocity threshold")
    func sleepThresholdModifier() {
        let entity = Sphere(radius: 0.2, color: .blue)
            .simulatable()
            .sleep(threshold: 0.01)

        let scene = NumenScene { entity }
        let compiled = scene.compile()

        guard let simulation = compiled.entities.first?.modifiers.simulation else {
            Issue.record("No simulation modifiers found")
            return
        }

        #expect(simulation.sleepConfiguration?.threshold == 0.01)
        #expect(simulation.sleepConfiguration?.preventSleep == false)
    }

    @Test(".preventSleep() keeps entity always awake")
    func preventSleepModifier() {
        let entity = Sphere(radius: 0.2, color: .blue)
            .simulatable()
            .preventSleep()

        let scene = NumenScene { entity }
        let compiled = scene.compile()

        guard let simulation = compiled.entities.first?.modifiers.simulation else {
            Issue.record("No simulation modifiers found")
            return
        }

        #expect(simulation.sleepConfiguration?.preventSleep == true)
    }

    // MARK: - Initial Force/Impulse Tests

    @Test(".initialForce(_:) sets spawn force")
    func initialForceModifier() {
        let entity = Sphere(radius: 0.2, color: .blue)
            .simulatable()
            .initialForce(SimVec3(x: 0, y: 10, z: 0))

        let scene = NumenScene { entity }
        let compiled = scene.compile()

        guard let simulation = compiled.entities.first?.modifiers.simulation else {
            Issue.record("No simulation modifiers found")
            return
        }

        #expect(simulation.initialForce?.y == 10)
    }

    @Test(".initialForce(x:y:z:) sets spawn force with components")
    func initialForceComponentsModifier() {
        let entity = Sphere(radius: 0.2, color: .blue)
            .simulatable()
            .initialForce(x: 5, y: 10, z: -3)

        let scene = NumenScene { entity }
        let compiled = scene.compile()

        guard let simulation = compiled.entities.first?.modifiers.simulation else {
            Issue.record("No simulation modifiers found")
            return
        }

        #expect(simulation.initialForce?.x == 5)
        #expect(simulation.initialForce?.y == 10)
        #expect(simulation.initialForce?.z == -3)
    }

    @Test(".initialImpulse(_:) sets spawn impulse")
    func initialImpulseModifier() {
        let entity = Sphere(radius: 0.2, color: .blue)
            .simulatable()
            .initialImpulse(SimVec3(x: 5, y: 3, z: 0))

        let scene = NumenScene { entity }
        let compiled = scene.compile()

        guard let simulation = compiled.entities.first?.modifiers.simulation else {
            Issue.record("No simulation modifiers found")
            return
        }

        #expect(simulation.initialImpulse?.x == 5)
        #expect(simulation.initialImpulse?.y == 3)
    }

    @Test(".initialAngularImpulse(_:) sets spawn spin")
    func initialAngularImpulseModifier() {
        let entity = Box(size: 1.0, color: .blue)
            .simulatable()
            .initialAngularImpulse(SimVec3(x: 0, y: 2, z: 0))

        let scene = NumenScene { entity }
        let compiled = scene.compile()

        guard let simulation = compiled.entities.first?.modifiers.simulation else {
            Issue.record("No simulation modifiers found")
            return
        }

        #expect(simulation.initialAngularImpulse?.y == 2)
    }

    // MARK: - Broad Phase Tests

    @Test(".broadPhase(.uniformGrid) sets uniform grid algorithm")
    func broadPhaseUniformGridModifier() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
        }
        .broadPhase(.uniformGrid(cellSize: 2.0))

        let compiled = scene.compile()
        #expect(compiled.configuration.broadPhase != nil)

        let config = scene.buildConfiguration()
        #expect(config.simulation.broadPhase.algorithm == .uniformGrid)
        #expect(config.simulation.broadPhase.gridCellSize == 2.0)
    }

    @Test(".broadPhase(.dynamicBVH) sets BVH algorithm")
    func broadPhaseDynamicBVHModifier() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
        }
        .broadPhase(.dynamicBVH)

        let config = scene.buildConfiguration()
        #expect(config.simulation.broadPhase.algorithm == .dynamicBVH)
    }

    @Test(".broadPhase(.sweepAndPrune) sets sweep-and-prune algorithm")
    func broadPhaseSweepAndPruneModifier() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
        }
        .broadPhase(.sweepAndPrune(axis: .x))

        let config = scene.buildConfiguration()
        #expect(config.simulation.broadPhase.algorithm == .sweepAndPrune)
        #expect(config.simulation.broadPhase.sweepAxis == 0)
    }

    @Test(".broadPhase(.sweepAndPrune(axis: .y)) uses Y axis")
    func broadPhaseSweepAndPruneYAxis() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
        }
        .broadPhase(.sweepAndPrune(axis: .y))

        let config = scene.buildConfiguration()
        #expect(config.simulation.broadPhase.sweepAxis == 1)
    }

    @Test(".broadPhase(.automatic) uses default algorithm")
    func broadPhaseAutomaticModifier() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
        }
        .broadPhase(.automatic)

        let config = scene.buildConfiguration()
        // Default is dynamicBVH
        #expect(config.simulation.broadPhase.algorithm == .dynamicBVH)
    }

    @Test("Default broad phase is dynamicBVH")
    func defaultBroadPhase() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
        }

        let config = scene.buildConfiguration()
        #expect(config.simulation.broadPhase.algorithm == .dynamicBVH)
    }

    // MARK: - Combined Tests

    @Test("Combined physics behavior modifiers")
    func combinedPhysicsBehaviorModifiers() {
        let entity = Sphere(radius: 0.3, color: .red)
            .simulatable()
            .mass(2.0)
            .preventSleep()
            .initialImpulse(x: 10, y: 5, z: 0)
            .initialAngularImpulse(x: 0, y: 1, z: 0)

        let scene = NumenScene { entity }
        .broadPhase(.uniformGrid(cellSize: 3.0))

        let compiled = scene.compile()
        guard let simulation = compiled.entities.first?.modifiers.simulation else {
            Issue.record("No simulation modifiers found")
            return
        }

        #expect(simulation.mass == 2.0)
        #expect(simulation.sleepConfiguration?.preventSleep == true)
        #expect(simulation.initialImpulse?.x == 10)
        #expect(simulation.initialImpulse?.y == 5)
        #expect(simulation.initialAngularImpulse?.y == 1)

        let config = scene.buildConfiguration()
        #expect(config.simulation.broadPhase.algorithm == .uniformGrid)
        #expect(config.simulation.broadPhase.gridCellSize == 3.0)
    }

    @Test("SleepBehaviorConfiguration.alwaysAwake preset")
    func sleepBehaviorAlwaysAwakePreset() {
        let config = SleepBehaviorConfiguration.alwaysAwake
        #expect(config.preventSleep == true)
        #expect(config.threshold == nil)
    }

    @Test("BroadPhaseSettings static presets")
    func broadPhaseSettingsPresets() {
        let uniformGrid = BroadPhaseSettings.uniformGrid
        #expect(uniformGrid.algorithm == .uniformGrid)

        let dynamicBVH = BroadPhaseSettings.dynamicBVH
        #expect(dynamicBVH.algorithm == .dynamicBVH)

        let sweepAndPrune = BroadPhaseSettings.sweepAndPrune
        #expect(sweepAndPrune.algorithm == .sweepAndPrune)
    }
}

// MARK: - Debug & Replay DSL Tests (15.8)

@Suite("Debug & Replay DSL Tests")
struct DebugReplayDSLTests {

    // MARK: - Debug Configuration Types

    @Test("DebugDSLConfiguration default values")
    func debugDSLConfigurationDefaults() {
        let config = DebugDSLConfiguration()

        #expect(config.showColliders == false)
        #expect(config.showContacts == false)
        #expect(config.showForces == false)
        #expect(config.showTrajectories == false)
        #expect(config.trajectoryDuration == 1.0)
        #expect(config.selectionOutlineColor == nil)
        #expect(config.hitFlashEnabled == true)
        #expect(config.logLevel == .info)
        #expect(config.networkTraceEnabled == false)
        #expect(config.determinismChecksEnabled == true)
    }

    @Test("DebugDSLConfiguration physicsDebug preset")
    func debugDSLConfigurationPhysicsDebugPreset() {
        let config = DebugDSLConfiguration.physicsDebug

        #expect(config.showColliders == true)
        #expect(config.showContacts == true)
        #expect(config.showForces == true)
    }

    @Test("DebugLogLevel all cases")
    func debugLogLevelCases() {
        // Verify all levels have correct raw values
        #expect(DebugLogLevel.silent.rawValue == "silent")
        #expect(DebugLogLevel.error.rawValue == "error")
        #expect(DebugLogLevel.warning.rawValue == "warning")
        #expect(DebugLogLevel.info.rawValue == "info")
        #expect(DebugLogLevel.debug.rawValue == "debug")
        #expect(DebugLogLevel.trace.rawValue == "trace")
    }

    @Test("ReplayDSLConfiguration default values")
    func replayDSLConfigurationDefaults() {
        let config = ReplayDSLConfiguration()

        #expect(config.mode == .disabled)
        #expect(config.storagePath == nil)
        #expect(config.autoPlayMostRecent == false)
    }

    @Test("ReplayDSLConfiguration recording factory")
    func replayDSLConfigurationRecording() {
        let config = ReplayDSLConfiguration.recording(path: "~/replays/")

        #expect(config.mode == .recording)
        #expect(config.storagePath == "~/replays/")
    }

    @Test("ReplayDSLConfiguration playback factory")
    func replayDSLConfigurationPlayback() {
        let config = ReplayDSLConfiguration.playback("~/replays/match.replay")

        #expect(config.mode == .playback)
        #expect(config.storagePath == "~/replays/match.replay")
        #expect(config.autoPlayMostRecent == true)
    }

    @Test("ReplayMode all cases")
    func replayModeCases() {
        #expect(ReplayMode.disabled.rawValue == "disabled")
        #expect(ReplayMode.recording.rawValue == "recording")
        #expect(ReplayMode.playback.rawValue == "playback")
    }

    // MARK: - Scene Modifiers

    @Test("debugPhysics modifier sets colliders")
    func debugPhysicsModifierSetsColliders() {
        let scene = NumenScene {
            Box(size: 1.0, color: .red)
        }
        .debugPhysics(showColliders: true)

        let compiled = scene.compile()
        let debug = compiled.configuration.debug

        #expect(debug != nil)
        #expect(debug?.showColliders == true)
        #expect(debug?.showContacts == false)
        #expect(debug?.showForces == false)
    }

    @Test("debugPhysics modifier sets all options")
    func debugPhysicsModifierSetsAllOptions() {
        let scene = NumenScene {
            Box(size: 1.0, color: .red)
        }
        .debugPhysics(showColliders: true, showContacts: true, showForces: true)

        let compiled = scene.compile()
        let debug = compiled.configuration.debug

        #expect(debug?.showColliders == true)
        #expect(debug?.showContacts == true)
        #expect(debug?.showForces == true)
    }

    @Test("debugTrajectories modifier")
    func debugTrajectoriesModifier() {
        let scene = NumenScene {
            Sphere(radius: 0.5, color: .blue)
        }
        .debugTrajectories(enabled: true, duration: 2.5)

        let compiled = scene.compile()
        let debug = compiled.configuration.debug

        #expect(debug?.showTrajectories == true)
        #expect(debug?.trajectoryDuration == 2.5)
    }

    @Test("debugTrajectories modifier default duration")
    func debugTrajectoriesModifierDefaultDuration() {
        let scene = NumenScene {
            Sphere(radius: 0.5, color: .blue)
        }
        .debugTrajectories(enabled: true)

        let compiled = scene.compile()
        let debug = compiled.configuration.debug

        #expect(debug?.showTrajectories == true)
        #expect(debug?.trajectoryDuration == 1.0)
    }

    @Test("debugSelection modifier")
    func debugSelectionModifier() {
        let scene = NumenScene {
            Box(size: 1.0, color: .green)
        }
        .debugSelection(outlineColor: .yellow)

        let compiled = scene.compile()
        let debug = compiled.configuration.debug

        #expect(debug?.selectionOutlineColor == .yellow)
    }

    @Test("debugHitFlash modifier enables")
    func debugHitFlashModifierEnables() {
        let scene = NumenScene {
            Box(size: 1.0, color: .red)
        }
        .debugHitFlash(enabled: true)

        let compiled = scene.compile()
        #expect(compiled.configuration.debug?.hitFlashEnabled == true)
    }

    @Test("debugHitFlash modifier disables")
    func debugHitFlashModifierDisables() {
        let scene = NumenScene {
            Box(size: 1.0, color: .red)
        }
        .debugHitFlash(enabled: false)

        let compiled = scene.compile()
        #expect(compiled.configuration.debug?.hitFlashEnabled == false)
    }

    @Test("debugLog modifier sets level")
    func debugLogModifierSetsLevel() {
        let scene = NumenScene {
            Ground(size: 10)
        }
        .debugLog(level: .trace)

        let compiled = scene.compile()
        #expect(compiled.configuration.debug?.logLevel == .trace)
    }

    @Test("debugLog modifier with all levels")
    func debugLogModifierAllLevels() {
        let levels: [DebugLogLevel] = [.silent, .error, .warning, .info, .debug, .trace]

        for level in levels {
            let scene = NumenScene { Ground(size: 10) }.debugLog(level: level)
            let compiled = scene.compile()
            #expect(compiled.configuration.debug?.logLevel == level)
        }
    }

    @Test("debugNetworkTrace modifier enables")
    func debugNetworkTraceModifierEnables() {
        let scene = NumenScene {
            Ground(size: 10)
        }
        .debugNetworkTrace(enabled: true)

        let compiled = scene.compile()
        #expect(compiled.configuration.debug?.networkTraceEnabled == true)
    }

    @Test("debugDeterminism modifier")
    func debugDeterminismModifier() {
        let scene = NumenScene {
            Ground(size: 10)
        }
        .debugDeterminism(enabled: false)

        let compiled = scene.compile()
        #expect(compiled.configuration.debug?.determinismChecksEnabled == false)
    }

    // MARK: - Replay Modifiers

    @Test("replay recording modifier")
    func replayRecordingModifier() {
        let scene = NumenScene {
            Ground(size: 10)
        }
        .replay(recording: true)

        let compiled = scene.compile()
        let replay = compiled.configuration.replay

        #expect(replay != nil)
        #expect(replay?.mode == .recording)
        #expect(replay?.storagePath == nil)
    }

    @Test("replay recording modifier with path")
    func replayRecordingModifierWithPath() {
        let scene = NumenScene {
            Ground(size: 10)
        }
        .replay(recording: true, path: "~/replays/")

        let compiled = scene.compile()
        let replay = compiled.configuration.replay

        #expect(replay?.mode == .recording)
        #expect(replay?.storagePath == "~/replays/")
    }

    @Test("replay recording modifier disabled")
    func replayRecordingModifierDisabled() {
        let scene = NumenScene {
            Ground(size: 10)
        }
        .replay(recording: false)

        let compiled = scene.compile()
        #expect(compiled.configuration.replay == nil)
    }

    @Test("replay playback modifier")
    func replayPlaybackModifier() {
        let scene = NumenScene {
            Ground(size: 10)
        }
        .replay(playback: "~/replays/match-001.replay")

        let compiled = scene.compile()
        let replay = compiled.configuration.replay

        #expect(replay?.mode == .playback)
        #expect(replay?.storagePath == "~/replays/match-001.replay")
        #expect(replay?.autoPlayMostRecent == true)
    }

    // MARK: - Combined Modifiers

    @Test("combined debug modifiers")
    func combinedDebugModifiers() {
        let scene = NumenScene {
            Box(size: 1.0, color: .blue)
        }
        .debugPhysics(showColliders: true, showContacts: true)
        .debugTrajectories(enabled: true, duration: 3.0)
        .debugLog(level: .debug)
        .debugNetworkTrace(enabled: true)

        let compiled = scene.compile()
        let debug = compiled.configuration.debug

        #expect(debug?.showColliders == true)
        #expect(debug?.showContacts == true)
        #expect(debug?.showTrajectories == true)
        #expect(debug?.trajectoryDuration == 3.0)
        #expect(debug?.logLevel == .debug)
        #expect(debug?.networkTraceEnabled == true)
    }

    @Test("combined debug and replay modifiers")
    func combinedDebugAndReplayModifiers() {
        let scene = NumenScene {
            Sphere(radius: 0.5, color: .cyan)
        }
        .debugPhysics(showColliders: true)
        .debugLog(level: .trace)
        .replay(recording: true, path: "~/game-replays/")

        let compiled = scene.compile()

        #expect(compiled.configuration.debug?.showColliders == true)
        #expect(compiled.configuration.debug?.logLevel == .trace)
        #expect(compiled.configuration.replay?.mode == .recording)
        #expect(compiled.configuration.replay?.storagePath == "~/game-replays/")
    }

    // MARK: - EngineConfiguration Building

    @Test("buildConfiguration generates DebugConfiguration")
    func buildConfigurationGeneratesDebugConfiguration() {
        let scene = NumenScene {
            Ground(size: 10)
        }
        .debugLog(level: .debug)
        .debugNetworkTrace(enabled: true)
        .debugDeterminism(enabled: false)

        let engineConfig = scene.buildConfiguration()

        #expect(engineConfig.debug.logVerbosity == .debug)
        #expect(engineConfig.debug.enableNetworkTracing == true)
        #expect(engineConfig.debug.enableDeterminismChecks == false)
    }

    @Test("buildConfiguration generates ReplayConfiguration for recording")
    func buildConfigurationGeneratesReplayConfigurationRecording() {
        let scene = NumenScene {
            Ground(size: 10)
        }
        .replay(recording: true, path: "/tmp/replays")

        let engineConfig = scene.buildConfiguration()

        #expect(engineConfig.replay.isRecordingEnabled == true)
        #expect(engineConfig.replay.isPlaybackEnabled == false)
        #expect(engineConfig.replay.storageURL != nil)
    }

    @Test("buildConfiguration generates ReplayConfiguration for playback")
    func buildConfigurationGeneratesReplayConfigurationPlayback() {
        let scene = NumenScene {
            Ground(size: 10)
        }
        .replay(playback: "/tmp/replays/match.replay")

        let engineConfig = scene.buildConfiguration()

        #expect(engineConfig.replay.isRecordingEnabled == false)
        #expect(engineConfig.replay.isPlaybackEnabled == true)
        #expect(engineConfig.replay.autoReplayMostRecent == true)
    }

    @Test("buildConfiguration generates VisualOverlayConfiguration")
    func buildConfigurationGeneratesVisualOverlayConfiguration() {
        let scene = NumenScene {
            Ground(size: 10)
        }
        .debugPhysics(showColliders: true)
        .debugTrajectories(enabled: true)
        .debugHitFlash(enabled: false)
        .debugSelection(outlineColor: .yellow)

        let engineConfig = scene.buildConfiguration()
        let visuals = engineConfig.renderer.visuals

        #expect(visuals.showsPhysicsDebug == true)
        #expect(visuals.showsTrajectoryLines == true)
        #expect(visuals.showsHitFlashes == false)
        #expect(visuals.showsSelectionOutlines == true)
    }

    @Test("debugInterpolation modifier enables interpolation debug overlay")
    func debugInterpolationEnablesOverlay() {
        let scene = NumenScene {
            Ground(size: 10)
        }
        .debugInterpolation(true)

        let engineConfig = scene.buildConfiguration()
        let visuals = engineConfig.renderer.visuals

        #expect(visuals.showsInterpolationDebug == true)
    }

    @Test("debugInterpolation defaults to false")
    func debugInterpolationDefaultsToFalse() {
        let scene = NumenScene {
            Ground(size: 10)
        }

        let engineConfig = scene.buildConfiguration()
        let visuals = engineConfig.renderer.visuals

        #expect(visuals.showsInterpolationDebug == false)
    }

    @Test("buildConfiguration default debug and replay")
    func buildConfigurationDefaultDebugAndReplay() {
        let scene = NumenScene {
            Ground(size: 10)
        }

        let engineConfig = scene.buildConfiguration()

        // Default debug settings
        #expect(engineConfig.debug.logVerbosity == .info)
        #expect(engineConfig.debug.enableDeterminismChecks == true)
        #expect(engineConfig.debug.enableNetworkTracing == false)

        // Default replay settings
        #expect(engineConfig.replay.isRecordingEnabled == false)
        #expect(engineConfig.replay.isPlaybackEnabled == false)
    }
}

// MARK: - Dedicated Server DSL Tests (15.9)

@Suite("Dedicated Server DSL Tests")
struct DedicatedServerDSLTests {

    // MARK: - Configuration Types

    @Test("ServerDSLConfiguration default values")
    func serverDSLConfigurationDefaults() {
        let config = ServerDSLConfiguration()

        #expect(config.regionHint == nil)
        #expect(config.advertisesLobby == false)
        #expect(config.metricsEndpoint == nil)
        #expect(config.autoSuspendAfterSecondsIdle == nil)
        #expect(config.maxPlayers == nil)
    }

    @Test("ServerDSLConfiguration region factory")
    func serverDSLConfigurationRegionFactory() {
        let config = ServerDSLConfiguration.region("us-west-2")

        #expect(config.regionHint == "us-west-2")
        #expect(config.advertisesLobby == false)
    }

    @Test("ServerDSLConfiguration publicServer factory")
    func serverDSLConfigurationPublicServerFactory() {
        let config = ServerDSLConfiguration.publicServer(region: "eu-central-1", maxPlayers: 32)

        #expect(config.regionHint == "eu-central-1")
        #expect(config.advertisesLobby == true)
        #expect(config.maxPlayers == 32)
    }

    // MARK: - Scene Modifiers

    @Test("serverRegion modifier")
    func serverRegionModifier() {
        let scene = NumenScene {
            Ground(size: 10)
        }
        .serverRegion("us-east-1")

        let compiled = scene.compile()
        let server = compiled.configuration.server

        #expect(server != nil)
        #expect(server?.regionHint == "us-east-1")
    }

    @Test("serverLobby advertise modifier")
    func serverLobbyAdvertiseModifier() {
        let scene = NumenScene {
            Ground(size: 10)
        }
        .serverLobby(advertise: true)

        let compiled = scene.compile()
        #expect(compiled.configuration.server?.advertisesLobby == true)
    }

    @Test("serverLobby private modifier")
    func serverLobbyPrivateModifier() {
        let scene = NumenScene {
            Ground(size: 10)
        }
        .serverLobby(advertise: false)

        let compiled = scene.compile()
        #expect(compiled.configuration.server?.advertisesLobby == false)
    }

    @Test("serverMetrics modifier")
    func serverMetricsModifier() {
        let scene = NumenScene {
            Ground(size: 10)
        }
        .serverMetrics(endpoint: "http://metrics.example.com/ingest")

        let compiled = scene.compile()
        let server = compiled.configuration.server

        #expect(server?.metricsEndpoint?.absoluteString == "http://metrics.example.com/ingest")
    }

    @Test("serverAutoSuspend modifier")
    func serverAutoSuspendModifier() {
        let scene = NumenScene {
            Ground(size: 10)
        }
        .serverAutoSuspend(afterIdleSeconds: 300)

        let compiled = scene.compile()
        #expect(compiled.configuration.server?.autoSuspendAfterSecondsIdle == 300)
    }

    @Test("serverMaxPlayers modifier")
    func serverMaxPlayersModifier() {
        let scene = NumenScene {
            Ground(size: 10)
        }
        .serverMaxPlayers(16)

        let compiled = scene.compile()
        #expect(compiled.configuration.server?.maxPlayers == 16)
    }

    // MARK: - Combined Modifiers

    @Test("combined server modifiers")
    func combinedServerModifiers() {
        let scene = NumenScene {
            Ground(size: 10)
        }
        .authority(.dedicatedServer)
        .serverRegion("ap-northeast-1")
        .serverLobby(advertise: true)
        .serverMaxPlayers(64)
        .serverAutoSuspend(afterIdleSeconds: 600)
        .serverMetrics(endpoint: "http://localhost:9090/metrics")

        let compiled = scene.compile()
        let server = compiled.configuration.server

        #expect(server?.regionHint == "ap-northeast-1")
        #expect(server?.advertisesLobby == true)
        #expect(server?.maxPlayers == 64)
        #expect(server?.autoSuspendAfterSecondsIdle == 600)
        #expect(server?.metricsEndpoint?.absoluteString == "http://localhost:9090/metrics")
    }

    // MARK: - EngineConfiguration Building

    @Test("buildConfiguration generates DedicatedServerOptions")
    func buildConfigurationGeneratesDedicatedServerOptions() {
        let scene = NumenScene {
            Ground(size: 10)
        }
        .serverRegion("us-west-2")
        .serverLobby(advertise: true)
        .serverMaxPlayers(32)
        .serverAutoSuspend(afterIdleSeconds: 300)

        let engineConfig = scene.buildConfiguration()
        let dedicatedServer = engineConfig.networking.dedicatedServer

        #expect(dedicatedServer != nil)
        #expect(dedicatedServer?.regionHint == "us-west-2")
        #expect(dedicatedServer?.advertisesLobby == true)
        #expect(dedicatedServer?.maxPlayers == 32)
        #expect(dedicatedServer?.autoSuspendAfterSecondsIdle == 300)
    }

    @Test("buildConfiguration nil without server modifiers")
    func buildConfigurationNilWithoutServerModifiers() {
        let scene = NumenScene {
            Ground(size: 10)
        }

        let engineConfig = scene.buildConfiguration()
        #expect(engineConfig.networking.dedicatedServer == nil)
    }

    @Test("buildConfiguration with metrics endpoint")
    func buildConfigurationWithMetricsEndpoint() {
        let scene = NumenScene {
            Ground(size: 10)
        }
        .serverMetrics(endpoint: "https://metrics.numen.io/server")

        let engineConfig = scene.buildConfiguration()
        let dedicatedServer = engineConfig.networking.dedicatedServer

        #expect(dedicatedServer?.metricsEndpoint?.absoluteString == "https://metrics.numen.io/server")
    }

    @Test("server modifiers with authority mode")
    func serverModifiersWithAuthorityMode() {
        let scene = NumenScene {
            Ground(size: 10)
        }
        .authority(.dedicatedServer)
        .serverRegion("eu-west-1")
        .serverMaxPlayers(24)

        let engineConfig = scene.buildConfiguration()

        #expect(engineConfig.networking.authorityMode == .dedicatedServer)
        #expect(engineConfig.networking.dedicatedServer?.regionHint == "eu-west-1")
        #expect(engineConfig.networking.dedicatedServer?.maxPlayers == 24)
    }

    // MARK: - Lag Compensation Modifiers (17.6)

    @Test("lagCompensation enabled modifier")
    func lagCompensationEnabledModifier() {
        let scene = NumenScene {
            Ground(size: 10)
        }
        .lagCompensation(enabled: true)

        let compiled = scene.compile()
        #expect(compiled.configuration.lagCompensation != nil)
        #expect(compiled.configuration.lagCompensation?.enabled == true)
    }

    @Test("lagCompensation disabled modifier")
    func lagCompensationDisabledModifier() {
        let scene = NumenScene {
            Ground(size: 10)
        }
        .lagCompensation(enabled: false)

        let compiled = scene.compile()
        #expect(compiled.configuration.lagCompensation?.enabled == false)
    }

    @Test("lagCompensation maxRewindTicks modifier")
    func lagCompensationMaxRewindTicksModifier() {
        let scene = NumenScene {
            Ground(size: 10)
        }
        .lagCompensation(maxRewindTicks: 6)

        let compiled = scene.compile()
        #expect(compiled.configuration.lagCompensation?.maxRewindTicks == 6)
        #expect(compiled.configuration.lagCompensation?.enabled == true)
    }

    @Test("lagCompensation maxRewindMs modifier")
    func lagCompensationMaxRewindMsModifier() {
        let scene = NumenScene {
            Ground(size: 10)
        }
        .lagCompensation(maxRewindMs: 150)

        let compiled = scene.compile()
        #expect(compiled.configuration.lagCompensation?.maxRewindMs == 150)
        #expect(compiled.configuration.lagCompensation?.enabled == true)
    }

    @Test("lagCompensation combined modifier")
    func lagCompensationCombinedModifier() {
        let scene = NumenScene {
            Ground(size: 10)
        }
        .lagCompensation(enabled: true, maxRewindTicks: 18)

        let compiled = scene.compile()
        #expect(compiled.configuration.lagCompensation?.enabled == true)
        #expect(compiled.configuration.lagCompensation?.maxRewindTicks == 18)
    }

    @Test("lagCompensation full configuration modifier")
    func lagCompensationFullConfigModifier() {
        let config = LagCompensationDSLConfiguration(
            enabled: true,
            maxRewindTicks: 12,
            rewindStaticGeometry: true
        )

        let scene = NumenScene {
            Ground(size: 10)
        }
        .lagCompensation(config)

        let compiled = scene.compile()
        #expect(compiled.configuration.lagCompensation?.enabled == true)
        #expect(compiled.configuration.lagCompensation?.maxRewindTicks == 12)
        #expect(compiled.configuration.lagCompensation?.rewindStaticGeometry == true)
    }

    @Test("debugLagCompensation modifier")
    func debugLagCompensationModifier() {
        let scene = NumenScene {
            Ground(size: 10)
        }
        .debugLagCompensation(enabled: true)

        let compiled = scene.compile()
        #expect(compiled.configuration.showsLagCompensationDebug == true)
    }

    @Test("buildConfiguration generates LagCompensationConfiguration")
    func buildConfigurationGeneratesLagCompensation() {
        let scene = NumenScene {
            Ground(size: 10)
        }
        .lagCompensation(enabled: true, maxRewindTicks: 10)
        .debugLagCompensation(enabled: true)

        let engineConfig = scene.buildConfiguration()

        #expect(engineConfig.lagCompensation.enabled == true)
        #expect(engineConfig.lagCompensation.maxRewindTicks == 10)
        #expect(engineConfig.lagCompensation.showDebugVisualization == true)
    }

    @Test("buildConfiguration lag compensation default values")
    func buildConfigurationLagCompensationDefaults() {
        let scene = NumenScene {
            Ground(size: 10)
        }

        let engineConfig = scene.buildConfiguration()

        // Default: enabled with 12 ticks
        #expect(engineConfig.lagCompensation.enabled == true)
        #expect(engineConfig.lagCompensation.maxRewindTicks == 12)
        #expect(engineConfig.lagCompensation.rewindStaticGeometry == false)
        #expect(engineConfig.lagCompensation.showDebugVisualization == false)
    }

    @Test("lagCompensation maxRewindMs converts to ticks")
    func lagCompensationMsConvertsToTicks() {
        let scene = NumenScene {
            Ground(size: 10)
        }
        .tickRate(60)
        .lagCompensation(maxRewindMs: 100)  // 100ms at 60Hz = 6 ticks

        let engineConfig = scene.buildConfiguration()

        #expect(engineConfig.lagCompensation.maxRewindTicks == 6)
    }

    @Test("LagCompensationDSLConfiguration resolvedMaxRewindTicks")
    func lagCompensationResolvedMaxRewindTicks() {
        // With explicit ticks
        var config = LagCompensationDSLConfiguration(maxRewindTicks: 15)
        #expect(config.resolvedMaxRewindTicks(tickRate: 60) == 15)

        // With milliseconds
        config = LagCompensationDSLConfiguration(maxRewindMs: 200)
        #expect(config.resolvedMaxRewindTicks(tickRate: 60) == 12)  // 200ms * 60 / 1000 = 12

        // With neither (default)
        config = LagCompensationDSLConfiguration()
        #expect(config.resolvedMaxRewindTicks(tickRate: 60) == 12)
    }

    @Test("LagCompensationConfiguration presets")
    func lagCompensationConfigurationPresets() {
        #expect(LagCompensationConfiguration.default.enabled == true)
        #expect(LagCompensationConfiguration.default.maxRewindTicks == 12)

        #expect(LagCompensationConfiguration.highLatency.maxRewindTicks == 18)
        #expect(LagCompensationConfiguration.lowLatency.maxRewindTicks == 6)

        #expect(LagCompensationConfiguration.disabled.enabled == false)
    }

    @Test("LagCompensationConfiguration maxRewindMilliseconds")
    func lagCompensationMillisecondsProperty() {
        let config = LagCompensationConfiguration(maxRewindTicks: 12)
        #expect(config.maxRewindMilliseconds == 200)  // 12 * 1000 / 60 = 200
    }

    // MARK: - Lag Compensation Debug Visualization (17.8)

    @Test("debugLagCompensation with visualization options")
    func debugLagCompensationVisualizationOptions() {
        let scene = NumenScene {
            Ground(size: 10)
        }
        .debugLagCompensation(showGhosts: true, showRaycasts: false, hitDisplayDuration: 2.0)

        let compiled = scene.compile()
        #expect(compiled.configuration.showsLagCompensationDebug == true)
        #expect(compiled.configuration.lagCompensationDebugVisualization != nil)
        #expect(compiled.configuration.lagCompensationDebugVisualization?.showGhosts == true)
        #expect(compiled.configuration.lagCompensationDebugVisualization?.showRaycasts == false)
        #expect(compiled.configuration.lagCompensationDebugVisualization?.hitDisplayDuration == 2.0)
    }

    @Test("debugLagCompensation with preset configuration")
    func debugLagCompensationPresetConfiguration() {
        let scene = NumenScene {
            Ground(size: 10)
        }
        .debugLagCompensation(.ghostsOnly)

        let compiled = scene.compile()
        #expect(compiled.configuration.showsLagCompensationDebug == true)
        #expect(compiled.configuration.lagCompensationDebugVisualization?.showGhosts == true)
        #expect(compiled.configuration.lagCompensationDebugVisualization?.showRaycasts == false)
    }

    @Test("debugLagCompensation raycastsOnly preset")
    func debugLagCompensationRaycastsOnly() {
        let scene = NumenScene {
            Ground(size: 10)
        }
        .debugLagCompensation(.raycastsOnly)

        let compiled = scene.compile()
        #expect(compiled.configuration.showsLagCompensationDebug == true)
        #expect(compiled.configuration.lagCompensationDebugVisualization?.showGhosts == false)
        #expect(compiled.configuration.lagCompensationDebugVisualization?.showCurrentPosition == false)
        #expect(compiled.configuration.lagCompensationDebugVisualization?.showRaycasts == true)
    }

    @Test("LagCompensationDebugVisualization default values")
    func lagCompensationDebugVisualizationDefaults() {
        let config = LagCompensationDebugVisualization()
        #expect(config.showGhosts == true)
        #expect(config.showCurrentPosition == true)
        #expect(config.showRaycasts == true)
        #expect(config.hitDisplayDuration == 1.0)
    }

    @Test("LagCompensationDebugVisualization presets")
    func lagCompensationDebugVisualizationPresets() {
        #expect(LagCompensationDebugVisualization.all.showGhosts == true)
        #expect(LagCompensationDebugVisualization.all.showRaycasts == true)

        #expect(LagCompensationDebugVisualization.ghostsOnly.showGhosts == true)
        #expect(LagCompensationDebugVisualization.ghostsOnly.showRaycasts == false)

        #expect(LagCompensationDebugVisualization.raycastsOnly.showGhosts == false)
        #expect(LagCompensationDebugVisualization.raycastsOnly.showRaycasts == true)
    }
}

// MARK: - Matchmaking DSL Tests (18.9)

@Suite("Matchmaking DSL")
struct MatchmakingDSLTests {

    @Test("GameMode function creates descriptor")
    func gameModeCreatesDescriptor() {
        let mode = GameMode("deathmatch", minPlayers: 2, maxPlayers: 16)

        #expect(mode.name == "deathmatch")
        #expect(mode.minPlayers == 2)
        #expect(mode.maxPlayers == 16)
    }

    @Test("Matchmaking builder collects game modes")
    func matchmakingBuilderCollectsModes() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
        }
        .matchmaking {
            GameMode("deathmatch", minPlayers: 2, maxPlayers: 16)
            GameMode("competitive", minPlayers: 10, maxPlayers: 10)
            GameMode("casual", minPlayers: 2, maxPlayers: 12)
        }

        let compiled = scene.compile()

        #expect(compiled.matchmakingConfig != nil)
        #expect(compiled.matchmakingConfig?.gameModes.count == 3)
        #expect(compiled.matchmakingConfig?.gameModes["deathmatch"]?.minPlayers == 2)
        #expect(compiled.matchmakingConfig?.gameModes["deathmatch"]?.maxPlayers == 16)
        #expect(compiled.matchmakingConfig?.gameModes["competitive"]?.minPlayers == 10)
        #expect(compiled.matchmakingConfig?.gameModes["competitive"]?.maxPlayers == 10)
    }

    @Test("Matchmaking interval modifier")
    func matchmakingIntervalModifier() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
        }
        .matchmakingInterval(.seconds(5))

        let compiled = scene.compile()

        #expect(compiled.matchmakingConfig != nil)
        #expect(compiled.matchmakingConfig?.processInterval == .seconds(5))
    }

    @Test("Matchmaking timeout modifier")
    func matchmakingTimeoutModifier() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
        }
        .matchmakingTimeout(.seconds(300))

        let compiled = scene.compile()

        #expect(compiled.matchmakingConfig != nil)
        #expect(compiled.matchmakingConfig?.maxQueueTime == .seconds(300))
    }

    @Test("Matchmaking preferences modifier")
    func matchmakingPreferencesModifier() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
        }
        .matchmakingPreferences(
            regions: [.usWest1, .usWest2],
            gameMode: "competitive"
        )

        let compiled = scene.compile()

        #expect(compiled.matchmakingConfig != nil)
        #expect(compiled.matchmakingConfig?.defaultPreferences?.regions.contains(.usWest1) == true)
        #expect(compiled.matchmakingConfig?.defaultPreferences?.regions.contains(.usWest2) == true)
        #expect(compiled.matchmakingConfig?.defaultPreferences?.gameMode == "competitive")
    }

    @Test("OnMatchFound callback registration")
    func onMatchFoundCallbackRegistration() {
        let callbackInvoked = LockedValue(false)

        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
        }
        .onMatchFound { _ in
            callbackInvoked.set(true)
        }

        let compiled = scene.compile()

        #expect(compiled.matchmakingCallbacks != nil)
        #expect(compiled.matchmakingCallbacks?.onMatchFoundCallbackID != nil)
    }

    @Test("Full matchmaking configuration")
    func fullMatchmakingConfiguration() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
        }
        .matchmaking {
            GameMode("deathmatch", minPlayers: 2, maxPlayers: 16)
            GameMode("team-deathmatch", minPlayers: 4, maxPlayers: 16)
        }
        .matchmakingInterval(.seconds(2))
        .matchmakingTimeout(.seconds(600))
        .matchmakingPreferences(regions: [.usWest1], gameMode: "deathmatch")

        let compiled = scene.compile()

        // Verify all matchmaking config is present
        #expect(compiled.matchmakingConfig != nil)
        #expect(compiled.matchmakingConfig?.gameModes.count == 2)
        #expect(compiled.matchmakingConfig?.processInterval == .seconds(2))
        #expect(compiled.matchmakingConfig?.maxQueueTime == .seconds(600))
        #expect(compiled.matchmakingConfig?.defaultPreferences?.gameMode == "deathmatch")
    }

    @Test("Matchmaking modifiers chain with other scene modifiers")
    func matchmakingModifiersChain() {
        let scene = NumenScene {
            Sphere(radius: 0.2, color: .blue)
        }
        .tickRate(30)
        .authority(.hostAuthority)
        .matchmaking {
            GameMode("test", minPlayers: 2, maxPlayers: 4)
        }
        .prediction(enabled: true)

        let compiled = scene.compile()

        // Scene config preserved
        #expect(compiled.configuration.tickRate == 30)
        #expect(compiled.configuration.authority == .hostAuthority)
        #expect(compiled.configuration.predictionEnabled == true)

        // Matchmaking config also preserved
        #expect(compiled.matchmakingConfig?.gameModes["test"] != nil)
    }

    @Test("GameModeDescriptor equality")
    func gameModeDescriptorEquality() {
        let mode1 = GameModeDescriptor(name: "test", minPlayers: 2, maxPlayers: 4)
        let mode2 = GameModeDescriptor(name: "test", minPlayers: 2, maxPlayers: 4)
        let mode3 = GameModeDescriptor(name: "other", minPlayers: 2, maxPlayers: 4)

        #expect(mode1 == mode2)
        #expect(mode1 != mode3)
    }

    @Test("MatchmakingDSLConfiguration defaults")
    func matchmakingDSLConfigurationDefaults() {
        let config = MatchmakingDSLConfiguration()

        #expect(config.gameModes.isEmpty)
        #expect(config.processInterval == .seconds(2))
        #expect(config.maxQueueTime == .seconds(600))
        #expect(config.defaultPreferences == nil)
    }

    @Test("DefaultMatchmakingPreferences defaults")
    func defaultMatchmakingPreferencesDefaults() {
        let prefs = DefaultMatchmakingPreferences()

        #expect(prefs.regions.isEmpty)
        #expect(prefs.gameMode == "default")
    }
}
