import AxisCore
import Foundation
import NumenCore

/// Simple input queue that the simulation kernel will eventually consume.
/// For now it demonstrates how Axis events flow into the simulation layer
/// without leaking transport or renderer details.
public final class SimulationInputBuffer {
    private var pendingCommands: [PlayerCommandPayload] = []
    private let lock = NSLock()

    public init() {}

    public func enqueue(_ command: PlayerCommandPayload) {
        lock.withLock {
            pendingCommands.append(command)
        }
    }

    /// Convenience helper for tests to fabricate keyboard events directly
    /// inside the simulation layer.
    public func enqueueKeyboardEvent(playerID: UUID, key: KeyboardKey, pressed: Bool) {
        enqueue(.button(playerID: playerID, key: key, pressed: pressed))
    }

    public func drain() -> [PlayerCommandPayload] {
        lock.withLock {
            let commands = pendingCommands
            // Release capacity after spikes so long-running sessions don't pin large buffers.
            pendingCommands.removeAll(keepingCapacity: false)
            return commands
        }
    }
}

private extension NSLock {
    func withLock<T>(_ execute: () -> T) -> T {
        lock()
        defer { unlock() }
        return execute()
    }
}
