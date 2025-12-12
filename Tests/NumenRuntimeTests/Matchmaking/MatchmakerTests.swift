import Foundation
import Testing
@testable import NumenRuntime
@testable import NumenNetwork

@Suite("Matchmaker")
struct MatchmakerTests {

    // MARK: - Lifecycle Tests

    @Test("Matchmaker can start and stop")
    func matchmakerCanStartAndStop() async {
        let matchmaker = Matchmaker()

        await matchmaker.start()
        var stats = await matchmaker.statistics()
        #expect(stats.isRunning)

        await matchmaker.stop()
        stats = await matchmaker.statistics()
        #expect(!stats.isRunning)
    }

    @Test("Double start is safe")
    func doubleStartIsSafe() async {
        let matchmaker = Matchmaker()

        await matchmaker.start()
        await matchmaker.start()  // Should not crash

        let stats = await matchmaker.statistics()
        #expect(stats.isRunning)

        await matchmaker.stop()
    }

    // MARK: - Queue Access Tests

    @Test("Join queue through matchmaker")
    func joinQueueThroughMatchmaker() async throws {
        let matchmaker = Matchmaker()
        let playerID = UUID()

        let ticket = try await matchmaker.joinQueue(
            playerID: playerID,
            preferences: .init(gameMode: "test")
        )

        #expect(ticket.playerID == playerID)

        let status = await matchmaker.queueStatus(ticket: ticket)
        if case .queued = status {
            // Expected
        } else {
            Issue.record("Expected queued status")
        }
    }

    @Test("Leave queue through matchmaker")
    func leaveQueueThroughMatchmaker() async throws {
        let matchmaker = Matchmaker()
        let playerID = UUID()

        let ticket = try await matchmaker.joinQueue(
            playerID: playerID,
            preferences: .init(gameMode: "test")
        )

        await matchmaker.leaveQueue(ticket: ticket)

        let status = await matchmaker.queueStatus(ticket: ticket)
        #expect(status == .canceled)
    }

    // MARK: - Configuration Tests

    @Test("Default configuration has game modes")
    func defaultConfigurationHasGameModes() {
        let config = Matchmaker.Configuration.default

        #expect(config.gameModes["deathmatch"] != nil)
        #expect(config.gameModes["competitive"] != nil)
        #expect(config.gameModes["casual"] != nil)
    }

    @Test("Custom configuration")
    func customConfiguration() {
        let config = Matchmaker.Configuration(
            processInterval: .seconds(5),
            gameModes: [
                "custom": GameModeConfig(minPlayers: 10, maxPlayers: 10)
            ],
            maxQueueTime: .seconds(300)
        )

        #expect(config.processInterval == .seconds(5))
        #expect(config.gameModes["custom"]?.minPlayers == 10)
        #expect(config.maxQueueTime == .seconds(300))
    }

    // MARK: - Statistics Tests

    @Test("Statistics reflect queue state")
    func statisticsReflectQueueState() async throws {
        let matchmaker = Matchmaker()

        _ = try await matchmaker.joinQueue(playerID: UUID(), preferences: .init(gameMode: "test"))
        _ = try await matchmaker.joinQueue(playerID: UUID(), preferences: .init(gameMode: "test"))

        let stats = await matchmaker.statistics()

        #expect(stats.queueStats.totalPlayers == 2)
    }
}

@Suite("Matchmaker.Configuration")
struct MatchmakerConfigurationTests {

    @Test("Default values")
    func defaultValues() {
        let config = Matchmaker.Configuration()

        #expect(config.processInterval == .seconds(2))
        #expect(config.maxQueueTime == .seconds(600))
        #expect(config.gameModes.isEmpty)
    }
}

@Suite("ServerPool")
struct ServerPoolTests {

    // MARK: - Basic Tests

    @Test("Add server to pool")
    func addServerToPool() async {
        let pool = ServerPool()

        let server = ServerInfo(
            serverID: UUID(),
            serverName: "Test Server",
            address: "127.0.0.1",
            port: 7777,
            region: "us-west-1",
            gameMode: "test",
            mapName: "map1",
            playerCount: 0,
            maxPlayers: 16,
            pingMs: nil
        )

        await pool.addServer(server)

        let servers = await pool.allServers()
        #expect(servers.count == 1)
        #expect(servers.first?.serverID == server.serverID)
    }

    @Test("Remove server from pool")
    func removeServerFromPool() async {
        let pool = ServerPool()

        let serverID = UUID()
        let server = ServerInfo(
            serverID: serverID,
            serverName: "Test Server",
            address: "127.0.0.1",
            port: 7777,
            region: "us-west-1",
            gameMode: "test",
            mapName: "map1",
            playerCount: 0,
            maxPlayers: 16,
            pingMs: nil
        )

        await pool.addServer(server)
        await pool.removeServer(serverID)

        let servers = await pool.allServers()
        #expect(servers.isEmpty)
    }

    // MARK: - Allocation Tests

    @Test("Allocate server succeeds with available server")
    func allocateServerSucceedsWithAvailableServer() async {
        let pool = ServerPool()

        let server = ServerInfo(
            serverID: UUID(),
            serverName: "Test Server",
            address: "192.168.1.1",
            port: 7777,
            region: "us-west-1",
            gameMode: "deathmatch",
            mapName: "map1",
            playerCount: 0,
            maxPlayers: 16,
            pingMs: nil
        )

        await pool.addServer(server)

        let allocated = await pool.allocateServer(
            regions: [.usWest1],
            gameMode: "deathmatch",
            playerCount: 4
        )

        #expect(allocated != nil)
        #expect(allocated?.address == "192.168.1.1")
    }

    @Test("Allocate server fails with no matching server")
    func allocateServerFailsWithNoMatchingServer() async {
        let pool = ServerPool()

        let server = ServerInfo(
            serverID: UUID(),
            serverName: "EU Server",
            address: "192.168.1.1",
            port: 7777,
            region: "eu-west-1",
            gameMode: "deathmatch",
            mapName: "map1",
            playerCount: 0,
            maxPlayers: 16,
            pingMs: nil
        )

        await pool.addServer(server)

        let allocated = await pool.allocateServer(
            regions: [.usWest1],  // Different region
            gameMode: "deathmatch",
            playerCount: 4
        )

        #expect(allocated == nil)
    }

    @Test("Allocate server fails with wrong game mode")
    func allocateServerFailsWithWrongGameMode() async {
        let pool = ServerPool()

        let server = ServerInfo(
            serverID: UUID(),
            serverName: "Test Server",
            address: "192.168.1.1",
            port: 7777,
            region: "us-west-1",
            gameMode: "deathmatch",
            mapName: "map1",
            playerCount: 0,
            maxPlayers: 16,
            pingMs: nil
        )

        await pool.addServer(server)

        let allocated = await pool.allocateServer(
            regions: [.usWest1],
            gameMode: "competitive",  // Different mode
            playerCount: 4
        )

        #expect(allocated == nil)
    }

    @Test("Allocate server fails when full")
    func allocateServerFailsWhenFull() async {
        let pool = ServerPool()

        let server = ServerInfo(
            serverID: UUID(),
            serverName: "Test Server",
            address: "192.168.1.1",
            port: 7777,
            region: "us-west-1",
            gameMode: "deathmatch",
            mapName: "map1",
            playerCount: 14,  // Almost full
            maxPlayers: 16,
            pingMs: nil
        )

        await pool.addServer(server)

        let allocated = await pool.allocateServer(
            regions: [.usWest1],
            gameMode: "deathmatch",
            playerCount: 4  // Not enough space
        )

        #expect(allocated == nil)
    }

    @Test("Allocate with empty regions matches any")
    func allocateWithEmptyRegionsMatchesAny() async {
        let pool = ServerPool()

        let server = ServerInfo(
            serverID: UUID(),
            serverName: "Test Server",
            address: "192.168.1.1",
            port: 7777,
            region: "ap-northeast-1",
            gameMode: "deathmatch",
            mapName: "map1",
            playerCount: 0,
            maxPlayers: 16,
            pingMs: nil
        )

        await pool.addServer(server)

        let allocated = await pool.allocateServer(
            regions: [],  // Any region
            gameMode: "deathmatch",
            playerCount: 4
        )

        #expect(allocated != nil)
    }

    // MARK: - State Management Tests

    @Test("Update player count")
    func updatePlayerCount() async {
        let pool = ServerPool()

        let serverID = UUID()
        let server = ServerInfo(
            serverID: serverID,
            serverName: "Test Server",
            address: "192.168.1.1",
            port: 7777,
            region: "us-west-1",
            gameMode: "deathmatch",
            mapName: "map1",
            playerCount: 0,
            maxPlayers: 4,
            pingMs: nil
        )

        await pool.addServer(server)

        // First allocation should succeed
        let first = await pool.allocateServer(
            regions: [],
            gameMode: "deathmatch",
            playerCount: 4
        )
        #expect(first != nil)

        // Server should be full now, second should fail
        let second = await pool.allocateServer(
            regions: [],
            gameMode: "deathmatch",
            playerCount: 1
        )
        #expect(second == nil)
    }

    @Test("Set server availability")
    func setServerAvailability() async {
        let pool = ServerPool()

        let serverID = UUID()
        let server = ServerInfo(
            serverID: serverID,
            serverName: "Test Server",
            address: "192.168.1.1",
            port: 7777,
            region: "us-west-1",
            gameMode: "deathmatch",
            mapName: "map1",
            playerCount: 0,
            maxPlayers: 16,
            pingMs: nil
        )

        await pool.addServer(server)
        await pool.setAvailable(serverID: serverID, available: false)

        let allocated = await pool.allocateServer(
            regions: [],
            gameMode: "deathmatch",
            playerCount: 4
        )

        #expect(allocated == nil)
    }

    @Test("Available count")
    func availableCount() async {
        let pool = ServerPool()

        for i in 0..<3 {
            let server = ServerInfo(
                serverID: UUID(),
                serverName: "Server \(i)",
                address: "192.168.1.\(i)",
                port: 7777,
                region: "us-west-1",
                gameMode: "test",
                mapName: "map1",
                playerCount: 0,
                maxPlayers: 16,
                pingMs: nil
            )
            await pool.addServer(server)
        }

        let count = await pool.availableCount
        #expect(count == 3)
    }
}

@Suite("MatchRecord")
struct MatchRecordTests {

    @Test("Record stores values")
    func recordStoresValues() {
        let matchID = UUID()
        let now = Date()

        let record = MatchRecord(
            matchID: matchID,
            createdAt: now,
            playerCount: 8,
            gameMode: "competitive"
        )

        #expect(record.matchID == matchID)
        #expect(record.createdAt == now)
        #expect(record.playerCount == 8)
        #expect(record.gameMode == "competitive")
    }
}

@Suite("MatchmakerStatistics")
struct MatchmakerStatisticsTests {

    @Test("Average match size calculation")
    func averageMatchSizeCalculation() {
        let records = [
            MatchRecord(matchID: UUID(), createdAt: Date(), playerCount: 6, gameMode: "test"),
            MatchRecord(matchID: UUID(), createdAt: Date(), playerCount: 8, gameMode: "test"),
            MatchRecord(matchID: UUID(), createdAt: Date(), playerCount: 10, gameMode: "test")
        ]

        let stats = MatchmakerStatistics(
            queueStats: QueueStatistics(),
            matchesCreated: 3,
            recentMatches: records,
            isRunning: true
        )

        #expect(stats.averageMatchSize == 8.0)  // (6+8+10)/3
    }

    @Test("Average match size with no matches")
    func averageMatchSizeWithNoMatches() {
        let stats = MatchmakerStatistics(
            queueStats: QueueStatistics(),
            matchesCreated: 0,
            recentMatches: [],
            isRunning: true
        )

        #expect(stats.averageMatchSize == 0)
    }
}
