import Foundation
import NumenCore

/// Unique identifier for a state within an animation state machine.
@frozen
public struct AnimationStateID: Sendable, Hashable, Codable, ExpressibleByStringLiteral {
    public typealias StringLiteralType = String

    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public init(stringLiteral value: StringLiteralType) {
        self.init(rawValue: value)
    }
}

/// Represents a single state in an animation state machine.
///
/// Each state plays an animation clip and can transition to other states
/// based on conditions.
@frozen
public struct AnimationState: Sendable, Codable, Hashable {
    /// Unique identifier for this state.
    public let id: AnimationStateID

    /// The animation clip to play in this state.
    public var clipID: AnimationClipID

    /// Whether the animation should loop.
    public var loops: Bool

    /// Playback speed multiplier (1.0 = normal speed).
    public var speed: Float

    /// Optional motion extraction (root motion).
    public var extractRootMotion: Bool

    public init(
        id: AnimationStateID,
        clipID: AnimationClipID,
        loops: Bool = true,
        speed: Float = 1.0,
        extractRootMotion: Bool = false
    ) {
        self.id = id
        self.clipID = clipID
        self.loops = loops
        self.speed = speed
        self.extractRootMotion = extractRootMotion
    }

    /// Convenience initializer using strings.
    public init(
        _ name: String,
        clip: String,
        loops: Bool = true,
        speed: Float = 1.0
    ) {
        self.init(
            id: AnimationStateID(rawValue: name),
            clipID: AnimationClipID(rawValue: clip),
            loops: loops,
            speed: speed
        )
    }
}
