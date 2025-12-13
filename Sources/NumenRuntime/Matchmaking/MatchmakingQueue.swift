import Foundation
import NumenCore
import NumenNetwork
import Logging

/// Player matchmaking queue for automated game matching.
///
/// Players join the queue with preferences, and the system groups them
/// and assigns them to servers automatically.
public actor MatchmakingQueue {

    // MARK: - Types

    /// Preferences for matchmaking.
    public struct Preferences: Sendable, Codable, Hashable {
        /// Acceptable regions for the match.
        public var regions: Set<GameRegion>

        /// Game mode to queue for.
        public var gameMode: String

        /// Number of players in the party (for future party support).
        public var partySize: Int

        public init(
            regions: Set<GameRegion> = [],
            gameMode: String = "default",
            partySize: Int = 1
        ) {
            self.regions = regions
            self.gameMode = gameMode
            self.partySize = partySize
        }
    }

    /// Ticket received when joining the queue.
    public struct Ticket: Sendable, Hashable {
        /// Unique ticket identifier.
        public let id: UUID

        /// Player who owns this ticket.
        public let playerID: UUID

        /// When the player joined the queue.
        public let enqueuedAt: Date

        public init(id: UUID = UUID(), playerID: UUID, enqueuedAt: Date = Date()) {
            self.id = id
            self.playerID = playerID
            self.enqueuedAt = enqueuedAt
        }
    }

    /// Current status of a queue ticket.
    public enum Status: Sendable, Equatable {
        /// Waiting in queue.
        case queued(position: Int, estimatedWait: Duration?)

        /// Match has been found.
        case matchFound(MatchInfo)

        /// Ticket has expired.
        case expired

        /// Player canceled queue.
        case canceled

        /// Ticket not found.
        case notFound
    }

    /// Events from the matchmaking queue.
    public enum Event: Sendable {
        /// Position in queue updated.
        case positionUpdated(Int)

        /// Estimated wait time updated.
        case estimatedWaitUpdated(Duration)

        /// Match found, connect to server.
        case matchFound(MatchInfo)

        /// Queue is full, try again later.
        case queueFull

        /// Error occurred.
        case error(MatchmakingError)
    }

    /// Key for grouping players in queue.
    public struct QueueKey: Hashable, Sendable {
        public let regions: Set<GameRegion>
        public let gameMode: String

        public init(regions: Set<GameRegion>, gameMode: String) {
            self.regions = regions
            self.gameMode = gameMode
        }
    }

    /// Internal queued player state.
    struct QueuedPlayer: Sendable {
        let ticket: Ticket
        let preferences: Preferences
        var eventContinuation: AsyncStream<Event>.Continuation?
    }

    // MARK: - Properties

    private var queues: [QueueKey: [QueuedPlayer]] = [:]
    private var ticketToKey: [UUID: QueueKey] = [:]
    private var ticketToStatus: [UUID: Status] = [:]

    private let maxQueueSize: Int
    private let ticketExpiry: Duration
    private let logger: Logger

    /// Delegate for server allocation.
    private var _serverAllocator: (any ServerAllocator)?

    /// Configuration for game modes.
    private var _gameModeConfig: [String: GameModeConfig] = [
        "default": GameModeConfig(minPlayers: 2, maxPlayers: 8)
    ]

    /// Set the server allocator.
    public func setServerAllocator(_ allocator: (any ServerAllocator)?) {
        _serverAllocator = allocator
    }

    /// Set game mode configuration.
    public func setGameModeConfig(_ mode: String, config: GameModeConfig) {
        _gameModeConfig[mode] = config
    }

    /// Get game mode configuration.
    public func gameModeConfig(for mode: String) -> GameModeConfig? {
        _gameModeConfig[mode]
    }

    /// Number of players currently in queue.
    public var totalQueuedPlayers: Int {
        queues.values.reduce(0) { $0 + $1.count }
    }

    // MARK: - Initialization

    public init(
        maxQueueSize: Int = 1000,
        ticketExpiry: Duration = .seconds(600)  // 10 minutes
    ) {
        self.maxQueueSize = maxQueueSize
        self.ticketExpiry = ticketExpiry
        self.logger = Logger(label: "numen.matchmaking-queue")
    }

    // MARK: - Queue Operations

    /// Join the matchmaking queue.
    ///
    /// - Parameters:
    ///   - playerID: Player's identifier
    ///   - preferences: Matchmaking preferences
    /// - Returns: Queue ticket
    /// - Throws: `MatchmakingError.queueFull` if queue is at capacity
    public func enqueue(
        playerID: UUID,
        preferences: Preferences
    ) async throws -> Ticket {
        // Check capacity
        guard totalQueuedPlayers < maxQueueSize else {
            throw MatchmakingError.queueFull
        }

        // Check if player already in queue
        for (key, players) in queues {
            if players.contains(where: { $0.ticket.playerID == playerID }) {
                throw MatchmakingError.alreadyQueued(existingKey: key)
            }
        }

        let ticket = Ticket(playerID: playerID)
        let key = QueueKey(regions: preferences.regions, gameMode: preferences.gameMode)

        let player = QueuedPlayer(
            ticket: ticket,
            preferences: preferences,
            eventContinuation: nil
        )

        queues[key, default: []].append(player)
        ticketToKey[ticket.id] = key
        // Safe: we just appended to queues[key] above, so it exists
        let queueCount = queues[key]?.count ?? 1
        ticketToStatus[ticket.id] = .queued(position: queueCount, estimatedWait: nil)

        logger.info("Player \(playerID) joined queue for \(preferences.gameMode) in \(preferences.regions)")

        return ticket
    }

    /// Leave the matchmaking queue.
    ///
    /// - Parameter ticket: The queue ticket to cancel
    public func dequeue(ticket: Ticket) async {
        guard let key = ticketToKey[ticket.id] else { return }

        queues[key]?.removeAll { $0.ticket.id == ticket.id }
        if queues[key]?.isEmpty == true {
            queues.removeValue(forKey: key)
        }

        ticketToKey.removeValue(forKey: ticket.id)
        ticketToStatus[ticket.id] = .canceled

        logger.info("Player \(ticket.playerID) left queue")
    }

    /// Get current status of a queue ticket.
    ///
    /// - Parameter ticket: The queue ticket
    /// - Returns: Current status
    public func status(ticket: Ticket) async -> Status {
        ticketToStatus[ticket.id] ?? .notFound
    }

    /// Get event stream for a queue ticket.
    ///
    /// - Parameter ticket: The queue ticket
    /// - Returns: Async stream of events
    public func events(ticket: Ticket) -> AsyncStream<Event> {
        let (stream, continuation) = AsyncStream.makeStream(of: Event.self)
        registerEventContinuation(ticket: ticket, continuation: continuation)
        return stream
    }

    private func registerEventContinuation(
        ticket: Ticket,
        continuation: AsyncStream<Event>.Continuation
    ) {
        guard let key = ticketToKey[ticket.id],
              var queue = queues[key],
              let index = queue.firstIndex(where: { $0.ticket.id == ticket.id }) else {
            continuation.finish()
            return
        }

        // Update the player's continuation in the queue
        queue[index].eventContinuation = continuation
        queues[key] = queue

        // Send initial position
        continuation.yield(.positionUpdated(index + 1))
    }

    // MARK: - Matchmaking

    /// Result of processing queues.
    public struct ProcessResult: Sendable {
        /// Matches created during processing.
        public let matchesCreated: [CreatedMatch]

        public init(matchesCreated: [CreatedMatch] = []) {
            self.matchesCreated = matchesCreated
        }
    }

    /// A match that was created.
    public struct CreatedMatch: Sendable {
        public let matchInfo: MatchInfo
        public let playerCount: Int
        public let gameMode: String
    }

    /// Process all queues and create matches.
    ///
    /// Call this periodically to check for matches.
    /// - Returns: Result containing created matches
    @discardableResult
    public func processQueues() async -> ProcessResult {
        var allMatches: [CreatedMatch] = []

        for (key, players) in queues {
            let matches = await processQueue(key: key, players: players)
            allMatches.append(contentsOf: matches)
        }

        // Clean up expired tickets
        await cleanupExpiredTickets()

        return ProcessResult(matchesCreated: allMatches)
    }

    private func processQueue(key: QueueKey, players: [QueuedPlayer]) async -> [CreatedMatch] {
        let config = _gameModeConfig[key.gameMode] ?? GameModeConfig(minPlayers: 2, maxPlayers: 8)

        var remainingPlayers = players
        var createdMatches: [CreatedMatch] = []

        // Process as many matches as possible
        while remainingPlayers.count >= config.minPlayers {
            // Take players for match (FIFO)
            let matchPlayerCount = min(remainingPlayers.count, config.maxPlayers)
            let matchPlayers = Array(remainingPlayers.prefix(matchPlayerCount))

            // Find or create server
            guard let serverInfo = await findServer(for: key, playerCount: matchPlayerCount) else {
                logger.warning("No server available for \(key.gameMode) in \(key.regions)")
                // Notify players of wait
                for player in matchPlayers {
                    player.eventContinuation?.yield(.error(.noServerAvailable))
                }
                break
            }

            // Create match info
            let matchInfo = MatchInfo(
                serverAddress: serverInfo.address,
                serverPort: serverInfo.port,
                authToken: UUID().uuidString,
                expectedPlayers: matchPlayerCount
            )

            // Notify players
            for player in matchPlayers {
                ticketToStatus[player.ticket.id] = .matchFound(matchInfo)
                player.eventContinuation?.yield(.matchFound(matchInfo))
                player.eventContinuation?.finish()
            }

            // Remove matched players from queue
            let matchedTicketIDs = Set(matchPlayers.map { $0.ticket.id })
            queues[key]?.removeAll { matchedTicketIDs.contains($0.ticket.id) }

            for ticketID in matchedTicketIDs {
                ticketToKey.removeValue(forKey: ticketID)
            }

            // Remove from local array
            remainingPlayers.removeFirst(matchPlayerCount)

            // Record the created match
            createdMatches.append(CreatedMatch(
                matchInfo: matchInfo,
                playerCount: matchPlayerCount,
                gameMode: key.gameMode
            ))

            logger.info("Match created for \(matchPlayerCount) players in \(key.gameMode)")
        }

        if queues[key]?.isEmpty == true {
            queues.removeValue(forKey: key)
        }

        // Update positions for remaining players
        if let remaining = queues[key], !remaining.isEmpty {
            await updateEstimatedWait(for: key, playerCount: remaining.count, config: config)
            for (index, player) in remaining.enumerated() {
                player.eventContinuation?.yield(.positionUpdated(index + 1))
            }
        }

        return createdMatches
    }

    private func findServer(for key: QueueKey, playerCount: Int) async -> ServerInfo? {
        // Use allocator if available
        if let allocator = _serverAllocator {
            return await allocator.allocateServer(
                regions: key.regions,
                gameMode: key.gameMode,
                playerCount: playerCount
            )
        }

        // Fallback: return mock server info for testing
        let region = key.regions.first ?? .usWest1
        return ServerInfo(
            serverID: UUID(),
            serverName: "Matchmaking Server",
            address: "127.0.0.1",
            port: 7777,
            region: region.rawValue,
            gameMode: key.gameMode,
            mapName: "default",
            playerCount: 0,
            maxPlayers: 16,
            pingMs: 20
        )
    }

    private func updateEstimatedWait(for key: QueueKey, playerCount: Int, config: GameModeConfig) async {
        guard let players = queues[key] else { return }

        let playersNeeded = max(0, config.minPlayers - playerCount)
        guard playersNeeded > 0 else { return }  // No wait estimate if we have enough players

        // Rough estimate: assume 1 player joins per 15 seconds on average
        let estimatedSeconds = Double(playersNeeded) * 15.0
        let wait = Duration.seconds(estimatedSeconds)

        for player in players {
            player.eventContinuation?.yield(.estimatedWaitUpdated(wait))
        }
    }

    private func cleanupExpiredTickets() async {
        let now = Date()

        for (key, players) in queues {
            let expired = players.filter {
                now.timeIntervalSince($0.ticket.enqueuedAt) > ticketExpiry.asSeconds
            }

            for player in expired {
                ticketToStatus[player.ticket.id] = .expired
                player.eventContinuation?.yield(.error(.ticketExpired))
                player.eventContinuation?.finish()
                ticketToKey.removeValue(forKey: player.ticket.id)
            }

            queues[key]?.removeAll { player in
                expired.contains { $0.ticket.id == player.ticket.id }
            }
        }
    }

    // MARK: - Admin Operations

    /// Get queue statistics.
    public func statistics() async -> QueueStatistics {
        var stats = QueueStatistics()

        for (key, players) in queues {
            stats.queueCounts[key] = players.count
        }

        stats.totalPlayers = totalQueuedPlayers
        return stats
    }

    /// Force process queues (for testing).
    public func forceProcess() async {
        await processQueues()
    }

    /// Get number of players in a specific queue.
    public func queueCount(for key: QueueKey) -> Int {
        queues[key]?.count ?? 0
    }

    /// Check if a player is in queue.
    public func isPlayerQueued(_ playerID: UUID) -> Bool {
        for players in queues.values {
            if players.contains(where: { $0.ticket.playerID == playerID }) {
                return true
            }
        }
        return false
    }
}

// MARK: - Supporting Types

/// Configuration for a game mode.
public struct GameModeConfig: Sendable, Equatable {
    /// Minimum players to start a match.
    public let minPlayers: Int

    /// Maximum players in a match.
    public let maxPlayers: Int

    public init(minPlayers: Int, maxPlayers: Int) {
        self.minPlayers = minPlayers
        self.maxPlayers = maxPlayers
    }
}

/// Queue statistics.
public struct QueueStatistics: Sendable {
    /// Player count per queue.
    public var queueCounts: [MatchmakingQueue.QueueKey: Int] = [:]

    /// Total players across all queues.
    public var totalPlayers: Int = 0
}

/// Errors from matchmaking.
public enum MatchmakingError: Error, Sendable {
    /// Queue is at capacity.
    case queueFull

    /// Player is already in a queue.
    case alreadyQueued(existingKey: MatchmakingQueue.QueueKey)

    /// No server available for the match.
    case noServerAvailable

    /// Queue ticket has expired.
    case ticketExpired

    /// Invalid preferences.
    case invalidPreferences(String)
}

/// Protocol for server allocation.
public protocol ServerAllocator: AnyObject, Sendable {
    /// Allocate a server for a match.
    func allocateServer(
        regions: Set<GameRegion>,
        gameMode: String,
        playerCount: Int
    ) async -> ServerInfo?
}

// MARK: - Duration Extension

extension Duration {
    var asSeconds: TimeInterval {
        let (seconds, attoseconds) = self.components
        return TimeInterval(seconds) + TimeInterval(attoseconds) / 1e18
    }
}
