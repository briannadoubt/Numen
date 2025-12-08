// AxisCore local fallback implementation for Linux

import Foundation

/// Mouse buttons.
public enum MouseButton: String, Sendable, Hashable, Codable, CaseIterable {
    case left
    case right
    case middle
    case button4
    case button5

    public var identifier: String {
        "mouse_button_\(rawValue)"
    }
}

/// Mouse axes (movement and scroll).
public enum MouseAxis: String, Sendable, Hashable, Codable, CaseIterable {
    case pointerDeltaX
    case pointerDeltaY
    case scrollX
    case scrollY

    public var identifier: String {
        "mouse_axis_\(rawValue)"
    }
}
