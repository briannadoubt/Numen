// AxisCore local fallback implementation for Linux

import Foundation

/// Identifies a specific input element on a device.
public struct DeviceElementID: Sendable, Hashable, Codable {
    public let device: String
    public let element: String

    public init(device: String, element: String) {
        self.device = device
        self.element = element
    }

    // MARK: - Convenience Constructors

    public static func keyboard(_ key: KeyboardKey) -> DeviceElementID {
        DeviceElementID(device: InputDevice.keyboard.identifier, element: key.identifier)
    }

    public static func mouseButton(_ button: MouseButton) -> DeviceElementID {
        DeviceElementID(device: InputDevice.mouse.identifier, element: button.identifier)
    }

    public static func mouseAxis(_ axis: MouseAxis) -> DeviceElementID {
        DeviceElementID(device: InputDevice.mouse.identifier, element: axis.identifier)
    }

    public static func controllerButton(_ button: ControllerButton) -> DeviceElementID {
        DeviceElementID(device: InputDevice.gameController.identifier, element: button.identifier)
    }

    public static func controllerAxis(_ axis: ControllerAxis) -> DeviceElementID {
        DeviceElementID(device: InputDevice.gameController.identifier, element: axis.identifier)
    }

    public static func tvRemoteButton(_ button: TVRemoteButton) -> DeviceElementID {
        DeviceElementID(device: InputDevice.tvRemote.identifier, element: button.identifier)
    }

    public static func tvRemoteAxis(_ axis: TVRemoteAxis) -> DeviceElementID {
        DeviceElementID(device: InputDevice.tvRemote.identifier, element: axis.identifier)
    }
}
