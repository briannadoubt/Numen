// AxisCore local fallback implementation for Linux

import Foundation

/// Represents an input event from any device.
public struct InputEvent: Sendable, Hashable, Codable {
    public let elementID: DeviceElementID
    public let value: InputValue
    public let timestamp: TimeInterval

    public init(elementID: DeviceElementID, value: InputValue, timestamp: TimeInterval) {
        self.elementID = elementID
        self.value = value
        self.timestamp = timestamp
    }

    // MARK: - Keyboard Convenience

    public static func keyboard(_ key: KeyboardKey, pressed: Bool, timestamp: TimeInterval = 0) -> InputEvent {
        InputEvent(
            elementID: .keyboard(key),
            value: .button(pressed: pressed, value: pressed ? 1.0 : 0.0),
            timestamp: timestamp
        )
    }

    // MARK: - Mouse Convenience

    public static func mouseButton(_ button: MouseButton, pressed: Bool, timestamp: TimeInterval = 0) -> InputEvent {
        InputEvent(
            elementID: .mouseButton(button),
            value: .button(pressed: pressed, value: pressed ? 1.0 : 0.0),
            timestamp: timestamp
        )
    }

    public static func mouseButton(_ button: MouseButton, pressed: Bool, value: Double, timestamp: TimeInterval) -> InputEvent {
        InputEvent(
            elementID: .mouseButton(button),
            value: .button(pressed: pressed, value: value),
            timestamp: timestamp
        )
    }

    public static func mouseAxis(_ axis: MouseAxis, value: Double, timestamp: TimeInterval = 0) -> InputEvent {
        InputEvent(
            elementID: .mouseAxis(axis),
            value: .axis(value),
            timestamp: timestamp
        )
    }

    // MARK: - Controller Convenience

    public static func controllerButton(_ button: ControllerButton, pressed: Bool, timestamp: TimeInterval = 0) -> InputEvent {
        InputEvent(
            elementID: .controllerButton(button),
            value: .button(pressed: pressed, value: pressed ? 1.0 : 0.0),
            timestamp: timestamp
        )
    }

    public static func controllerButton(_ button: ControllerButton, pressed: Bool, value: Double, timestamp: TimeInterval) -> InputEvent {
        InputEvent(
            elementID: .controllerButton(button),
            value: .button(pressed: pressed, value: value),
            timestamp: timestamp
        )
    }

    public static func controllerAxis(_ axis: ControllerAxis, value: Double, timestamp: TimeInterval = 0) -> InputEvent {
        InputEvent(
            elementID: .controllerAxis(axis),
            value: .axis(value),
            timestamp: timestamp
        )
    }

    // MARK: - TV Remote Convenience

    public static func tvRemoteButton(_ button: TVRemoteButton, pressed: Bool, timestamp: TimeInterval = 0) -> InputEvent {
        InputEvent(
            elementID: .tvRemoteButton(button),
            value: .button(pressed: pressed, value: pressed ? 1.0 : 0.0),
            timestamp: timestamp
        )
    }

    public static func tvRemoteAxis(_ axis: TVRemoteAxis, value: Double, timestamp: TimeInterval = 0) -> InputEvent {
        InputEvent(
            elementID: .tvRemoteAxis(axis),
            value: .axis(value),
            timestamp: timestamp
        )
    }
}
