import Foundation
import NumenCore
import NumenNetwork
import Logging

/// Server-side coordinator for match start sequence.
///
/// Waits for expected players to connect after lobby countdown,
/// tracks connection status, and signals when the match can begin.
public actor MatchStartCoordinator {

    // MARK: - Types

    /// Result of waiting for players to connect.
    public enum Result: Sendable {
        /// All expected players connected successfully.
        case allConnected([UUID])

        /// Timeout occurred, some players missing.
        case timeout(connected: [UUID], missing: [UUID])

        /// Match was canceled.
        case canceled
    }

    /// Connection state for a player.
    public struct PlayerConnectionState: Sendable {
        public let playerID: UUID
        public let displayName: String
        public let token: String
        public var connected: Bool
        public var loadProgress: Float  // 0.0 to 1.0
        public var connectionTime: Date?

        public init(
            playerID: UUID,
            displayName: String,
            token: String
        ) {
            self.playerID = playerID
            self.displayName = displayName
            self.token = token
            self.connected = false
            self.loadProgress = 0.0
            self.connectionTime = nil
        }
    }

    /// Delegate for coordinator events.
    public protocol Delegate: AnyObject, Sendable {
        func coordinator(_ coordinator: MatchStartCoordinator, playerConnected playerID: UUID) async
        func coordinator(_ coordinator: MatchStartCoordinator, playerDisconnected playerID: UUID) async
        func coordinator(_ coordinator: MatchStartCoordinator, playerLoadProgress playerID: UUID, progress: Float) async
        func coordinatorAllPlayersReady(_ coordinator: MatchStartCoordinator) async
        func coordinator(_ coordinator: MatchStartCoordinator, timedOut result: Result) async
    }

    // MARK: - Properties

    private let matchID: UUID
    private var expectedPlayers: [UUID: PlayerConnectionState]
    private let timeout: Duration
    private let logger: Logger

    private var waitContinuation: CheckedContinuation<Result, Never>?
    private var timeoutTask: Task<Void, Never>?
    private var isCanceled: Bool = false

    private weak var delegate: (any Delegate)?

    /// Match identifier.
    public nonisolated let id: UUID

    /// Total expected player count.
    public var expectedPlayerCount: Int {
        expectedPlayers.count
    }

    /// Currently connected player count.
    public var connectedPlayerCount: Int {
        expectedPlayers.values.filter(\.connected).count
    }

    /// Whether all expected players have connected.
    public var allPlayersConnected: Bool {
        expectedPlayers.values.allSatisfy(\.connected)
    }

    /// IDs of connected players.
    public var connectedPlayerIDs: [UUID] {
        expectedPlayers.values.filter(\.connected).map(\.playerID)
    }

    /// IDs of players still expected (not yet connected).
    public var pendingPlayerIDs: [UUID] {
        expectedPlayers.values.filter { !$0.connected }.map(\.playerID)
    }

    // MARK: - Initialization

    public init(
        matchID: UUID,
        expectedPlayers: [(playerID: UUID, displayName: String, token: String)],
        timeout: Duration = .seconds(30),
        delegate: (any Delegate)? = nil
    ) {
        self.matchID = matchID
        self.id = matchID
        self.timeout = timeout
        self.delegate = delegate
        self.logger = Logger(label: "numen.match-coordinator.\(matchID.uuidString.prefix(8))")

        var playerDict: [UUID: PlayerConnectionState] = [:]
        for player in expectedPlayers {
            playerDict[player.playerID] = PlayerConnectionState(
                playerID: player.playerID,
                displayName: player.displayName,
                token: player.token
            )
        }
        self.expectedPlayers = playerDict

        logger.info("Match coordinator created for \(expectedPlayers.count) players")
    }

    /// Convenience initializer with player IDs and generated tokens.
    public init(
        matchID: UUID,
        playerIDs: [UUID],
        timeout: Duration = .seconds(30),
        delegate: (any Delegate)? = nil
    ) {
        let players = playerIDs.map { id in
            (playerID: id, displayName: "Player", token: UUID().uuidString)
        }
        self.init(
            matchID: matchID,
            expectedPlayers: players,
            timeout: timeout,
            delegate: delegate
        )
    }

    // MARK: - Connection Management

    /// Record a player connection.
    ///
    /// - Parameters:
    ///   - playerID: The player's ID
    ///   - token: Authentication token to validate
    /// - Returns: Whether the connection was accepted
    @discardableResult
    public func playerConnected(playerID: UUID, token: String) async -> Bool {
        guard var state = expectedPlayers[playerID] else {
            logger.warning("Unknown player attempted to connect: \(playerID)")
            return false
        }

        guard state.token == token else {
            logger.warning("Invalid token for player: \(playerID)")
            return false
        }

        guard !state.connected else {
            logger.warning("Player already connected: \(playerID)")
            return true  // Already connected is fine
        }

        state.connected = true
        state.connectionTime = Date()
        expectedPlayers[playerID] = state

        logger.info("Player connected: \(playerID) (\(connectedPlayerCount)/\(expectedPlayerCount))")

        await delegate?.coordinator(self, playerConnected: playerID)

        // Check if all connected
        if allPlayersConnected {
            logger.info("All players connected!")
            await delegate?.coordinatorAllPlayersReady(self)
            completeWait(result: .allConnected(connectedPlayerIDs))
        }

        return true
    }

    /// Record a player disconnection during the loading phase.
    public func playerDisconnected(playerID: UUID) async {
        guard var state = expectedPlayers[playerID], state.connected else {
            return
        }

        state.connected = false
        state.connectionTime = nil
        expectedPlayers[playerID] = state

        logger.warning("Player disconnected: \(playerID)")
        await delegate?.coordinator(self, playerDisconnected: playerID)
    }

    /// Update a player's loading progress.
    public func updateLoadProgress(playerID: UUID, progress: Float) async {
        guard var state = expectedPlayers[playerID] else {
            return
        }

        state.loadProgress = progress
        expectedPlayers[playerID] = state

        await delegate?.coordinator(self, playerLoadProgress: playerID, progress: progress)
    }

    // MARK: - Wait for Players

    /// Wait for all players to connect or timeout.
    ///
    /// Returns when all players connect, timeout occurs, or canceled.
    public func waitForPlayers() async -> Result {
        guard !isCanceled else {
            return .canceled
        }

        // Already all connected
        if allPlayersConnected {
            return .allConnected(connectedPlayerIDs)
        }

        // Start timeout timer
        startTimeoutTimer()

        // Wait for completion
        return await withCheckedContinuation { continuation in
            self.waitContinuation = continuation
        }
    }

    /// Cancel the wait and cleanup.
    public func cancel() async {
        isCanceled = true
        timeoutTask?.cancel()
        timeoutTask = nil

        completeWait(result: .canceled)

        logger.info("Match coordinator canceled")
    }

    // MARK: - Token Validation

    /// Get the expected auth token for a player.
    public func expectedToken(for playerID: UUID) -> String? {
        expectedPlayers[playerID]?.token
    }

    /// Validate an auth token for a player.
    public func validateToken(_ token: String, for playerID: UUID) -> Bool {
        guard let expected = expectedPlayers[playerID] else {
            return false
        }
        return expected.token == token
    }

    // MARK: - State Query

    /// Get connection state for a specific player.
    public func connectionState(for playerID: UUID) -> PlayerConnectionState? {
        expectedPlayers[playerID]
    }

    /// Get all player connection states.
    public var allConnectionStates: [PlayerConnectionState] {
        Array(expectedPlayers.values)
    }

    /// Average load progress of connected players.
    public var averageLoadProgress: Float {
        let connected = expectedPlayers.values.filter(\.connected)
        guard !connected.isEmpty else { return 0 }
        return connected.reduce(0) { $0 + $1.loadProgress } / Float(connected.count)
    }

    // MARK: - Private

    private func startTimeoutTimer() {
        timeoutTask?.cancel()
        timeoutTask = Task { [weak self, timeout] in
            try? await Task.sleep(for: timeout)

            guard let self = self, !Task.isCancelled else { return }
            await self.handleTimeout()
        }
    }

    private func handleTimeout() async {
        guard waitContinuation != nil else { return }

        let connected = connectedPlayerIDs
        let missing = pendingPlayerIDs

        logger.warning("Match start timeout: \(connected.count)/\(expectedPlayerCount) connected")

        let result = Result.timeout(connected: connected, missing: missing)
        await delegate?.coordinator(self, timedOut: result)
        completeWait(result: result)
    }

    private func completeWait(result: Result) {
        timeoutTask?.cancel()
        timeoutTask = nil

        if let continuation = waitContinuation {
            waitContinuation = nil
            continuation.resume(returning: result)
        }
    }
}

// MARK: - MatchInfo Extension

extension MatchInfo {
    /// Create MatchInfo with player tokens for authentication.
    public static func create(
        serverAddress: String,
        serverPort: UInt16,
        expectedPlayers: [(playerID: UUID, token: String)]
    ) -> (info: MatchInfo, tokens: [UUID: String]) {
        // Store tokens keyed by player ID
        var tokens: [UUID: String] = [:]
        for player in expectedPlayers {
            tokens[player.playerID] = player.token
        }

        // Create match info (token is first player's for compatibility, but
        // in practice each player would get their specific token)
        let info = MatchInfo(
            serverAddress: serverAddress,
            serverPort: serverPort,
            authToken: nil,  // Tokens are per-player
            expectedPlayers: expectedPlayers.count
        )

        return (info, tokens)
    }
}

// MARK: - Auth Token Generation

/// Generates secure single-use authentication tokens for match joins.
public enum MatchAuthTokenGenerator {
    /// Generate a token for a player joining a match.
    public static func generateToken(
        matchID: UUID,
        playerID: UUID,
        expiry: TimeInterval = 60
    ) -> String {
        // In production, this would use cryptographic signing
        // For now, use a UUID-based token with embedded info
        let expiryTimestamp = Int(Date().timeIntervalSince1970 + expiry)
        let components = [
            matchID.uuidString,
            playerID.uuidString,
            String(expiryTimestamp),
            UUID().uuidString  // Random component
        ]
        return components.joined(separator: "-")
    }

    /// Validate a token (basic validation, not cryptographic).
    public static func validateToken(
        _ token: String,
        expectedMatchID: UUID,
        expectedPlayerID: UUID
    ) -> Bool {
        let components = token.split(separator: "-")
        guard components.count >= 4 else { return false }

        // Check match ID
        guard String(components[0...3].joined(separator: "-")) == expectedMatchID.uuidString else {
            return false
        }

        // Check player ID
        guard String(components[4...7].joined(separator: "-")) == expectedPlayerID.uuidString else {
            return false
        }

        // Check expiry (component index 8-9 joined)
        if components.count >= 10,
           let timestamp = Int(components[8] + "-" + components[9]),
           timestamp < Int(Date().timeIntervalSince1970) {
            return false  // Expired
        }

        return true
    }
}
