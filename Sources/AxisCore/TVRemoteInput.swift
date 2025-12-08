// AxisCore local fallback implementation for Linux

import Foundation

/// Apple TV remote buttons.
public enum TVRemoteButton: String, Sendable, Hashable, Codable, CaseIterable {
    case menu
    case playPause
    case select

    public var identifier: String {
        "tvremote_button_\(rawValue)"
    }
}

/// Apple TV remote axes (touch surface).
public enum TVRemoteAxis: String, Sendable, Hashable, Codable, CaseIterable {
    case dpadX
    case dpadY
    case touchX
    case touchY

    public var identifier: String {
        "tvremote_axis_\(rawValue)"
    }
}
