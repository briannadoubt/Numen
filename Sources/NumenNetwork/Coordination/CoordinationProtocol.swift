import Foundation

// MARK: - Protocol Version

/// Protocol version for coordination service messages.
/// Increment minor for backwards-compatible additions.
/// Increment major for breaking changes.
public struct CoordinationProtocolVersion: Sendable, Codable, Equatable, Comparable {
    public let major: Int
    public let minor: Int

    public init(major: Int, minor: Int) {
        self.major = major
        self.minor = minor
    }

    /// Current protocol version.
    public static let current = CoordinationProtocolVersion(major: 1, minor: 0)

    public static func < (lhs: CoordinationProtocolVersion, rhs: CoordinationProtocolVersion) -> Bool {
        if lhs.major != rhs.major {
            return lhs.major < rhs.major
        }
        return lhs.minor < rhs.minor
    }

    /// Check if this version is compatible with another.
    /// Compatible if same major version and this minor >= other minor.
    public func isCompatible(with other: CoordinationProtocolVersion) -> Bool {
        major == other.major && minor >= other.minor
    }
}

// MARK: - Server Messages (Server → Coordination Service)

/// Messages sent from game servers to the coordination service.
public enum ServerToCoordinationMessage: Sendable, Codable, Equatable {
    /// Register this server with the coordination service.
    case register(ServerRegistration)

    /// Periodic heartbeat to maintain presence.
    case heartbeat(ServerHeartbeat)

    /// Gracefully deregister from the coordination service.
    case deregister

    /// Update the lobby state (for lobby-based games).
    case lobbyUpdate(LobbyState)

    /// Notify that the match has started.
    case matchStarted(MatchStartedNotification)
}

/// Server registration payload sent when a game server comes online.
public struct ServerRegistration: Sendable, Codable, Equatable {
    /// Unique identifier for this server instance.
    public let serverID: UUID

    /// Public IP address or hostname clients can connect to.
    public let address: String

    /// Port for game connections.
    public let port: UInt16

    /// Geographic region (from .serverRegion() DSL).
    public let region: String

    /// Game mode identifier (e.g., "deathmatch", "capture-the-flag").
    public let gameMode: String

    /// Current map name.
    public let mapName: String

    /// Maximum allowed players (from .serverMaxPlayers() DSL).
    public let maxPlayers: Int

    /// Current player count.
    public let currentPlayers: Int

    /// Server name for display in browser.
    public let serverName: String

    /// Whether this server is password protected.
    public let passwordProtected: Bool

    /// Custom metadata for game-specific data.
    public let metadata: [String: String]

    /// Protocol version this server speaks.
    public let protocolVersion: CoordinationProtocolVersion

    public init(
        serverID: UUID,
        address: String,
        port: UInt16,
        region: String,
        gameMode: String,
        mapName: String,
        maxPlayers: Int,
        currentPlayers: Int,
        serverName: String,
        passwordProtected: Bool = false,
        metadata: [String: String] = [:],
        protocolVersion: CoordinationProtocolVersion = .current
    ) {
        self.serverID = serverID
        self.address = address
        self.port = port
        self.region = region
        self.gameMode = gameMode
        self.mapName = mapName
        self.maxPlayers = maxPlayers
        self.currentPlayers = currentPlayers
        self.serverName = serverName
        self.passwordProtected = passwordProtected
        self.metadata = metadata
        self.protocolVersion = protocolVersion
    }
}

/// Heartbeat payload sent periodically to maintain server presence.
public struct ServerHeartbeat: Sendable, Codable, Equatable {
    /// Server identifier (must match registration).
    public let serverID: UUID

    /// Current player count.
    public let currentPlayers: Int

    /// Average player latency in milliseconds (if known).
    public let averageLatencyMs: Int?

    /// Current simulation tick rate.
    public let tickRate: Int

    /// Server uptime in seconds.
    public let uptimeSeconds: Int

    public init(
        serverID: UUID,
        currentPlayers: Int,
        averageLatencyMs: Int? = nil,
        tickRate: Int = 60,
        uptimeSeconds: Int = 0
    ) {
        self.serverID = serverID
        self.currentPlayers = currentPlayers
        self.averageLatencyMs = averageLatencyMs
        self.tickRate = tickRate
        self.uptimeSeconds = uptimeSeconds
    }
}

/// Notification that a match has started on this server.
public struct MatchStartedNotification: Sendable, Codable, Equatable {
    /// Server identifier.
    public let serverID: UUID

    /// Lobby that transitioned to match (if applicable).
    public let lobbyID: UUID?

    /// Player count at match start.
    public let playerCount: Int

    public init(serverID: UUID, lobbyID: UUID? = nil, playerCount: Int) {
        self.serverID = serverID
        self.lobbyID = lobbyID
        self.playerCount = playerCount
    }
}

// MARK: - Client Messages (Client → Coordination Service)

/// Messages sent from game clients to the coordination service.
public enum ClientToCoordinationMessage: Sendable, Codable, Equatable {
    /// Request the list of available servers.
    case listServers(ListServersRequest)

    /// Create a new lobby.
    case createLobby(CreateLobbyRequest)

    /// Join an existing lobby.
    case joinLobby(JoinLobbyRequest)

    /// Leave the current lobby.
    case leaveLobby

    /// Set ready state in lobby.
    case setReady(Bool)

    /// Send a chat message in lobby.
    case lobbyChat(String)

    /// Request to start the match (host only).
    case startMatch

    /// Join matchmaking queue.
    case joinQueue(JoinQueueRequest)

    /// Leave matchmaking queue.
    case leaveQueue

    /// Ping request for latency measurement.
    case ping(PingRequest)
}

/// Request to list available servers.
public struct ListServersRequest: Sendable, Codable, Equatable {
    /// Filter by region (nil = all regions).
    public let regionFilter: String?

    /// Filter by game mode (nil = all modes).
    public let gameModeFilter: String?

    /// Hide servers that are full.
    public let hideFullServers: Bool

    /// Hide servers with no players.
    public let hideEmptyServers: Bool

    /// Server IDs to exclude (blocked servers).
    public let excludedServerIDs: [UUID]?

    /// Maximum number of results.
    public let limit: Int

    public init(
        regionFilter: String? = nil,
        gameModeFilter: String? = nil,
        hideFullServers: Bool = false,
        hideEmptyServers: Bool = false,
        excludedServerIDs: [UUID]? = nil,
        limit: Int = 100
    ) {
        self.regionFilter = regionFilter
        self.gameModeFilter = gameModeFilter
        self.hideFullServers = hideFullServers
        self.hideEmptyServers = hideEmptyServers
        self.excludedServerIDs = excludedServerIDs
        self.limit = limit
    }
}

/// Request to create a new lobby.
public struct CreateLobbyRequest: Sendable, Codable, Equatable {
    /// Display name for the lobby.
    public let lobbyName: String

    /// Game mode for this lobby.
    public let gameMode: String

    /// Map to play on.
    public let mapName: String

    /// Maximum players in lobby.
    public let maxPlayers: Int

    /// Whether lobby is password protected.
    public let password: String?

    /// Whether lobby is public (visible in browser).
    public let isPublic: Bool

    /// Preferred region for server allocation.
    public let preferredRegion: String?

    public init(
        lobbyName: String,
        gameMode: String,
        mapName: String,
        maxPlayers: Int,
        password: String? = nil,
        isPublic: Bool = true,
        preferredRegion: String? = nil
    ) {
        self.lobbyName = lobbyName
        self.gameMode = gameMode
        self.mapName = mapName
        self.maxPlayers = maxPlayers
        self.password = password
        self.isPublic = isPublic
        self.preferredRegion = preferredRegion
    }
}

/// Request to join an existing lobby.
public struct JoinLobbyRequest: Sendable, Codable, Equatable {
    /// Lobby to join.
    public let lobbyID: UUID

    /// Password if lobby is protected.
    public let password: String?

    public init(lobbyID: UUID, password: String? = nil) {
        self.lobbyID = lobbyID
        self.password = password
    }
}

/// Request to join matchmaking queue.
public struct JoinQueueRequest: Sendable, Codable, Equatable {
    /// Game mode to queue for.
    public let gameMode: String

    /// Preferred regions (in order of preference).
    public let preferredRegions: [String]

    /// Matchmaking criteria (e.g., skill level).
    public let criteria: [String: String]

    public init(
        gameMode: String,
        preferredRegions: [String] = [],
        criteria: [String: String] = [:]
    ) {
        self.gameMode = gameMode
        self.preferredRegions = preferredRegions
        self.criteria = criteria
    }
}

/// Ping request for latency measurement.
public struct PingRequest: Sendable, Codable, Equatable {
    /// Client timestamp when ping was sent.
    public let clientTimestamp: UInt64

    public init(clientTimestamp: UInt64) {
        self.clientTimestamp = clientTimestamp
    }
}

// MARK: - Coordination Service Messages (Coordination Service → Client/Server)

/// Messages sent from the coordination service to clients.
public enum CoordinationToClientMessage: Sendable, Codable, Equatable {
    /// Response to server list request.
    case serverList(ServerListResponse)

    /// Real-time: A new server was added.
    case serverAdded(ServerInfo)

    /// Real-time: A server was removed.
    case serverRemoved(UUID)

    /// Real-time: A server was updated (player count, etc).
    case serverUpdated(ServerInfo)

    /// Current lobby state update.
    case lobbyState(LobbyState)

    /// Lobby was created successfully.
    case lobbyCreated(LobbyCreatedResponse)

    /// Successfully joined a lobby.
    case lobbyJoined(LobbyState)

    /// Successfully left the lobby.
    case lobbyLeft

    /// Match is ready to start.
    case matchReady(MatchInfo)

    /// Queue status update.
    case queueStatus(QueueStatus)

    /// Match found from matchmaking.
    case matchFound(MatchFoundNotification)

    /// Ping response for latency measurement.
    case pong(PongResponse)

    /// Error response.
    case error(CoordinationError)
}

/// Messages sent from coordination service to servers.
public enum CoordinationToServerMessage: Sendable, Codable, Equatable {
    /// Registration acknowledged.
    case registered(RegistrationAcknowledgment)

    /// Players assigned to this server from matchmaking.
    case playersAssigned(PlayersAssignedNotification)

    /// Error response.
    case error(CoordinationError)
}

/// Server list response.
public struct ServerListResponse: Sendable, Codable, Equatable {
    /// List of available servers.
    public let servers: [ServerInfo]

    /// Total count (may be more than returned if limit applied).
    public let totalCount: Int

    public init(servers: [ServerInfo], totalCount: Int) {
        self.servers = servers
        self.totalCount = totalCount
    }
}

/// Information about a game server for display in browser.
public struct ServerInfo: Sendable, Codable, Equatable, Identifiable {
    /// Unique server identifier.
    public let serverID: UUID

    public var id: UUID { serverID }

    /// Server display name.
    public let serverName: String

    /// Connection address.
    public let address: String

    /// Connection port.
    public let port: UInt16

    /// Geographic region.
    public let region: String

    /// Game mode.
    public let gameMode: String

    /// Current map.
    public let mapName: String

    /// Current player count.
    public let playerCount: Int

    /// Maximum players.
    public let maxPlayers: Int

    /// Measured latency in milliseconds (if available).
    public let pingMs: Int?

    /// Whether server is password protected.
    public let passwordProtected: Bool

    /// Custom metadata.
    public let metadata: [String: String]

    public init(
        serverID: UUID,
        serverName: String,
        address: String,
        port: UInt16,
        region: String,
        gameMode: String,
        mapName: String,
        playerCount: Int,
        maxPlayers: Int,
        pingMs: Int? = nil,
        passwordProtected: Bool = false,
        metadata: [String: String] = [:]
    ) {
        self.serverID = serverID
        self.serverName = serverName
        self.address = address
        self.port = port
        self.region = region
        self.gameMode = gameMode
        self.mapName = mapName
        self.playerCount = playerCount
        self.maxPlayers = maxPlayers
        self.pingMs = pingMs
        self.passwordProtected = passwordProtected
        self.metadata = metadata
    }
}

/// Response when lobby is created.
public struct LobbyCreatedResponse: Sendable, Codable, Equatable {
    /// The created lobby's ID.
    public let lobbyID: UUID

    /// Join code for sharing (if applicable).
    public let joinCode: String?

    public init(lobbyID: UUID, joinCode: String? = nil) {
        self.lobbyID = lobbyID
        self.joinCode = joinCode
    }
}

/// Information needed to connect to a match.
public struct MatchInfo: Sendable, Codable, Equatable {
    /// Server address to connect to.
    public let serverAddress: String

    /// Server port.
    public let serverPort: UInt16

    /// Authentication token for joining (if required).
    public let authToken: String?

    /// Expected player count.
    public let expectedPlayers: Int

    public init(
        serverAddress: String,
        serverPort: UInt16,
        authToken: String? = nil,
        expectedPlayers: Int
    ) {
        self.serverAddress = serverAddress
        self.serverPort = serverPort
        self.authToken = authToken
        self.expectedPlayers = expectedPlayers
    }
}

/// Status of matchmaking queue.
public struct QueueStatus: Sendable, Codable, Equatable {
    /// Current position in queue.
    public let position: Int

    /// Estimated wait time in seconds.
    public let estimatedWaitSeconds: Int?

    /// Players found so far for the match.
    public let playersFound: Int

    /// Players needed for match.
    public let playersNeeded: Int

    public init(
        position: Int,
        estimatedWaitSeconds: Int? = nil,
        playersFound: Int,
        playersNeeded: Int
    ) {
        self.position = position
        self.estimatedWaitSeconds = estimatedWaitSeconds
        self.playersFound = playersFound
        self.playersNeeded = playersNeeded
    }
}

/// Notification that matchmaking found a match.
public struct MatchFoundNotification: Sendable, Codable, Equatable {
    /// Match information.
    public let matchInfo: MatchInfo

    /// Time to accept (in seconds).
    public let acceptTimeoutSeconds: Int

    public init(matchInfo: MatchInfo, acceptTimeoutSeconds: Int = 30) {
        self.matchInfo = matchInfo
        self.acceptTimeoutSeconds = acceptTimeoutSeconds
    }
}

/// Ping response.
public struct PongResponse: Sendable, Codable, Equatable {
    /// Echo of client timestamp.
    public let clientTimestamp: UInt64

    /// Server timestamp when pong was sent.
    public let serverTimestamp: UInt64

    public init(clientTimestamp: UInt64, serverTimestamp: UInt64) {
        self.clientTimestamp = clientTimestamp
        self.serverTimestamp = serverTimestamp
    }
}

/// Registration acknowledgment.
public struct RegistrationAcknowledgment: Sendable, Codable, Equatable {
    /// Confirmed server ID.
    public let serverID: UUID

    /// Heartbeat interval in seconds.
    public let heartbeatIntervalSeconds: Int

    public init(serverID: UUID, heartbeatIntervalSeconds: Int = 30) {
        self.serverID = serverID
        self.heartbeatIntervalSeconds = heartbeatIntervalSeconds
    }
}

/// Notification of players assigned to server from matchmaking.
public struct PlayersAssignedNotification: Sendable, Codable, Equatable {
    /// Match identifier.
    public let matchID: UUID

    /// Expected player tokens (for verification).
    public let expectedTokens: [String]

    /// Game mode for this match.
    public let gameMode: String

    public init(matchID: UUID, expectedTokens: [String], gameMode: String) {
        self.matchID = matchID
        self.expectedTokens = expectedTokens
        self.gameMode = gameMode
    }
}

// MARK: - Lobby Types

/// Current state of a lobby.
public struct LobbyState: Sendable, Codable, Equatable {
    /// Unique lobby identifier.
    public let lobbyID: UUID

    /// Display name.
    public let lobbyName: String

    /// Host player's ID.
    public let hostPlayerID: UUID

    /// All players in lobby.
    public let players: [LobbyPlayer]

    /// Lobby settings.
    public let settings: LobbySettings

    /// Current lobby status.
    public let status: LobbyStatus

    /// Countdown remaining (if status is .countdown).
    public let countdownSeconds: Int?

    public init(
        lobbyID: UUID,
        lobbyName: String,
        hostPlayerID: UUID,
        players: [LobbyPlayer],
        settings: LobbySettings,
        status: LobbyStatus,
        countdownSeconds: Int? = nil
    ) {
        self.lobbyID = lobbyID
        self.lobbyName = lobbyName
        self.hostPlayerID = hostPlayerID
        self.players = players
        self.settings = settings
        self.status = status
        self.countdownSeconds = countdownSeconds
    }
}

/// A player in a lobby.
public struct LobbyPlayer: Sendable, Codable, Equatable, Identifiable {
    /// Player's unique identifier.
    public let playerID: UUID

    public var id: UUID { playerID }

    /// Display name.
    public let displayName: String

    /// Whether player is ready.
    public let isReady: Bool

    /// Whether this player is the host.
    public let isHost: Bool

    /// Team assignment (if applicable).
    public let team: Int?

    /// Player's latency to lobby host.
    public let pingMs: Int?

    public init(
        playerID: UUID,
        displayName: String,
        isReady: Bool = false,
        isHost: Bool = false,
        team: Int? = nil,
        pingMs: Int? = nil
    ) {
        self.playerID = playerID
        self.displayName = displayName
        self.isReady = isReady
        self.isHost = isHost
        self.team = team
        self.pingMs = pingMs
    }
}

/// Lobby configuration settings.
public struct LobbySettings: Sendable, Codable, Equatable {
    /// Game mode.
    public let gameMode: String

    /// Map name.
    public let mapName: String

    /// Maximum players.
    public let maxPlayers: Int

    /// Whether lobby is public.
    public let isPublic: Bool

    /// Whether lobby has password.
    public let hasPassword: Bool

    /// Custom settings.
    public let customSettings: [String: String]

    public init(
        gameMode: String,
        mapName: String,
        maxPlayers: Int,
        isPublic: Bool = true,
        hasPassword: Bool = false,
        customSettings: [String: String] = [:]
    ) {
        self.gameMode = gameMode
        self.mapName = mapName
        self.maxPlayers = maxPlayers
        self.isPublic = isPublic
        self.hasPassword = hasPassword
        self.customSettings = customSettings
    }
}

/// Lobby status states.
public enum LobbyStatus: String, Sendable, Codable, Equatable {
    /// Waiting for players to ready up.
    case waiting

    /// Countdown to match start.
    case countdown

    /// Match is starting (transitioning).
    case starting

    /// Match is in progress.
    case inGame

    /// Lobby was closed/disbanded.
    case closed
}

// MARK: - Errors

/// Errors from the coordination service.
public struct CoordinationError: Sendable, Codable, Equatable, Error {
    /// Error code for programmatic handling.
    public let code: ErrorCode

    /// Human-readable message.
    public let message: String

    public init(code: ErrorCode, message: String) {
        self.code = code
        self.message = message
    }

    public enum ErrorCode: String, Sendable, Codable, Equatable {
        case serverNotFound
        case lobbyNotFound
        case lobbyFull
        case invalidPassword
        case notInLobby
        case notHost
        case alreadyInLobby
        case alreadyInQueue
        case notInQueue
        case matchmakingFailed
        case serverUnavailable
        case invalidRequest
        case rateLimited
        case protocolMismatch
        case internalError
    }
}

// MARK: - Envelope

/// Wrapper for all coordination messages with version info.
public struct CoordinationEnvelope<Message: Codable & Sendable>: Sendable, Codable {
    /// Protocol version.
    public let version: CoordinationProtocolVersion

    /// The actual message.
    public let message: Message

    /// Timestamp when message was created.
    public let timestamp: UInt64

    public init(message: Message, version: CoordinationProtocolVersion = .current) {
        self.version = version
        self.message = message
        self.timestamp = UInt64(Date().timeIntervalSince1970 * 1000)
    }
}

// MARK: - Constants

/// Coordination protocol constants.
public enum CoordinationConstants {
    /// Default heartbeat interval in seconds.
    public static let defaultHeartbeatInterval: Int = 30

    /// Server timeout without heartbeat in seconds.
    public static let serverTimeoutSeconds: Int = 90

    /// Default countdown duration in seconds.
    public static let defaultCountdownSeconds: Int = 5

    /// Matchmaking accept timeout in seconds.
    public static let matchAcceptTimeout: Int = 30
}
