import Foundation
import Testing
@testable import NumenRuntime
@testable import NumenNetwork

@Suite("MatchmakingQueue")
struct MatchmakingQueueTests {

    // MARK: - Enqueue Tests

    @Test("Player can join queue")
    func playerCanJoinQueue() async throws {
        let queue = MatchmakingQueue()
        let playerID = UUID()

        let ticket = try await queue.enqueue(
            playerID: playerID,
            preferences: .init(gameMode: "deathmatch")
        )

        #expect(ticket.playerID == playerID)
        let isQueued = await queue.isPlayerQueued(playerID)
        #expect(isQueued)
    }

    @Test("Multiple players can join queue")
    func multiplePlayersCanJoinQueue() async throws {
        let queue = MatchmakingQueue()

        let player1 = UUID()
        let player2 = UUID()
        let player3 = UUID()

        _ = try await queue.enqueue(playerID: player1, preferences: .init(gameMode: "test"))
        _ = try await queue.enqueue(playerID: player2, preferences: .init(gameMode: "test"))
        _ = try await queue.enqueue(playerID: player3, preferences: .init(gameMode: "test"))

        let total = await queue.totalQueuedPlayers
        #expect(total == 3)
    }

    @Test("Same player cannot join twice")
    func samePlayerCannotJoinTwice() async throws {
        let queue = MatchmakingQueue()
        let playerID = UUID()

        _ = try await queue.enqueue(playerID: playerID, preferences: .init(gameMode: "test"))

        do {
            _ = try await queue.enqueue(playerID: playerID, preferences: .init(gameMode: "test"))
            Issue.record("Expected alreadyQueued error")
        } catch let error as MatchmakingError {
            if case .alreadyQueued = error {
                // Expected
            } else {
                Issue.record("Wrong error type: \(error)")
            }
        }
    }

    @Test("Queue full throws error")
    func queueFullThrowsError() async throws {
        let queue = MatchmakingQueue(maxQueueSize: 2)

        _ = try await queue.enqueue(playerID: UUID(), preferences: .init(gameMode: "test"))
        _ = try await queue.enqueue(playerID: UUID(), preferences: .init(gameMode: "test"))

        do {
            _ = try await queue.enqueue(playerID: UUID(), preferences: .init(gameMode: "test"))
            Issue.record("Expected queueFull error")
        } catch MatchmakingError.queueFull {
            // Expected
        }
    }

    // MARK: - Dequeue Tests

    @Test("Player can leave queue")
    func playerCanLeaveQueue() async throws {
        let queue = MatchmakingQueue()
        let playerID = UUID()

        let ticket = try await queue.enqueue(playerID: playerID, preferences: .init(gameMode: "test"))
        var isQueued = await queue.isPlayerQueued(playerID)
        #expect(isQueued)

        await queue.dequeue(ticket: ticket)
        isQueued = await queue.isPlayerQueued(playerID)
        #expect(!isQueued)
    }

    @Test("Leaving updates status to canceled")
    func leavingUpdatesStatusToCanceled() async throws {
        let queue = MatchmakingQueue()
        let playerID = UUID()

        let ticket = try await queue.enqueue(playerID: playerID, preferences: .init(gameMode: "test"))
        await queue.dequeue(ticket: ticket)

        let status = await queue.status(ticket: ticket)
        #expect(status == .canceled)
    }

    // MARK: - Status Tests

    @Test("Initial status is queued")
    func initialStatusIsQueued() async throws {
        let queue = MatchmakingQueue()

        let ticket = try await queue.enqueue(playerID: UUID(), preferences: .init(gameMode: "test"))

        let status = await queue.status(ticket: ticket)
        if case .queued(let position, _) = status {
            #expect(position == 1)
        } else {
            Issue.record("Expected queued status")
        }
    }

    @Test("Unknown ticket returns notFound")
    func unknownTicketReturnsNotFound() async {
        let queue = MatchmakingQueue()
        let fakeTicket = MatchmakingQueue.Ticket(playerID: UUID())

        let status = await queue.status(ticket: fakeTicket)
        #expect(status == .notFound)
    }

    // MARK: - Queue Key Tests

    @Test("Players grouped by game mode")
    func playersGroupedByGameMode() async throws {
        let queue = MatchmakingQueue()

        _ = try await queue.enqueue(playerID: UUID(), preferences: .init(gameMode: "mode1"))
        _ = try await queue.enqueue(playerID: UUID(), preferences: .init(gameMode: "mode1"))
        _ = try await queue.enqueue(playerID: UUID(), preferences: .init(gameMode: "mode2"))

        let key1 = MatchmakingQueue.QueueKey(regions: [], gameMode: "mode1")
        let key2 = MatchmakingQueue.QueueKey(regions: [], gameMode: "mode2")

        let count1 = await queue.queueCount(for: key1)
        let count2 = await queue.queueCount(for: key2)

        #expect(count1 == 2)
        #expect(count2 == 1)
    }

    @Test("Players grouped by region")
    func playersGroupedByRegion() async throws {
        let queue = MatchmakingQueue()

        _ = try await queue.enqueue(
            playerID: UUID(),
            preferences: .init(regions: [.usWest1], gameMode: "test")
        )
        _ = try await queue.enqueue(
            playerID: UUID(),
            preferences: .init(regions: [.euWest1], gameMode: "test")
        )

        let usKey = MatchmakingQueue.QueueKey(regions: [.usWest1], gameMode: "test")
        let euKey = MatchmakingQueue.QueueKey(regions: [.euWest1], gameMode: "test")

        let usCount = await queue.queueCount(for: usKey)
        let euCount = await queue.queueCount(for: euKey)

        #expect(usCount == 1)
        #expect(euCount == 1)
    }

    // MARK: - Match Creation Tests

    @Test("Match created when enough players")
    func matchCreatedWhenEnoughPlayers() async throws {
        let queue = MatchmakingQueue()
        await queue.setGameModeConfig("test", config: GameModeConfig(minPlayers: 2, maxPlayers: 4))

        let player1 = UUID()
        let player2 = UUID()

        let ticket1 = try await queue.enqueue(playerID: player1, preferences: .init(gameMode: "test"))
        let ticket2 = try await queue.enqueue(playerID: player2, preferences: .init(gameMode: "test"))

        // Process queues
        await queue.forceProcess()

        // Both should have match found
        let status1 = await queue.status(ticket: ticket1)
        let status2 = await queue.status(ticket: ticket2)

        if case .matchFound = status1 {
            // Expected
        } else {
            Issue.record("Expected matchFound for player 1, got \(status1)")
        }

        if case .matchFound = status2 {
            // Expected
        } else {
            Issue.record("Expected matchFound for player 2, got \(status2)")
        }
    }

    @Test("No match with insufficient players")
    func noMatchWithInsufficientPlayers() async throws {
        let queue = MatchmakingQueue()
        await queue.setGameModeConfig("test", config: GameModeConfig(minPlayers: 4, maxPlayers: 4))

        let ticket = try await queue.enqueue(playerID: UUID(), preferences: .init(gameMode: "test"))

        await queue.forceProcess()

        let status = await queue.status(ticket: ticket)
        if case .queued = status {
            // Expected - still waiting
        } else {
            Issue.record("Expected queued status, got \(status)")
        }
    }

    @Test("FIFO ordering for matches")
    func fifoOrderingForMatches() async throws {
        let queue = MatchmakingQueue()
        await queue.setGameModeConfig("test", config: GameModeConfig(minPlayers: 2, maxPlayers: 2))

        // Queue 4 players
        let p1 = UUID()
        let p2 = UUID()
        let p3 = UUID()
        let p4 = UUID()

        let t1 = try await queue.enqueue(playerID: p1, preferences: .init(gameMode: "test"))
        let t2 = try await queue.enqueue(playerID: p2, preferences: .init(gameMode: "test"))
        let t3 = try await queue.enqueue(playerID: p3, preferences: .init(gameMode: "test"))
        let t4 = try await queue.enqueue(playerID: p4, preferences: .init(gameMode: "test"))

        // First process should match p1 and p2
        await queue.forceProcess()

        let s1 = await queue.status(ticket: t1)
        let s2 = await queue.status(ticket: t2)
        let s3 = await queue.status(ticket: t3)
        let s4 = await queue.status(ticket: t4)

        // First two should be matched
        if case .matchFound = s1 {} else {
            Issue.record("Player 1 should be matched")
        }
        if case .matchFound = s2 {} else {
            Issue.record("Player 2 should be matched")
        }

        // Second two should be matched (second match created)
        if case .matchFound = s3 {} else {
            Issue.record("Player 3 should be matched")
        }
        if case .matchFound = s4 {} else {
            Issue.record("Player 4 should be matched")
        }
    }

    // MARK: - Statistics Tests

    @Test("Statistics tracks queue counts")
    func statisticsTracksQueueCounts() async throws {
        let queue = MatchmakingQueue()

        _ = try await queue.enqueue(playerID: UUID(), preferences: .init(gameMode: "mode1"))
        _ = try await queue.enqueue(playerID: UUID(), preferences: .init(gameMode: "mode1"))
        _ = try await queue.enqueue(playerID: UUID(), preferences: .init(gameMode: "mode2"))

        let stats = await queue.statistics()

        #expect(stats.totalPlayers == 3)
    }
}

@Suite("MatchmakingQueue.Preferences")
struct MatchmakingPreferencesTests {

    @Test("Default preferences")
    func defaultPreferences() {
        let prefs = MatchmakingQueue.Preferences()

        #expect(prefs.regions.isEmpty)
        #expect(prefs.gameMode == "default")
        #expect(prefs.partySize == 1)
    }

    @Test("Custom preferences")
    func customPreferences() {
        let prefs = MatchmakingQueue.Preferences(
            regions: [.usWest1, .usWest2],
            gameMode: "competitive",
            partySize: 2
        )

        #expect(prefs.regions.count == 2)
        #expect(prefs.gameMode == "competitive")
        #expect(prefs.partySize == 2)
    }

    @Test("Preferences are hashable")
    func preferencesAreHashable() {
        let prefs1 = MatchmakingQueue.Preferences(regions: [.usWest1], gameMode: "test")
        let prefs2 = MatchmakingQueue.Preferences(regions: [.usWest1], gameMode: "test")
        let prefs3 = MatchmakingQueue.Preferences(regions: [.euWest1], gameMode: "test")

        #expect(prefs1 == prefs2)
        #expect(prefs1 != prefs3)
    }
}

@Suite("MatchmakingQueue.Ticket")
struct MatchmakingTicketTests {

    @Test("Ticket has unique ID")
    func ticketHasUniqueID() {
        let ticket1 = MatchmakingQueue.Ticket(playerID: UUID())
        let ticket2 = MatchmakingQueue.Ticket(playerID: UUID())

        #expect(ticket1.id != ticket2.id)
    }

    @Test("Ticket stores player ID")
    func ticketStoresPlayerID() {
        let playerID = UUID()
        let ticket = MatchmakingQueue.Ticket(playerID: playerID)

        #expect(ticket.playerID == playerID)
    }

    @Test("Ticket has enqueued timestamp")
    func ticketHasEnqueuedTimestamp() {
        let before = Date()
        let ticket = MatchmakingQueue.Ticket(playerID: UUID())
        let after = Date()

        #expect(ticket.enqueuedAt >= before)
        #expect(ticket.enqueuedAt <= after)
    }
}

@Suite("MatchmakingQueue.QueueKey")
struct QueueKeyTests {

    @Test("Queue keys equal with same values")
    func queueKeysEqualWithSameValues() {
        let key1 = MatchmakingQueue.QueueKey(regions: [.usWest1], gameMode: "test")
        let key2 = MatchmakingQueue.QueueKey(regions: [.usWest1], gameMode: "test")

        #expect(key1 == key2)
        #expect(key1.hashValue == key2.hashValue)
    }

    @Test("Queue keys differ with different regions")
    func queueKeysDifferWithDifferentRegions() {
        let key1 = MatchmakingQueue.QueueKey(regions: [.usWest1], gameMode: "test")
        let key2 = MatchmakingQueue.QueueKey(regions: [.euWest1], gameMode: "test")

        #expect(key1 != key2)
    }

    @Test("Queue keys differ with different game modes")
    func queueKeysDifferWithDifferentGameModes() {
        let key1 = MatchmakingQueue.QueueKey(regions: [.usWest1], gameMode: "mode1")
        let key2 = MatchmakingQueue.QueueKey(regions: [.usWest1], gameMode: "mode2")

        #expect(key1 != key2)
    }
}

@Suite("GameModeConfig")
struct GameModeConfigTests {

    @Test("Config stores values")
    func configStoresValues() {
        let config = GameModeConfig(minPlayers: 6, maxPlayers: 12)

        #expect(config.minPlayers == 6)
        #expect(config.maxPlayers == 12)
    }
}

@Suite("MatchmakingError")
struct MatchmakingErrorTests {

    @Test("Error cases exist")
    func errorCasesExist() {
        let errors: [MatchmakingError] = [
            .queueFull,
            .alreadyQueued(existingKey: .init(regions: [], gameMode: "test")),
            .noServerAvailable,
            .ticketExpired,
            .invalidPreferences("test")
        ]

        #expect(errors.count == 5)
    }
}
