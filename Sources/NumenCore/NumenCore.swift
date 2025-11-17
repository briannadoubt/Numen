import AxisCore
import Foundation

/// Lightweight wrapper around Axis input events captured at the platform edge.
/// Downstream layers turn these payloads into `PlayerCommand` instances so the
/// entire engine can share a deterministic schema.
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

public extension PlayerCommandPayload {
    /// Converts the raw Axis payload into the canonical `PlayerCommand` struct,
    /// preserving the originating UUID for diagnostics while swapping in the
    /// strongly typed `PlayerID` that downstream modules expect.
    func canonicalCommand(
        playerID: PlayerID,
        tick: Tick,
        issuedAt: SimTime,
        schemaVersion: UInt8 = PlayerCommand.currentSchemaVersion
    ) -> PlayerCommand {
        PlayerCommand.fromAxisPayload(
            self,
            playerID: playerID,
            tick: tick,
            issuedAt: issuedAt,
            schemaVersion: schemaVersion
        )
    }
}
