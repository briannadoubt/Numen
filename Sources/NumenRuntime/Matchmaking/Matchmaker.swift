import Foundation
import NumenCore
import NumenNetwork
import Logging

/// Central matchmaker that processes queues and creates matches.
///
/// Runs a background loop that periodically checks queues and
/// creates matches when enough players are available.
public actor Matchmaker {

    // MARK: - Types

    /// Configuration for the matchmaker.
    public struct Configuration: Sendable {
        /// How often to process queues.
        public var processInterval: Duration

        /// Default game mode configurations.
        public var gameModes: [String: GameModeConfig]

        /// Maximum time to wait in queue before timeout.
        public var maxQueueTime: Duration

        public init(
            processInterval: Duration = .seconds(2),
            gameModes: [String: GameModeConfig] = [:],
            maxQueueTime: Duration = .seconds(600)
        ) {
            self.processInterval = processInterval
            self.gameModes = gameModes
            self.maxQueueTime = maxQueueTime
        }

        /// Default configuration.
        public static let `default` = Configuration(
            gameModes: [
                "deathmatch": GameModeConfig(minPlayers: 2, maxPlayers: 16),
                "team-deathmatch": GameModeConfig(minPlayers: 4, maxPlayers: 16),
                "competitive": GameModeConfig(minPlayers: 10, maxPlayers: 10),
                "casual": GameModeConfig(minPlayers: 2, maxPlayers: 12)
            ]
        )
    }

    /// Delegate for matchmaker events.
    public protocol Delegate: AnyObject, Sendable {
        func matchmaker(_ matchmaker: Matchmaker, createdMatch matchInfo: MatchInfo, playerIDs: [UUID]) async
        func matchmaker(_ matchmaker: Matchmaker, playerTimedOut playerID: UUID) async
    }

    // MARK: - Properties

    private let configuration: Configuration
    private let queue: MatchmakingQueue
    private let logger: Logger

    private var processTask: Task<Void, Never>?
    private var isRunning: Bool = false

    private weak var delegate: (any Delegate)?

    /// Match history for statistics.
    private var matchHistory: [MatchRecord] = []
    private let maxHistorySize = 100

    /// The underlying matchmaking queue.
    public nonisolated var matchmakingQueue: MatchmakingQueue { queue }

    // MARK: - Initialization

    public init(
        configuration: Configuration = .default,
        delegate: (any Delegate)? = nil
    ) {
        self.configuration = configuration
        self.delegate = delegate
        self.queue = MatchmakingQueue(ticketExpiry: configuration.maxQueueTime)
        self.logger = Logger(label: "numen.matchmaker")

        // Apply game mode configurations
        Task {
            await self.applyGameModeConfigs()
        }
    }

    private func applyGameModeConfigs() async {
        for (mode, config) in configuration.gameModes {
            await queue.setGameModeConfig(mode, config: config)
        }
    }

    // MARK: - Lifecycle

    /// Start the matchmaker processing loop.
    public func start() {
        guard !isRunning else { return }

        isRunning = true
        processTask = Task { [weak self] in
            await self?.processLoop()
        }

        logger.info("Matchmaker started")
    }

    /// Stop the matchmaker.
    public func stop() {
        isRunning = false
        processTask?.cancel()
        processTask = nil

        logger.info("Matchmaker stopped")
    }

    // MARK: - Queue Access

    /// Join the matchmaking queue.
    public func joinQueue(
        playerID: UUID,
        preferences: MatchmakingQueue.Preferences
    ) async throws -> MatchmakingQueue.Ticket {
        try await queue.enqueue(playerID: playerID, preferences: preferences)
    }

    /// Leave the matchmaking queue.
    public func leaveQueue(ticket: MatchmakingQueue.Ticket) async {
        await queue.dequeue(ticket: ticket)
    }

    /// Get queue status.
    public func queueStatus(ticket: MatchmakingQueue.Ticket) async -> MatchmakingQueue.Status {
        await queue.status(ticket: ticket)
    }

    /// Get event stream for a ticket.
    public func queueEvents(ticket: MatchmakingQueue.Ticket) async -> AsyncStream<MatchmakingQueue.Event> {
        await queue.events(ticket: ticket)
    }

    /// Set server allocator.
    public func setServerAllocator(_ allocator: any ServerAllocator) async {
        await queue.setServerAllocator(allocator)
    }

    // MARK: - Statistics

    /// Get current queue statistics.
    public func statistics() async -> MatchmakerStatistics {
        let queueStats = await queue.statistics()

        return MatchmakerStatistics(
            queueStats: queueStats,
            matchesCreated: matchHistory.count,
            recentMatches: Array(matchHistory.suffix(10)),
            isRunning: isRunning
        )
    }

    // MARK: - Private

    private func processLoop() async {
        while isRunning && !Task.isCancelled {
            let result = await queue.processQueues()

            // Record created matches for statistics
            for match in result.matchesCreated {
                recordMatch(
                    matchInfo: match.matchInfo,
                    playerCount: match.playerCount,
                    gameMode: match.gameMode
                )
            }

            try? await Task.sleep(for: configuration.processInterval)
        }
    }

    /// Record a match creation.
    private func recordMatch(matchInfo: MatchInfo, playerCount: Int, gameMode: String) {
        let record = MatchRecord(
            matchID: UUID(),
            createdAt: Date(),
            playerCount: playerCount,
            gameMode: gameMode
        )

        matchHistory.append(record)

        // Trim history
        if matchHistory.count > maxHistorySize {
            matchHistory.removeFirst(matchHistory.count - maxHistorySize)
        }
    }
}

// MARK: - Supporting Types

/// Record of a created match.
public struct MatchRecord: Sendable {
    public let matchID: UUID
    public let createdAt: Date
    public let playerCount: Int
    public let gameMode: String
}

/// Statistics from the matchmaker.
public struct MatchmakerStatistics: Sendable {
    /// Queue statistics.
    public let queueStats: QueueStatistics

    /// Total matches created.
    public let matchesCreated: Int

    /// Recent match records.
    public let recentMatches: [MatchRecord]

    /// Whether the matchmaker is running.
    public let isRunning: Bool

    /// Average match size from recent matches.
    public var averageMatchSize: Double {
        guard !recentMatches.isEmpty else { return 0 }
        let total = recentMatches.reduce(0) { $0 + $1.playerCount }
        return Double(total) / Double(recentMatches.count)
    }
}

// MARK: - Server Pool

/// Simple server pool for allocating game servers.
public actor ServerPool: ServerAllocator {

    // MARK: - Types

    /// Server state in the pool.
    struct PooledServer {
        let info: ServerInfo
        var currentPlayers: Int
        var isAvailable: Bool
    }

    // MARK: - Properties

    private var servers: [UUID: PooledServer] = [:]
    private let logger = Logger(label: "numen.server-pool")

    // MARK: - ServerAllocator

    public func allocateServer(
        regions: Set<GameRegion>,
        gameMode: String,
        playerCount: Int
    ) async -> ServerInfo? {
        // Find available server in requested regions with capacity
        for (id, server) in servers {
            guard server.isAvailable else { continue }

            // Check region
            if !regions.isEmpty,
               let serverRegion = GameRegion(string: server.info.region),
               !regions.contains(serverRegion) {
                continue
            }

            // Check game mode
            guard server.info.gameMode == gameMode else { continue }

            // Check capacity
            let available = server.info.maxPlayers - server.currentPlayers
            guard available >= playerCount else { continue }

            // Reserve capacity
            servers[id]?.currentPlayers += playerCount

            logger.info("Allocated server \(server.info.serverName) for \(playerCount) players")
            return server.info
        }

        logger.warning("No available server for \(gameMode) in \(regions)")
        return nil
    }

    // MARK: - Pool Management

    /// Add a server to the pool.
    public func addServer(_ info: ServerInfo) {
        servers[info.serverID] = PooledServer(
            info: info,
            currentPlayers: info.playerCount,
            isAvailable: true
        )
        logger.info("Added server \(info.serverName) to pool")
    }

    /// Remove a server from the pool.
    public func removeServer(_ serverID: UUID) {
        servers.removeValue(forKey: serverID)
        logger.info("Removed server \(serverID) from pool")
    }

    /// Update server player count.
    public func updatePlayerCount(serverID: UUID, count: Int) {
        servers[serverID]?.currentPlayers = count
    }

    /// Set server availability.
    public func setAvailable(serverID: UUID, available: Bool) {
        servers[serverID]?.isAvailable = available
    }

    /// Get all servers in the pool.
    public func allServers() -> [ServerInfo] {
        servers.values.map(\.info)
    }

    /// Get available server count.
    public var availableCount: Int {
        servers.values.filter(\.isAvailable).count
    }
}
