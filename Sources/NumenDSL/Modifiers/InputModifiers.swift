import Foundation
import NumenCore

// MARK: - Input Types

/// Types of input that can be attached to an entity.
public enum InputType: Sendable, Equatable {
    /// WASD keyboard movement (returns normalized direction)
    case wasd
    /// Arrow key movement (returns normalized direction)
    case arrows
    /// Single key press/release
    case key(KeyboardKey)
    /// Multiple key states
    case keys([KeyboardKey])
    /// Tap/click gesture
    case tap
    /// Drag gesture
    case drag
    /// Look direction (mouse/gaze)
    case look
    /// Gamepad left stick
    case gamepadLeftStick
    /// Gamepad right stick
    case gamepadRightStick
    /// Gamepad button
    case gamepadButton(GamepadButton)
}

/// Gamepad buttons
public enum GamepadButton: String, Sendable, Equatable {
    case a, b, x, y
    case leftBumper, rightBumper
    case leftTrigger, rightTrigger
    case start, select
    case dpadUp, dpadDown, dpadLeft, dpadRight
}

/// Keyboard keys for input binding
public enum KeyboardKey: String, Sendable, Equatable, CaseIterable {
    // Letters
    case a, b, c, d, e, f, g, h, i, j, k, l, m
    case n, o, p, q, r, s, t, u, v, w, x, y, z
    // Numbers
    case num0, num1, num2, num3, num4, num5, num6, num7, num8, num9
    // Special
    case space, enter, escape, tab, backspace
    case shift, control, alt, command
    // Arrows
    case up, down, left, right

    /// Convert to Axis KeyboardKey identifier
    var axisIdentifier: String {
        switch self {
        case .space: return "key_space"
        case .enter: return "key_enter"
        case .escape: return "key_escape"
        case .tab: return "key_tab"
        case .backspace: return "key_backspace"
        case .shift: return "key_shift"
        case .control: return "key_control"
        case .alt: return "key_alt"
        case .command: return "key_command"
        case .up: return "key_up"
        case .down: return "key_down"
        case .left: return "key_left"
        case .right: return "key_right"
        default: return "key_\(rawValue)"
        }
    }
}

// MARK: - Input Callback Types

/// Direction input (normalized 2D vector)
public struct DirectionInput: Sendable {
    public let x: Float
    public let y: Float

    public init(x: Float, y: Float) {
        self.x = x
        self.y = y
    }

    public static let zero = DirectionInput(x: 0, y: 0)

    /// Convert to 3D vector (XZ plane)
    public var asSimVec3: SimVec3 {
        SimVec3(x: x, y: 0, z: y)
    }

    /// Magnitude of the direction
    public var magnitude: Float {
        (x * x + y * y).squareRoot()
    }

    /// Whether this direction is non-zero
    public var isActive: Bool {
        magnitude > 0.01
    }
}

/// Key state input
public struct KeyInput: Sendable {
    public let key: KeyboardKey
    public let pressed: Bool

    public init(key: KeyboardKey, pressed: Bool) {
        self.key = key
        self.pressed = pressed
    }
}

/// Multi-key state input
public struct KeysInput: Sendable {
    public let states: [KeyboardKey: Bool]

    public init(states: [KeyboardKey: Bool]) {
        self.states = states
    }

    public func isPressed(_ key: KeyboardKey) -> Bool {
        states[key] ?? false
    }
}

/// Tap/click input
public struct TapInput: Sendable {
    public let location: SimVec3
    public let screenPosition: (x: Float, y: Float)

    public init(location: SimVec3, screenPosition: (x: Float, y: Float)) {
        self.location = location
        self.screenPosition = screenPosition
    }
}

/// Drag gesture input
public struct DragInput: Sendable {
    public let delta: DirectionInput
    public let velocity: DirectionInput
    public let phase: DragPhase

    public enum DragPhase: Sendable {
        case began, changed, ended, cancelled
    }

    public init(delta: DirectionInput, velocity: DirectionInput, phase: DragPhase) {
        self.delta = delta
        self.velocity = velocity
        self.phase = phase
    }
}

/// Gamepad button input
public struct GamepadButtonInput: Sendable {
    public let button: GamepadButton
    public let pressed: Bool
    public let value: Float // For analog triggers

    public init(button: GamepadButton, pressed: Bool, value: Float = 0) {
        self.button = button
        self.pressed = pressed
        self.value = value
    }
}

// MARK: - Input Binding Storage

/// Stores input bindings for an entity
public struct InputBindings: Sendable, Equatable {
    /// Input bindings with their callback IDs
    public var bindings: [InputBinding] = []

    public init() {}

    public init(bindings: [InputBinding]) {
        self.bindings = bindings
    }

    public struct InputBinding: Sendable, Equatable {
        public let inputType: InputType
        public let callbackID: InputCallbackID

        public init(inputType: InputType, callbackID: InputCallbackID) {
            self.inputType = inputType
            self.callbackID = callbackID
        }
    }
}

/// Identifier for input callbacks
public struct InputCallbackID: Sendable, Equatable, Hashable {
    public let rawValue: UInt64

    public init(rawValue: UInt64) {
        self.rawValue = rawValue
    }
}

// MARK: - Controllable Modifier

/// Who controls an entity
public enum EntityController: Sendable, Equatable {
    /// Local player (single-player or this client)
    case local
    /// Specific player by ID
    case player(PlayerID)
    /// AI controlled (no player input)
    case ai
}

// MARK: - Input Modifiers on Entities

public struct InputModifiers: Sendable, Equatable {
    /// Who controls this entity
    public var controller: EntityController?
    /// Input bindings
    public var bindings: InputBindings = InputBindings()
    /// Action key bindings (action -> key)
    public var actionBindings: [ActionType: KeyboardKey] = [:]

    public init() {}
}

// MARK: - ActionType Hashable

extension ActionType: Hashable {
    public func hash(into hasher: inout Hasher) {
        switch self {
        case .jump: hasher.combine(0)
        case .primary: hasher.combine(1)
        case .secondary: hasher.combine(2)
        case .interact: hasher.combine(3)
        case .ability1: hasher.combine(4)
        case .ability2: hasher.combine(5)
        case .menu: hasher.combine(6)
        case .custom(let name): hasher.combine(7); hasher.combine(name)
        }
    }
}

// MARK: - Entity Modifier Extensions

extension EntityModifiable {
    /// Make this entity controllable by a player.
    public func controllable(by controller: EntityController) -> Self {
        withDescriptor { descriptor in
            ensureInputModifiers(&descriptor)
            descriptor.modifiers.input?.controller = controller
        }
    }

    /// Bind an action to a keyboard key.
    ///
    /// Example:
    /// ```swift
    /// Sphere(radius: 0.3, color: .blue)
    ///     .bindAction(.jump, to: .space)
    ///     .bindAction(.interact, to: .e)
    /// ```
    public func bindAction(_ action: ActionType, to key: KeyboardKey) -> Self {
        withDescriptor { descriptor in
            ensureInputModifiers(&descriptor)
            descriptor.modifiers.input?.actionBindings[action] = key
        }
    }

    /// Bind directional input (WASD, arrows, sticks) to this entity.
    /// Used for: `.wasd`, `.arrows`, `.gamepadLeftStick`, `.gamepadRightStick`, `.look`
    public func onInput(_ type: InputType, handler: @escaping @Sendable (DirectionInput) -> Void) -> Self {
        let callbackID = InputCallbackRegistry.shared.registerDirectionCallback(handler)
        return withDescriptor { descriptor in
            ensureInputModifiers(&descriptor)
            descriptor.modifiers.input?.bindings.bindings.append(
                InputBindings.InputBinding(inputType: type, callbackID: callbackID)
            )
        }
    }

    /// Bind single key input to this entity.
    /// The handler receives `true` when pressed, `false` when released.
    public func onKey(_ key: KeyboardKey, handler: @escaping @Sendable (Bool) -> Void) -> Self {
        let callbackID = InputCallbackRegistry.shared.registerKeyCallback(handler)
        return withDescriptor { descriptor in
            ensureInputModifiers(&descriptor)
            descriptor.modifiers.input?.bindings.bindings.append(
                InputBindings.InputBinding(inputType: .key(key), callbackID: callbackID)
            )
        }
    }

    /// Bind gamepad button input to this entity.
    public func onButton(_ button: GamepadButton, handler: @escaping @Sendable (GamepadButtonInput) -> Void) -> Self {
        let callbackID = InputCallbackRegistry.shared.registerGamepadButtonCallback(handler)
        return withDescriptor { descriptor in
            ensureInputModifiers(&descriptor)
            descriptor.modifiers.input?.bindings.bindings.append(
                InputBindings.InputBinding(inputType: .gamepadButton(button), callbackID: callbackID)
            )
        }
    }

    /// Bind multiple keys to this entity.
    /// The handler receives a `KeysInput` with the state of all watched keys.
    public func onKeys(_ keys: [KeyboardKey], handler: @escaping @Sendable (KeysInput) -> Void) -> Self {
        let callbackID = InputCallbackRegistry.shared.registerKeysCallback(handler)
        return withDescriptor { descriptor in
            ensureInputModifiers(&descriptor)
            descriptor.modifiers.input?.bindings.bindings.append(
                InputBindings.InputBinding(inputType: .keys(keys), callbackID: callbackID)
            )
        }
    }

    /// Bind tap/click gesture to this entity.
    public func onTap(handler: @escaping @Sendable (TapInput) -> Void) -> Self {
        let callbackID = InputCallbackRegistry.shared.registerTapCallback(handler)
        return withDescriptor { descriptor in
            ensureInputModifiers(&descriptor)
            descriptor.modifiers.input?.bindings.bindings.append(
                InputBindings.InputBinding(inputType: .tap, callbackID: callbackID)
            )
        }
    }

    /// Bind drag gesture to this entity.
    public func onDrag(handler: @escaping @Sendable (DragInput) -> Void) -> Self {
        let callbackID = InputCallbackRegistry.shared.registerDragCallback(handler)
        return withDescriptor { descriptor in
            ensureInputModifiers(&descriptor)
            descriptor.modifiers.input?.bindings.bindings.append(
                InputBindings.InputBinding(inputType: .drag, callbackID: callbackID)
            )
        }
    }
}

private func ensureInputModifiers(_ descriptor: inout EntityDescriptor) {
    if descriptor.modifiers.input == nil {
        descriptor.modifiers.input = InputModifiers()
    }
}

// MARK: - Command Helpers

/// Context for building player commands from input callbacks.
/// Provided to input handlers that need to generate simulation commands.
public struct InputCommandContext: Sendable {
    public let entityID: EntityID
    public let tick: Tick
    public let deltaTime: Float

    public init(entityID: EntityID, tick: Tick, deltaTime: Float) {
        self.entityID = entityID
        self.tick = tick
        self.deltaTime = deltaTime
    }
}

/// Helper functions for generating common player commands.
/// These can be called from input handlers to produce simulation effects.
public enum InputCommands {
    /// Create a movement intent from directional input.
    /// The direction is automatically normalized and clamped.
    public static func move(_ direction: DirectionInput) -> MovementIntent {
        MovementIntent(
            x: SimMath.clamp(direction.x, min: -1, max: 1),
            y: SimMath.clamp(direction.y, min: -1, max: 1)
        )
    }

    /// Create a jump intent.
    public static func jump() -> ActionIntent {
        ActionIntent(action: .jump)
    }

    /// Create a primary action intent (attack, interact, etc).
    public static func primaryAction() -> ActionIntent {
        ActionIntent(action: .primary)
    }

    /// Create a secondary action intent.
    public static func secondaryAction() -> ActionIntent {
        ActionIntent(action: .secondary)
    }

    /// Create a custom action intent.
    public static func action(_ action: ActionType) -> ActionIntent {
        ActionIntent(action: action)
    }
}

/// Movement intent from input.
public struct MovementIntent: Sendable {
    public let x: Float
    public let y: Float

    public init(x: Float, y: Float) {
        self.x = x
        self.y = y
    }

    public static let zero = MovementIntent(x: 0, y: 0)

    /// Convert to 3D direction vector (XZ plane movement).
    public var asDirection: SimVec3 {
        SimVec3(x: x, y: 0, z: y)
    }
}

/// Action intent from input.
public struct ActionIntent: Sendable {
    public let action: ActionType

    public init(action: ActionType) {
        self.action = action
    }
}

/// Types of discrete actions.
public enum ActionType: Sendable, Equatable {
    case jump
    case primary
    case secondary
    case interact
    case ability1
    case ability2
    case menu
    case custom(String)
}

// MARK: - Input Callback Registry

/// Registry for input callbacks, similar to TickCallbackRegistry.
public final class InputCallbackRegistry: @unchecked Sendable {
    public typealias DirectionCallback = @Sendable (DirectionInput) -> Void
    public typealias KeyCallback = @Sendable (Bool) -> Void
    public typealias KeysCallback = @Sendable (KeysInput) -> Void
    public typealias GamepadButtonCallback = @Sendable (GamepadButtonInput) -> Void
    public typealias TapCallback = @Sendable (TapInput) -> Void
    public typealias DragCallback = @Sendable (DragInput) -> Void

    private var directionCallbacks: [InputCallbackID: DirectionCallback] = [:]
    private var keyCallbacks: [InputCallbackID: KeyCallback] = [:]
    private var keysCallbacks: [InputCallbackID: KeysCallback] = [:]
    private var gamepadButtonCallbacks: [InputCallbackID: GamepadButtonCallback] = [:]
    private var tapCallbacks: [InputCallbackID: TapCallback] = [:]
    private var dragCallbacks: [InputCallbackID: DragCallback] = [:]
    private var nextID: UInt64 = 1
    private let lock = NSLock()

    public static let shared = InputCallbackRegistry()

    private init() {}

    public func registerDirectionCallback(_ callback: @escaping DirectionCallback) -> InputCallbackID {
        lock.lock()
        defer { lock.unlock() }
        let id = InputCallbackID(rawValue: nextID)
        nextID += 1
        directionCallbacks[id] = callback
        return id
    }

    public func registerKeyCallback(_ callback: @escaping KeyCallback) -> InputCallbackID {
        lock.lock()
        defer { lock.unlock() }
        let id = InputCallbackID(rawValue: nextID)
        nextID += 1
        keyCallbacks[id] = callback
        return id
    }

    public func registerGamepadButtonCallback(_ callback: @escaping GamepadButtonCallback) -> InputCallbackID {
        lock.lock()
        defer { lock.unlock() }
        let id = InputCallbackID(rawValue: nextID)
        nextID += 1
        gamepadButtonCallbacks[id] = callback
        return id
    }

    public func registerKeysCallback(_ callback: @escaping KeysCallback) -> InputCallbackID {
        lock.lock()
        defer { lock.unlock() }
        let id = InputCallbackID(rawValue: nextID)
        nextID += 1
        keysCallbacks[id] = callback
        return id
    }

    public func registerTapCallback(_ callback: @escaping TapCallback) -> InputCallbackID {
        lock.lock()
        defer { lock.unlock() }
        let id = InputCallbackID(rawValue: nextID)
        nextID += 1
        tapCallbacks[id] = callback
        return id
    }

    public func registerDragCallback(_ callback: @escaping DragCallback) -> InputCallbackID {
        lock.lock()
        defer { lock.unlock() }
        let id = InputCallbackID(rawValue: nextID)
        nextID += 1
        dragCallbacks[id] = callback
        return id
    }

    public func executeDirectionCallback(id: InputCallbackID, input: DirectionInput) {
        lock.lock()
        let callback = directionCallbacks[id]
        lock.unlock()
        callback?(input)
    }

    public func executeKeyCallback(id: InputCallbackID, pressed: Bool) {
        lock.lock()
        let callback = keyCallbacks[id]
        lock.unlock()
        callback?(pressed)
    }

    public func executeGamepadButtonCallback(id: InputCallbackID, input: GamepadButtonInput) {
        lock.lock()
        let callback = gamepadButtonCallbacks[id]
        lock.unlock()
        callback?(input)
    }

    public func executeKeysCallback(id: InputCallbackID, input: KeysInput) {
        lock.lock()
        let callback = keysCallbacks[id]
        lock.unlock()
        callback?(input)
    }

    public func executeTapCallback(id: InputCallbackID, input: TapInput) {
        lock.lock()
        let callback = tapCallbacks[id]
        lock.unlock()
        callback?(input)
    }

    public func executeDragCallback(id: InputCallbackID, input: DragInput) {
        lock.lock()
        let callback = dragCallbacks[id]
        lock.unlock()
        callback?(input)
    }

    public func clearAll() {
        lock.lock()
        defer { lock.unlock() }
        directionCallbacks.removeAll()
        keyCallbacks.removeAll()
        keysCallbacks.removeAll()
        gamepadButtonCallbacks.removeAll()
        tapCallbacks.removeAll()
        dragCallbacks.removeAll()
    }
}
