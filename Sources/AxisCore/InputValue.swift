// AxisCore local fallback implementation for Linux

import Foundation

/// Represents the value of an input event.
public enum InputValue: Sendable, Hashable, Codable {
    case axis(Double)
    case button(pressed: Bool, value: Double)

    /// The scalar representation of the value.
    public var scalar: Double {
        switch self {
        case .axis(let value):
            return value
        case .button(let pressed, let value):
            return pressed ? value : 0
        }
    }

    /// Whether this represents a pressed button.
    public var isPressed: Bool {
        switch self {
        case .axis:
            return false
        case .button(let pressed, _):
            return pressed
        }
    }
}
