// AxisCore local fallback implementation for Linux
// This provides the same API as the external Axis package

import Foundation

/// Represents the type of input device.
public enum InputDevice: String, Sendable, Hashable, Codable {
    case keyboard
    case mouse
    case gameController
    case tvRemote
    case unknown

    public var identifier: String {
        rawValue
    }
}
