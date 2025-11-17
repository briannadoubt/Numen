import AxisCore
import Foundation

/// Lightweight wrapper around Axis input events that becomes the shared
/// command format passed through the rest of the engine. Keeping the payload
/// here ensures downstream modules never need to import Axis directly.
public struct PlayerCommandPayload: Sendable {
    public let playerID: UUID
    public let inputEvent: InputEvent

    public init(playerID: UUID, inputEvent: InputEvent) {
        self.playerID = playerID
        self.inputEvent = inputEvent
    }
}

public extension PlayerCommandPayload {
    /// Convenience helper for creating button-style commands during scaffolding
    /// or tests. This keeps scaffolding deterministic while we bring the real
    /// command schema online in later phases.
    static func button(
        playerID: UUID,
        key: KeyboardKey,
        pressed: Bool,
        device: InputDevice = .keyboard
    ) -> PlayerCommandPayload {
        let event = InputEvent.keyboard(key, pressed: pressed)
        return PlayerCommandPayload(playerID: playerID, inputEvent: event)
    }
}
