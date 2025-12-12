import Foundation
import NumenCore
import NumenRuntime
import NumenNetwork

// MARK: - Game Mode Descriptor

/// Describes a game mode for matchmaking configuration.
public struct GameModeDescriptor: Sendable, Equatable {
    /// Name of the game mode (e.g., "deathmatch", "competitive").
    public let name: String

    /// Minimum players required to start a match.
    public let minPlayers: Int

    /// Maximum players allowed in a match.
    public let maxPlayers: Int

    public init(name: String, minPlayers: Int, maxPlayers: Int) {
        self.name = name
        self.minPlayers = minPlayers
        self.maxPlayers = maxPlayers
    }
}

/// Create a game mode descriptor for use in matchmaking configuration.
///
/// Usage:
/// ```swift
/// .matchmaking {
///     GameMode("deathmatch", minPlayers: 2, maxPlayers: 16)
///     GameMode("competitive", minPlayers: 10, maxPlayers: 10)
/// }
/// ```
public func GameMode(
    _ name: String,
    minPlayers: Int,
    maxPlayers: Int
) -> GameModeDescriptor {
    GameModeDescriptor(name: name, minPlayers: minPlayers, maxPlayers: maxPlayers)
}

// MARK: - Matchmaking Builder

/// Result builder for constructing matchmaking game mode configurations.
@resultBuilder
public struct MatchmakingBuilder {
    public static func buildBlock(_ modes: GameModeDescriptor...) -> [GameModeDescriptor] {
        modes
    }

    public static func buildOptional(_ component: [GameModeDescriptor]?) -> [GameModeDescriptor] {
        component ?? []
    }

    public static func buildEither(first component: [GameModeDescriptor]) -> [GameModeDescriptor] {
        component
    }

    public static func buildEither(second component: [GameModeDescriptor]) -> [GameModeDescriptor] {
        component
    }

    public static func buildArray(_ components: [[GameModeDescriptor]]) -> [GameModeDescriptor] {
        components.flatMap { $0 }
    }
}

// MARK: - Matchmaking Configuration Storage

/// DSL configuration for matchmaking.
public struct MatchmakingDSLConfiguration: Sendable, Equatable {
    /// Configured game modes.
    public var gameModes: [String: GameModeConfig]

    /// How often to process matchmaking queues.
    public var processInterval: Duration

    /// Maximum time a player can wait in queue before timeout.
    public var maxQueueTime: Duration

    /// Default matchmaking preferences for queue joins.
    public var defaultPreferences: DefaultMatchmakingPreferences?

    public init(
        gameModes: [String: GameModeConfig] = [:],
        processInterval: Duration = .seconds(2),
        maxQueueTime: Duration = .seconds(600),
        defaultPreferences: DefaultMatchmakingPreferences? = nil
    ) {
        self.gameModes = gameModes
        self.processInterval = processInterval
        self.maxQueueTime = maxQueueTime
        self.defaultPreferences = defaultPreferences
    }
}

/// Default matchmaking preferences for the scene.
public struct DefaultMatchmakingPreferences: Sendable, Equatable {
    /// Preferred regions for matchmaking.
    public var regions: Set<GameRegion>

    /// Default game mode to queue for.
    public var gameMode: String

    public init(regions: Set<GameRegion> = [], gameMode: String = "default") {
        self.regions = regions
        self.gameMode = gameMode
    }
}

// MARK: - Match Found Callback

/// Callback ID for match found events.
public struct MatchFoundCallbackID: Sendable, Equatable, Hashable {
    public let rawValue: UInt64

    public init(rawValue: UInt64) {
        self.rawValue = rawValue
    }
}

/// Registry for match found callbacks.
public final class MatchFoundCallbackRegistry: @unchecked Sendable {
    public typealias MatchFoundCallback = @Sendable (MatchInfo) -> Void

    private var callbacks: [MatchFoundCallbackID: MatchFoundCallback] = [:]
    private var nextID: UInt64 = 1
    private let lock = NSLock()

    public static let shared = MatchFoundCallbackRegistry()

    private init() {}

    public func register(_ callback: @escaping MatchFoundCallback) -> MatchFoundCallbackID {
        lock.lock()
        defer { lock.unlock() }
        let id = MatchFoundCallbackID(rawValue: nextID)
        nextID += 1
        callbacks[id] = callback
        return id
    }

    public func execute(id: MatchFoundCallbackID, matchInfo: MatchInfo) {
        lock.lock()
        let callback = callbacks[id]
        lock.unlock()
        callback?(matchInfo)
    }

    public func clearAll() {
        lock.lock()
        defer { lock.unlock() }
        callbacks.removeAll()
    }
}

// MARK: - Scene Matchmaking Callbacks Storage

/// Storage for scene-level matchmaking event callbacks.
public struct SceneMatchmakingCallbacks: Sendable, Equatable {
    public var onMatchFoundCallbackID: MatchFoundCallbackID?

    public init() {}
}

// MARK: - NumenScene Matchmaking Extensions

extension NumenScene {
    /// Configure matchmaking game modes for the scene.
    ///
    /// Usage:
    /// ```swift
    /// NumenScene {
    ///     Player()
    /// }
    /// .matchmaking {
    ///     GameMode("deathmatch", minPlayers: 2, maxPlayers: 16)
    ///     GameMode("team-deathmatch", minPlayers: 4, maxPlayers: 16)
    ///     GameMode("competitive", minPlayers: 10, maxPlayers: 10)
    ///     GameMode("casual", minPlayers: 2, maxPlayers: 12)
    /// }
    /// ```
    public func matchmaking(
        @MatchmakingBuilder _ builder: () -> [GameModeDescriptor]
    ) -> NumenScene {
        let modes = builder()
        var gameModes: [String: GameModeConfig] = [:]
        for mode in modes {
            gameModes[mode.name] = GameModeConfig(
                minPlayers: mode.minPlayers,
                maxPlayers: mode.maxPlayers
            )
        }

        var copy = self
        if copy.matchmakingConfig == nil {
            copy.matchmakingConfig = MatchmakingDSLConfiguration()
        }
        copy.matchmakingConfig?.gameModes = gameModes
        return copy
    }

    /// Set the matchmaking queue processing interval.
    ///
    /// Controls how often the matchmaker checks for enough players to create matches.
    ///
    /// Usage:
    /// ```swift
    /// NumenScene { ... }
    /// .matchmakingInterval(.seconds(2))  // Check every 2 seconds
    /// ```
    public func matchmakingInterval(_ interval: Duration) -> NumenScene {
        var copy = self
        if copy.matchmakingConfig == nil {
            copy.matchmakingConfig = MatchmakingDSLConfiguration()
        }
        copy.matchmakingConfig?.processInterval = interval
        return copy
    }

    /// Set the maximum time a player can wait in the matchmaking queue.
    ///
    /// Players waiting longer than this are removed from the queue with an expired status.
    ///
    /// Usage:
    /// ```swift
    /// NumenScene { ... }
    /// .matchmakingTimeout(.seconds(300))  // 5 minute timeout
    /// ```
    public func matchmakingTimeout(_ timeout: Duration) -> NumenScene {
        var copy = self
        if copy.matchmakingConfig == nil {
            copy.matchmakingConfig = MatchmakingDSLConfiguration()
        }
        copy.matchmakingConfig?.maxQueueTime = timeout
        return copy
    }

    /// Set default matchmaking preferences for queue joins.
    ///
    /// These preferences are used when a player joins the queue without specifying their own.
    ///
    /// Usage:
    /// ```swift
    /// NumenScene { ... }
    /// .matchmakingPreferences(
    ///     regions: [.usWest1, .usWest2],
    ///     gameMode: "competitive"
    /// )
    /// ```
    public func matchmakingPreferences(
        regions: Set<GameRegion> = [],
        gameMode: String = "default"
    ) -> NumenScene {
        var copy = self
        if copy.matchmakingConfig == nil {
            copy.matchmakingConfig = MatchmakingDSLConfiguration()
        }
        copy.matchmakingConfig?.defaultPreferences = DefaultMatchmakingPreferences(
            regions: regions,
            gameMode: gameMode
        )
        return copy
    }

    /// Register a callback to be invoked when a match is found.
    ///
    /// The callback receives `MatchInfo` containing the server address, port, and auth token.
    ///
    /// Usage:
    /// ```swift
    /// NumenScene { ... }
    /// .onMatchFound { matchInfo in
    ///     print("Connecting to \(matchInfo.serverAddress):\(matchInfo.serverPort)")
    ///     // Connect to the game server
    /// }
    /// ```
    public func onMatchFound(
        _ handler: @escaping @Sendable (MatchInfo) -> Void
    ) -> NumenScene {
        let callbackID = MatchFoundCallbackRegistry.shared.register(handler)
        var copy = self
        if copy.matchmakingCallbacks == nil {
            copy.matchmakingCallbacks = SceneMatchmakingCallbacks()
        }
        copy.matchmakingCallbacks?.onMatchFoundCallbackID = callbackID
        return copy
    }
}
