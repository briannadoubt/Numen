import Foundation
import NumenNetwork
import NumenCore
import Logging

/// State machine managing lobby pre-game flow.
///
/// Handles player gathering, ready states, countdown, and match start.
/// State transitions are atomic and logged for debugging.
public actor LobbyStateMachine {

    // MARK: - Types

    /// Actions that can be applied to the lobby state.
    public enum Action: Sendable {
        /// A player joins the lobby.
        case playerJoin(UUID, displayName: String)

        /// A player leaves the lobby.
        case playerLeave(UUID)

        /// A player updates their ready state.
        case playerReady(UUID, Bool)

        /// Update lobby settings (host only).
        case updateSettings(MutableLobbySettings)

        /// Start the countdown to match (host only).
        case startCountdown

        /// Cancel the countdown (host only).
        case cancelCountdown

        /// Force start immediately (host only, skips countdown).
        case forceStart

        /// Assign a player to a team.
        case setTeam(UUID, team: Int?)

        /// Host kicks a player from the lobby.
        case kickPlayer(UUID)
    }

    /// Errors that can occur during lobby operations.
    public enum LobbyError: Error, Sendable {
        case notHost
        case lobbyFull
        case playerNotFound
        case invalidState(String)
        case minimumPlayersNotReady
        case alreadyInLobby
    }

    /// Delegate for lobby state machine events.
    public protocol Delegate: AnyObject, Sendable {
        func lobby(_ lobby: LobbyStateMachine, didTransitionTo state: LobbyState) async
        func lobby(_ lobby: LobbyStateMachine, playerJoined player: LobbyPlayer) async
        func lobby(_ lobby: LobbyStateMachine, playerLeft playerID: UUID) async
        func lobby(_ lobby: LobbyStateMachine, countdownTick remaining: Int) async
        func lobbyMatchStarting(_ lobby: LobbyStateMachine) async
    }

    // MARK: - Properties

    private var _state: MutableLobbyState
    private let logger: Logger
    private weak var delegate: (any Delegate)?

    /// Current lobby state (immutable snapshot).
    public var state: LobbyState {
        _state.toLobbyState()
    }

    // MARK: - Initialization

    public init(
        lobbyID: UUID,
        lobbyName: String,
        hostPlayerID: UUID,
        hostDisplayName: String,
        settings: MutableLobbySettings = MutableLobbySettings(),
        delegate: (any Delegate)? = nil
    ) {
        let host = MutableLobbyPlayer(
            playerID: hostPlayerID,
            displayName: hostDisplayName,
            isReady: false,
            isHost: true,
            team: nil,
            pingMs: nil
        )

        self._state = MutableLobbyState(
            lobbyID: lobbyID,
            lobbyName: lobbyName,
            hostPlayerID: hostPlayerID,
            players: [host],
            settings: settings,
            status: .waiting,
            countdownRemaining: nil
        )
        self.delegate = delegate
        self.logger = Logger(label: "numen.lobby.\(lobbyID.uuidString.prefix(8))")

        logger.info("Lobby created: \(lobbyName) by \(hostDisplayName)")
    }

    // MARK: - State Queries

    /// Whether the lobby can start (enough players ready).
    public var canStart: Bool {
        let readyCount = _state.players.filter(\.isReady).count
        return readyCount >= _state.settings.minPlayers
    }

    /// Number of players currently in the lobby.
    public var playerCount: Int {
        _state.players.count
    }

    /// Whether the lobby is full.
    public var isFull: Bool {
        _state.players.count >= _state.settings.maxPlayers
    }

    // MARK: - Actions

    /// Apply an action to the lobby state.
    ///
    /// - Parameters:
    ///   - action: The action to apply
    ///   - actorID: The player performing the action (for authorization)
    /// - Returns: The updated lobby state
    /// - Throws: `LobbyError` if the action is invalid
    @discardableResult
    public func apply(_ action: Action, by actorID: UUID) async throws -> LobbyState {
        let oldStatus = _state.status

        switch action {
        case .playerJoin(let playerID, let displayName):
            try await handlePlayerJoin(playerID: playerID, displayName: displayName)

        case .playerLeave(let playerID):
            try await handlePlayerLeave(playerID: playerID)

        case .playerReady(let playerID, let isReady):
            try handlePlayerReady(playerID: playerID, isReady: isReady)

        case .updateSettings(let newSettings):
            try handleUpdateSettings(newSettings, by: actorID)

        case .startCountdown:
            try handleStartCountdown(by: actorID)

        case .cancelCountdown:
            try handleCancelCountdown(by: actorID)

        case .forceStart:
            try await handleForceStart(by: actorID)

        case .setTeam(let playerID, let team):
            try handleSetTeam(playerID: playerID, team: team, by: actorID)

        case .kickPlayer(let playerID):
            try await handleKickPlayer(playerID: playerID, by: actorID)
        }

        // Log state transitions
        if _state.status != oldStatus {
            logger.info("Lobby state transition: \(oldStatus) → \(_state.status)")
            await delegate?.lobby(self, didTransitionTo: state)
        }

        return state
    }

    /// Tick the countdown timer (call once per second).
    ///
    /// - Returns: The updated lobby state
    @discardableResult
    public func tick() async -> LobbyState {
        guard _state.status == .countdown,
              let remaining = _state.countdownRemaining else {
            return state
        }

        let newRemaining = remaining - 1

        if newRemaining <= 0 {
            logger.info("Countdown complete, starting match")
            _state.status = .starting
            _state.countdownRemaining = nil
            await delegate?.lobbyMatchStarting(self)
        } else {
            _state.countdownRemaining = newRemaining
            await delegate?.lobby(self, countdownTick: newRemaining)
        }

        await delegate?.lobby(self, didTransitionTo: state)
        return state
    }

    /// Transition to in-game state (called after all players have loaded).
    public func transitionToInGame() async {
        guard _state.status == .starting else { return }

        _state.status = .inGame
        logger.info("Match started, lobby now in game")
        await delegate?.lobby(self, didTransitionTo: state)
    }

    // MARK: - Private Handlers

    private func handlePlayerJoin(playerID: UUID, displayName: String) async throws {
        guard _state.status == .waiting else {
            throw LobbyError.invalidState("Cannot join during \(_state.status)")
        }

        guard !_state.players.contains(where: { $0.playerID == playerID }) else {
            throw LobbyError.alreadyInLobby
        }

        guard _state.players.count < _state.settings.maxPlayers else {
            throw LobbyError.lobbyFull
        }

        let player = MutableLobbyPlayer(
            playerID: playerID,
            displayName: displayName,
            isReady: false,
            isHost: false,
            team: nil,
            pingMs: nil
        )

        _state.players.append(player)
        logger.info("Player joined: \(displayName) (\(playerID))")

        await delegate?.lobby(self, playerJoined: player.toLobbyPlayer())
    }

    private func handlePlayerLeave(playerID: UUID) async throws {
        guard let index = _state.players.firstIndex(where: { $0.playerID == playerID }) else {
            throw LobbyError.playerNotFound
        }

        let player = _state.players[index]
        _state.players.remove(at: index)
        logger.info("Player left: \(player.displayName)")

        await delegate?.lobby(self, playerLeft: playerID)

        // Check if we need to cancel countdown
        if _state.status == .countdown {
            let readyCount = _state.players.filter(\.isReady).count
            if readyCount < _state.settings.minPlayers {
                logger.info("Player left during countdown, not enough players ready")
                _state.status = .waiting
                _state.countdownRemaining = nil
            }
        }

        // Handle host leaving
        if player.isHost && !_state.players.isEmpty {
            // Migrate host to first player
            _state.players[0].isHost = true
            _state.hostPlayerID = _state.players[0].playerID
            logger.info("Host migrated to: \(_state.players[0].displayName)")
        }
    }

    private func handlePlayerReady(playerID: UUID, isReady: Bool) throws {
        guard let index = _state.players.firstIndex(where: { $0.playerID == playerID }) else {
            throw LobbyError.playerNotFound
        }

        _state.players[index].isReady = isReady
        logger.debug("Player \(isReady ? "ready" : "not ready"): \(_state.players[index].displayName)")
    }

    private func handleUpdateSettings(_ newSettings: MutableLobbySettings, by actorID: UUID) throws {
        guard actorID == _state.hostPlayerID else {
            throw LobbyError.notHost
        }

        guard _state.status == .waiting else {
            throw LobbyError.invalidState("Cannot update settings during \(_state.status)")
        }

        _state.settings = newSettings
        logger.info("Settings updated by host")
    }

    private func handleStartCountdown(by actorID: UUID) throws {
        guard actorID == _state.hostPlayerID else {
            throw LobbyError.notHost
        }

        guard _state.status == .waiting else {
            throw LobbyError.invalidState("Cannot start countdown from \(_state.status)")
        }

        let readyCount = _state.players.filter(\.isReady).count
        guard readyCount >= _state.settings.minPlayers else {
            throw LobbyError.minimumPlayersNotReady
        }

        _state.status = .countdown
        _state.countdownRemaining = _state.settings.countdownSeconds
        logger.info("Countdown started: \(_state.settings.countdownSeconds) seconds")
    }

    private func handleCancelCountdown(by actorID: UUID) throws {
        guard actorID == _state.hostPlayerID else {
            throw LobbyError.notHost
        }

        guard _state.status == .countdown else {
            throw LobbyError.invalidState("Not in countdown")
        }

        _state.status = .waiting
        _state.countdownRemaining = nil
        logger.info("Countdown canceled by host")
    }

    private func handleForceStart(by actorID: UUID) async throws {
        guard actorID == _state.hostPlayerID else {
            throw LobbyError.notHost
        }

        guard _state.status == .waiting || _state.status == .countdown else {
            throw LobbyError.invalidState("Cannot force start from \(_state.status)")
        }

        _state.status = .starting
        _state.countdownRemaining = nil
        logger.info("Force start by host")
        await delegate?.lobbyMatchStarting(self)
    }

    private func handleSetTeam(playerID: UUID, team: Int?, by actorID: UUID) throws {
        // Players can set their own team, or host can assign anyone
        guard actorID == playerID || actorID == _state.hostPlayerID else {
            throw LobbyError.notHost
        }

        guard let index = _state.players.firstIndex(where: { $0.playerID == playerID }) else {
            throw LobbyError.playerNotFound
        }

        _state.players[index].team = team
        logger.debug("Player team set: \(_state.players[index].displayName) → team \(team?.description ?? "none")")
    }

    private func handleKickPlayer(playerID: UUID, by actorID: UUID) async throws {
        guard actorID == _state.hostPlayerID else {
            throw LobbyError.notHost
        }

        guard playerID != _state.hostPlayerID else {
            throw LobbyError.invalidState("Cannot kick yourself")
        }

        try await handlePlayerLeave(playerID: playerID)
        logger.info("Player kicked by host: \(playerID)")
    }
}

// MARK: - Mutable Internal Types

/// Mutable internal player state for state machine.
struct MutableLobbyPlayer: Sendable {
    let playerID: UUID
    let displayName: String
    var isReady: Bool
    var isHost: Bool
    var team: Int?
    var pingMs: Int?

    func toLobbyPlayer() -> LobbyPlayer {
        LobbyPlayer(
            playerID: playerID,
            displayName: displayName,
            isReady: isReady,
            isHost: isHost,
            team: team,
            pingMs: pingMs
        )
    }
}

/// Mutable lobby settings for configuration.
public struct MutableLobbySettings: Sendable {
    /// Minimum players required to start.
    public var minPlayers: Int

    /// Maximum players allowed.
    public var maxPlayers: Int

    /// Countdown duration in seconds.
    public var countdownSeconds: Int

    /// Game mode identifier.
    public var gameMode: String

    /// Map name.
    public var mapName: String

    /// Whether lobby is publicly visible.
    public var isPublic: Bool

    /// Whether lobby has a password.
    public var hasPassword: Bool

    /// Custom settings.
    public var customSettings: [String: String]

    public init(
        minPlayers: Int = 2,
        maxPlayers: Int = 8,
        countdownSeconds: Int = 5,
        gameMode: String = "default",
        mapName: String = "default",
        isPublic: Bool = true,
        hasPassword: Bool = false,
        customSettings: [String: String] = [:]
    ) {
        self.minPlayers = minPlayers
        self.maxPlayers = maxPlayers
        self.countdownSeconds = countdownSeconds
        self.gameMode = gameMode
        self.mapName = mapName
        self.isPublic = isPublic
        self.hasPassword = hasPassword
        self.customSettings = customSettings
    }

    func toLobbySettings() -> LobbySettings {
        LobbySettings(
            gameMode: gameMode,
            mapName: mapName,
            maxPlayers: maxPlayers,
            isPublic: isPublic,
            hasPassword: hasPassword,
            customSettings: customSettings
        )
    }
}

/// Mutable internal lobby state.
struct MutableLobbyState: Sendable {
    let lobbyID: UUID
    let lobbyName: String
    var hostPlayerID: UUID
    var players: [MutableLobbyPlayer]
    var settings: MutableLobbySettings
    var status: LobbyStatus
    var countdownRemaining: Int?

    func toLobbyState() -> LobbyState {
        LobbyState(
            lobbyID: lobbyID,
            lobbyName: lobbyName,
            hostPlayerID: hostPlayerID,
            players: players.map { $0.toLobbyPlayer() },
            settings: settings.toLobbySettings(),
            status: status,
            countdownSeconds: countdownRemaining
        )
    }
}
