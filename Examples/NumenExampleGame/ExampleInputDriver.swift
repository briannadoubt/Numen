#if canImport(SwiftUI)
import SwiftUI
import AxisCore
import Foundation
import Numen

@MainActor
final class ExampleInputDriver: ObservableObject {
    enum Direction: CaseIterable {
        case forward
        case backward
        case left
        case right
    }

    private let engine: NumenEngine
    private let playerUUID: UUID
    private var movementTask: Task<Void, Never>?

    init(engine: NumenEngine, playerUUID: UUID) {
        self.engine = engine
        self.playerUUID = playerUUID
    }

    func pulse(_ direction: Direction) {
        enqueue(direction)
        restartHoldLoop(direction)
    }

    func stopPulsing() {
        movementTask?.cancel()
        movementTask = nil
    }

    func triggerInteract() {
        Task { await engine.enqueueInput(.button(playerID: playerUUID, key: .e, pressed: true)) }
    }

    private func enqueue(_ direction: Direction) {
        switch direction {
        case .forward:
            Task { await engine.enqueueInput(.button(playerID: playerUUID, key: .w, pressed: true)) }
        case .backward:
            Task { await engine.enqueueInput(.button(playerID: playerUUID, key: .s, pressed: true)) }
        case .left:
            Task { await engine.enqueueInput(.button(playerID: playerUUID, key: .a, pressed: true)) }
        case .right:
            Task { await engine.enqueueInput(.button(playerID: playerUUID, key: .d, pressed: true)) }
        }
    }

    private func restartHoldLoop(_ direction: Direction) {
        movementTask?.cancel()
        movementTask = Task { [weak self] in
            guard let self else { return }
            while !Task.isCancelled {
                enqueue(direction)
                try? await Task.sleep(for: .milliseconds(140))
            }
        }
    }
}
#endif
