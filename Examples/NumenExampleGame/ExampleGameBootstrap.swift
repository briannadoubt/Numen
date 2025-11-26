import Foundation
import Numen

/// Lightweight helpers shared between the SwiftUI surface and tests so the
/// example remains deterministic and easy to extend.
public struct ExampleGameBootstrap: Sendable {
    public let mode: ExampleGameMode
    public let playerUUID: UUID

    public init(mode: ExampleGameMode, playerUUID: UUID = UUID()) {
        self.mode = mode
        self.playerUUID = playerUUID
    }

    public func makeEngine(
        rendererHooks: NumenEngine.Hooks = NumenEngine.Hooks(),
        rendererEnabled: Bool = true
    ) -> NumenEngine {
        var configuration = mode.configuration
        configuration = configuration.renderer { config in
            config.callbackDispatch = .mainActor
            config.isRendererEnabled = rendererEnabled
            config.automaticallyCreatesDefaultScene = true
        }
        return NumenEngine(configuration: configuration, hooks: rendererHooks)
    }

    /// Seeds a placeholder controllable entity so movement commands have an
    /// immediate effect and the renderer has something to show.
    public func seedWorld(_ engine: NumenEngine) async {
        let playerID = await engine.playerID(for: playerUUID)
        await engine.updateWorldForTesting { world in
            guard world.entityCount == 0 else { return }
            var entityState = EntityState(id: EntityID(rawValue: 1), controllingPlayer: playerID)
            entityState.flags = [.isDynamic, .isVisible, .isPlayerControlled]
            entityState.transform.position = SimVec3(x: 0, y: 0, z: 0)
            world.upsert(entity: WorldState.Entity(state: entityState))
        }
    }
}

public enum ExampleGameMode: String, CaseIterable, Sendable, Identifiable {
    case singlePlayer
    case host
    case client

    public var id: String { rawValue }

    var configuration: NumenEngine.Configuration {
        switch self {
        case .singlePlayer:
            return .singlePlayer
        case .host:
            return .host
        case .client:
            return .client
        }
    }

    var title: String {
        switch self {
        case .singlePlayer: return "Single Player"
        case .host: return "Host"
        case .client: return "Client"
        }
    }
}
