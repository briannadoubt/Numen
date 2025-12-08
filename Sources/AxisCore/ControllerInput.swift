// AxisCore local fallback implementation for Linux

import Foundation

/// Game controller axes.
public enum ControllerAxis: String, Sendable, Hashable, Codable, CaseIterable {
    case leftStickX
    case leftStickY
    case rightStickX
    case rightStickY
    case dpadX
    case dpadY
    case leftTrigger
    case rightTrigger

    public var identifier: String {
        "controller_axis_\(rawValue)"
    }
}

/// Game controller buttons.
public enum ControllerButton: String, Sendable, Hashable, Codable, CaseIterable {
    case south       // A on Xbox, Cross on PlayStation
    case east        // B on Xbox, Circle on PlayStation
    case west        // X on Xbox, Square on PlayStation
    case north       // Y on Xbox, Triangle on PlayStation
    case leftBumper
    case rightBumper
    case leftStick
    case rightStick
    case menu
    case options
    case home

    public var identifier: String {
        "controller_button_\(rawValue)"
    }
}
