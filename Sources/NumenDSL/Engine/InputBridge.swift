import AxisCore
import Foundation
import NumenCore
import NumenRuntime

// Type alias to disambiguate DSL KeyboardKey from Axis KeyboardKey
typealias DSLKeyboardKey = NumenDSL.KeyboardKey
typealias AxisKeyboardKey = AxisCore.KeyboardKey

/// Bridges DSL input callbacks to the NumenEngine command system.
/// This class manages input state and generates PlayerCommandPayloads
/// that can be submitted to the engine.
@MainActor
public final class InputBridge: @unchecked Sendable {
    /// The local player's UUID for single-player scenarios.
    public private(set) var localPlayerUUID: UUID = UUID()

    /// Current directional input state (accumulated from WASD/arrows/sticks).
    private var currentDirection: DirectionInput = .zero

    /// Current look direction (mouse/gaze).
    private var currentLook: DirectionInput = .zero

    /// Pending actions to be included in the next command.
    private var pendingActions: [ActionType] = []

    /// Entity bindings for input routing.
    private var entityBindings: [EntityID: InputBindings] = [:]

    /// Tracks which entity is controlled by the local player.
    private var localControlledEntity: EntityID?

    /// Current state of all tracked keys (for multi-key callbacks).
    private var keyStates: [KeyboardKey: Bool] = [:]

    /// Camera yaw for camera-relative movement. Set by the camera controller.
    public var cameraYaw: SimAngle = .zero

    /// Whether to use camera-relative movement direction.
    public var useCameraRelativeMovement: Bool = true

    public init() {}

    // MARK: - Configuration

    /// Register input bindings for an entity.
    public func registerBindings(
        for entityID: EntityID,
        bindings: InputBindings,
        controller: EntityController?,
        actionBindings: [ActionType: KeyboardKey] = [:]
    ) {
        entityBindings[entityID] = bindings

        // Track locally controlled entity
        if case .local = controller {
            localControlledEntity = entityID
        }

        // Register action bindings (key -> action)
        for (action, key) in actionBindings {
            self.actionBindings[key] = action
        }
    }

    /// Set the local player UUID.
    public func setLocalPlayer(uuid: UUID) {
        localPlayerUUID = uuid
    }

    // MARK: - Input Processing

    /// Process a directional input (WASD, arrows, gamepad sticks).
    public func processDirectionInput(_ direction: DirectionInput, type: InputType) {
        // Execute callbacks for entities with this input type bound
        for (_, bindings) in entityBindings {
            for binding in bindings.bindings {
                if binding.inputType == type {
                    InputCallbackRegistry.shared.executeDirectionCallback(id: binding.callbackID, input: direction)
                }
            }
        }

        // Update current direction state
        currentDirection = direction
    }

    /// Process a key input.
    public func processKeyInput(_ key: KeyboardKey, pressed: Bool) {
        // Update key state
        keyStates[key] = pressed

        // Execute callbacks for entities with this key bound
        for (_, bindings) in entityBindings {
            for binding in bindings.bindings {
                if case .key(let boundKey) = binding.inputType, boundKey == key {
                    InputCallbackRegistry.shared.executeKeyCallback(id: binding.callbackID, pressed: pressed)
                }
            }
        }

        // Check if this key is part of any multi-key binding and trigger those callbacks
        processMultiKeyInput()
    }

    /// Process a gamepad button input.
    public func processGamepadButton(_ button: GamepadButton, pressed: Bool, value: Float) {
        let input = GamepadButtonInput(button: button, pressed: pressed, value: value)

        for (_, bindings) in entityBindings {
            for binding in bindings.bindings {
                if case .gamepadButton(let boundButton) = binding.inputType, boundButton == button {
                    InputCallbackRegistry.shared.executeGamepadButtonCallback(id: binding.callbackID, input: input)
                }
            }
        }
    }

    /// Process multi-key input - called when any watched key changes.
    /// This sends the current state of all watched keys to the callback.
    public func processMultiKeyInput() {
        for (_, bindings) in entityBindings {
            for binding in bindings.bindings {
                if case .keys(let watchedKeys) = binding.inputType {
                    // Build state dictionary for watched keys
                    var states: [KeyboardKey: Bool] = [:]
                    for key in watchedKeys {
                        states[key] = keyStates[key] ?? false
                    }
                    let input = KeysInput(states: states)
                    InputCallbackRegistry.shared.executeKeysCallback(id: binding.callbackID, input: input)
                }
            }
        }
    }

    /// Process a tap gesture.
    public func processTap(location: SimVec3, screenX: Float, screenY: Float) {
        let input = TapInput(location: location, screenPosition: (x: screenX, y: screenY))

        for (_, bindings) in entityBindings {
            for binding in bindings.bindings {
                if case .tap = binding.inputType {
                    InputCallbackRegistry.shared.executeTapCallback(id: binding.callbackID, input: input)
                }
            }
        }
    }

    /// Process a drag gesture.
    public func processDrag(delta: DirectionInput, velocity: DirectionInput, phase: DragInput.DragPhase) {
        let input = DragInput(delta: delta, velocity: velocity, phase: phase)

        for (_, bindings) in entityBindings {
            for binding in bindings.bindings {
                if case .drag = binding.inputType {
                    InputCallbackRegistry.shared.executeDragCallback(id: binding.callbackID, input: input)
                }
            }
        }
    }

    /// Queue an action intent (from input callbacks).
    public func queueAction(_ action: ActionType) {
        if !pendingActions.contains(where: { $0 == action }) {
            pendingActions.append(action)
        }
    }

    /// Set movement intent (from input callbacks).
    public func setMovement(_ direction: DirectionInput) {
        currentDirection = direction
    }

    // MARK: - Command Generation

    /// Generate a PlayerCommandPayload from the current input state.
    /// Call this each frame to submit accumulated input to the engine.
    public func generateCommandPayload() -> PlayerCommandPayload? {
        // Only generate if there's meaningful input
        guard currentDirection.isActive || !pendingActions.isEmpty else {
            return nil
        }

        // Create an InputEvent that will be properly decoded by PlayerCommand.fromAxisPayload
        // We use the left stick axis which maps to movement vectors
        let inputEvent = createMovementInputEvent()

        let payload = PlayerCommandPayload(
            playerID: localPlayerUUID,
            inputEvent: inputEvent
        )

        // Clear pending actions after generating command
        pendingActions.removeAll()

        return payload
    }

    /// Create an InputEvent representing current movement.
    /// Uses gamepad left stick axes which are properly handled by PlayerCommand.
    private func createMovementInputEvent() -> InputEvent {
        // Use the left stick X axis for horizontal movement
        // The PlayerCommand system will handle this properly
        let elementID = DeviceElementID.controllerAxis(ControllerAxis.leftStickX)
        return InputEvent(
            elementID: elementID,
            value: .axis(Double(currentDirection.x)),
            timestamp: Date().timeIntervalSince1970
        )
    }

    /// Generates command payloads for current input state (actions only).
    /// Movement is handled separately via `getCurrentMovementVector()`.
    public func generateCommandPayloads() -> [PlayerCommandPayload] {
        guard !pendingActions.isEmpty else {
            return []
        }

        var payloads: [PlayerCommandPayload] = []
        let timestamp = Date().timeIntervalSince1970

        // Generate action commands
        for action in pendingActions {
            let actionEvent = InputEvent(
                elementID: elementForAction(action),
                value: .button(pressed: true, value: 1.0),
                timestamp: timestamp
            )
            payloads.append(PlayerCommandPayload(playerID: localPlayerUUID, inputEvent: actionEvent))
        }

        pendingActions.removeAll()
        return payloads
    }

    /// Returns the current movement vector in world space (X, Z).
    /// This is used for direct world state updates, bypassing the Axis input system
    /// to properly handle combined diagonal movement.
    public func getCurrentMovementVector() -> SimVec3 {
        guard currentDirection.isActive else { return .zero }

        let moveX = currentDirection.x   // A/D: left negative, right positive
        let moveZ = -currentDirection.y  // W/S: W is forward (negative Z, away from camera), S is back (positive Z)

        // Rotate movement by camera yaw if camera-relative movement is enabled
        if useCameraRelativeMovement && (moveX != 0 || moveZ != 0) {
            let rotated = rotateMovementByCamera(x: moveX, z: moveZ)
            return SimVec3(x: rotated.x, y: 0, z: rotated.z)
        }

        // Return as world-space vector (X = left/right, Y = 0, Z = forward/back)
        return SimVec3(x: moveX, y: 0, z: moveZ)
    }

    /// Returns the raw directional input as a 2D vector (x = strafe, y = forward).
    /// This is NOT rotated by camera yaw - use for CharacterControllers that
    /// handle their own camera-relative rotation.
    public func getRawDirectionalInput() -> SimVec2 {
        guard currentDirection.isActive else { return .zero }
        // x = strafe (A/D: left negative, right positive)
        // y = forward (W/S: W positive, S negative)
        return SimVec2(x: currentDirection.x, y: currentDirection.y)
    }

    /// Rotate movement direction by camera yaw so WASD moves relative to where camera faces.
    private func rotateMovementByCamera(x: Float, z: Float) -> (x: Float, z: Float) {
        // Input: x = strafe (right positive), z = forward (negative = away from camera)
        // Camera yaw: angle the camera is rotated around Y axis
        // We need to rotate in the opposite direction of camera yaw to align movement with camera view
        let cosYaw = Foundation.cos(-cameraYaw.radians)
        let sinYaw = Foundation.sin(-cameraYaw.radians)

        // Rotate the input vector by negative camera yaw
        // This transforms local input (relative to camera) to world space
        let worldX = x * cosYaw - z * sinYaw
        let worldZ = x * sinYaw + z * cosYaw

        return (worldX, worldZ)
    }

    private func elementForAction(_ action: ActionType) -> DeviceElementID {
        switch action {
        case .jump:
            return DeviceElementID.keyboard(AxisKeyboardKey.space)
        case .primary:
            return DeviceElementID.mouseButton(.left)
        case .secondary:
            return DeviceElementID.mouseButton(.right)
        case .interact:
            return DeviceElementID.keyboard(AxisKeyboardKey.e)
        case .ability1:
            return DeviceElementID(device: "dsl", element: "ability1")
        case .ability2:
            return DeviceElementID(device: "dsl", element: "ability2")
        case .menu:
            return DeviceElementID.keyboard(AxisKeyboardKey.escape)
        case .custom(let name):
            return DeviceElementID(device: "dsl", element: "custom_\(name)")
        }
    }

    // MARK: - Platform Input Conversion

    /// Convert a platform keyboard event to DSL input.
    /// Call this from your platform input handler.
    public func handleKeyboardEvent(key: KeyboardKey, pressed: Bool) {
        // Process the key
        processKeyInput(key, pressed: pressed)

        // Check if this key is bound to an action
        if let action = actionBindings[key] {
            let currentState = actionStates[action] ?? (pressed: false, held: false)
            if pressed && !currentState.held {
                // New press this frame
                actionStates[action] = (pressed: true, held: true)
            } else if pressed {
                // Continuing to hold
                actionStates[action] = (pressed: currentState.pressed, held: true)
            } else {
                // Released
                actionStates[action] = (pressed: false, held: false)
            }
        }

        // If WASD/arrows, also update direction
        let direction = directionForKey(key, pressed: pressed)
        if let dir = direction {
            processDirectionInput(dir, type: isWASD(key) ? .wasd : .arrows)
        }
    }

    /// Convert platform gamepad input to DSL input.
    public func handleGamepadStick(leftX: Float, leftY: Float, rightX: Float, rightY: Float) {
        if leftX != 0 || leftY != 0 {
            let direction = DirectionInput(x: leftX, y: leftY)
            processDirectionInput(direction, type: .gamepadLeftStick)
        }

        if rightX != 0 || rightY != 0 {
            let direction = DirectionInput(x: rightX, y: rightY)
            processDirectionInput(direction, type: .gamepadRightStick)
        }
    }

    /// Convert platform gamepad button to DSL input.
    public func handleGamepadButton(_ button: GamepadButton, pressed: Bool, value: Float = 1.0) {
        processGamepadButton(button, pressed: pressed, value: value)
    }

    // MARK: - Helpers

    private func isWASD(_ key: KeyboardKey) -> Bool {
        switch key {
        case .w, .a, .s, .d:
            return true
        default:
            return false
        }
    }

    private func isArrow(_ key: KeyboardKey) -> Bool {
        switch key {
        case .up, .down, .left, .right:
            return true
        default:
            return false
        }
    }

    /// Accumulated WASD state for direction calculation.
    private var wasdState: [KeyboardKey: Bool] = [:]

    /// Action state tracking - maps action type to (pressedThisFrame, currentlyHeld).
    private var actionStates: [ActionType: (pressed: Bool, held: Bool)] = [:]

    /// Default action bindings (key -> action).
    /// Can be customized via DSL.
    private var actionBindings: [KeyboardKey: ActionType] = [
        .space: .jump
    ]

    private func directionForKey(_ key: KeyboardKey, pressed: Bool) -> DirectionInput? {
        guard isWASD(key) || isArrow(key) else { return nil }

        // Update state
        wasdState[key] = pressed

        // Calculate accumulated direction
        var x: Float = 0
        var y: Float = 0

        if wasdState[.w] == true || wasdState[.up] == true { y += 1 }
        if wasdState[.s] == true || wasdState[.down] == true { y -= 1 }
        if wasdState[.d] == true || wasdState[.right] == true { x += 1 }
        if wasdState[.a] == true || wasdState[.left] == true { x -= 1 }

        // Normalize diagonal movement
        let length = (x * x + y * y).squareRoot()
        if length > 1 {
            x /= length
            y /= length
        }

        return DirectionInput(x: x, y: y)
    }

    // MARK: - Action State Queries

    /// Returns whether an action was pressed this frame.
    public func isActionPressed(_ action: ActionType) -> Bool {
        actionStates[action]?.pressed ?? false
    }

    /// Returns whether an action is currently held.
    public func isActionHeld(_ action: ActionType) -> Bool {
        actionStates[action]?.held ?? false
    }

    /// Clear the pressed flag for an action (call after processing).
    public func clearActionPressed(_ action: ActionType) {
        if var state = actionStates[action] {
            state.pressed = false
            actionStates[action] = state
        }
    }

    /// Clear all pressed flags (call at end of frame).
    public func clearAllActionPressed() {
        for (action, state) in actionStates {
            actionStates[action] = (pressed: false, held: state.held)
        }
    }

    // MARK: - Action Bindings

    /// Bind a key to an action.
    public func bindAction(_ action: ActionType, to key: KeyboardKey) {
        actionBindings[key] = action
    }

    /// Remove action binding for a key.
    public func unbindKey(_ key: KeyboardKey) {
        actionBindings.removeValue(forKey: key)
    }

    // MARK: - Legacy Jump Accessors (convenience)

    /// Returns whether jump was pressed this frame.
    public func isJumpPressed() -> Bool {
        isActionPressed(.jump)
    }

    /// Returns whether jump is currently held.
    public func isJumpHeld() -> Bool {
        isActionHeld(.jump)
    }

    /// Clear the jump pressed flag (call after processing).
    public func clearJumpPressed() {
        clearActionPressed(.jump)
    }

    // MARK: - Reset

    /// Reset all input state.
    public func reset() {
        currentDirection = .zero
        currentLook = .zero
        pendingActions.removeAll()
        wasdState.removeAll()
        keyStates.removeAll()
        actionStates.removeAll()
    }
}
