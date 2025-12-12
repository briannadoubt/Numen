import Foundation
import Testing
@testable import NumenRuntime
@testable import NumenNetwork

@Suite("MatchStartCoordinator")
struct MatchStartCoordinatorTests {

    // MARK: - Initialization Tests

    @Test("Coordinator starts with expected players")
    func coordinatorStartsWithExpectedPlayers() async {
        let playerIDs = [UUID(), UUID(), UUID()]
        let coordinator = MatchStartCoordinator(
            matchID: UUID(),
            playerIDs: playerIDs
        )

        let expectedCount = await coordinator.expectedPlayerCount
        let connectedCount = await coordinator.connectedPlayerCount
        let allConnected = await coordinator.allPlayersConnected

        #expect(expectedCount == 3)
        #expect(connectedCount == 0)
        #expect(allConnected == false)
    }

    @Test("Coordinator has correct match ID")
    func coordinatorHasCorrectMatchID() async {
        let matchID = UUID()
        let coordinator = MatchStartCoordinator(
            matchID: matchID,
            playerIDs: [UUID()]
        )

        #expect(coordinator.id == matchID)
    }

    @Test("Coordinator with custom timeout")
    func coordinatorWithCustomTimeout() async {
        let coordinator = MatchStartCoordinator(
            matchID: UUID(),
            playerIDs: [UUID()],
            timeout: .seconds(60)
        )

        let expectedCount = await coordinator.expectedPlayerCount
        #expect(expectedCount == 1)
    }

    // MARK: - Connection Tests

    @Test("Player can connect with valid token")
    func playerConnectsWithValidToken() async {
        let playerID = UUID()
        let token = "test-token"
        let coordinator = MatchStartCoordinator(
            matchID: UUID(),
            expectedPlayers: [(playerID: playerID, displayName: "Test", token: token)]
        )

        let result = await coordinator.playerConnected(playerID: playerID, token: token)

        #expect(result == true)
        let connectedCount = await coordinator.connectedPlayerCount
        #expect(connectedCount == 1)
    }

    @Test("Player cannot connect with invalid token")
    func playerCannotConnectWithInvalidToken() async {
        let playerID = UUID()
        let coordinator = MatchStartCoordinator(
            matchID: UUID(),
            expectedPlayers: [(playerID: playerID, displayName: "Test", token: "correct-token")]
        )

        let result = await coordinator.playerConnected(playerID: playerID, token: "wrong-token")

        #expect(result == false)
        let connectedCount = await coordinator.connectedPlayerCount
        #expect(connectedCount == 0)
    }

    @Test("Unknown player cannot connect")
    func unknownPlayerCannotConnect() async {
        let coordinator = MatchStartCoordinator(
            matchID: UUID(),
            expectedPlayers: [(playerID: UUID(), displayName: "Test", token: "token")]
        )

        let result = await coordinator.playerConnected(playerID: UUID(), token: "any-token")

        #expect(result == false)
    }

    @Test("Double connection returns true")
    func doubleConnectionReturnsTrue() async {
        let playerID = UUID()
        let token = "test-token"
        let coordinator = MatchStartCoordinator(
            matchID: UUID(),
            expectedPlayers: [(playerID: playerID, displayName: "Test", token: token)]
        )

        _ = await coordinator.playerConnected(playerID: playerID, token: token)
        let result = await coordinator.playerConnected(playerID: playerID, token: token)

        #expect(result == true)
    }

    @Test("All players connected flag")
    func allPlayersConnectedFlag() async {
        let player1 = UUID()
        let player2 = UUID()
        let coordinator = MatchStartCoordinator(
            matchID: UUID(),
            expectedPlayers: [
                (playerID: player1, displayName: "P1", token: "t1"),
                (playerID: player2, displayName: "P2", token: "t2")
            ]
        )

        var allConnected = await coordinator.allPlayersConnected
        #expect(allConnected == false)

        _ = await coordinator.playerConnected(playerID: player1, token: "t1")
        allConnected = await coordinator.allPlayersConnected
        #expect(allConnected == false)

        _ = await coordinator.playerConnected(playerID: player2, token: "t2")
        allConnected = await coordinator.allPlayersConnected
        #expect(allConnected == true)
    }

    @Test("Connected and pending player IDs")
    func connectedAndPendingPlayerIDs() async {
        let player1 = UUID()
        let player2 = UUID()
        let player3 = UUID()
        let coordinator = MatchStartCoordinator(
            matchID: UUID(),
            expectedPlayers: [
                (playerID: player1, displayName: "P1", token: "t1"),
                (playerID: player2, displayName: "P2", token: "t2"),
                (playerID: player3, displayName: "P3", token: "t3")
            ]
        )

        _ = await coordinator.playerConnected(playerID: player1, token: "t1")
        _ = await coordinator.playerConnected(playerID: player3, token: "t3")

        let connected = await coordinator.connectedPlayerIDs
        let pending = await coordinator.pendingPlayerIDs

        #expect(connected.count == 2)
        #expect(connected.contains(player1))
        #expect(connected.contains(player3))
        #expect(pending.count == 1)
        #expect(pending.contains(player2))
    }

    // MARK: - Disconnection Tests

    @Test("Player can disconnect")
    func playerCanDisconnect() async {
        let playerID = UUID()
        let token = "test-token"
        let coordinator = MatchStartCoordinator(
            matchID: UUID(),
            expectedPlayers: [(playerID: playerID, displayName: "Test", token: token)]
        )

        _ = await coordinator.playerConnected(playerID: playerID, token: token)
        var connectedCount = await coordinator.connectedPlayerCount
        #expect(connectedCount == 1)

        await coordinator.playerDisconnected(playerID: playerID)
        connectedCount = await coordinator.connectedPlayerCount
        #expect(connectedCount == 0)
    }

    // MARK: - Load Progress Tests

    @Test("Update load progress")
    func updateLoadProgress() async {
        let playerID = UUID()
        let token = "test-token"
        let coordinator = MatchStartCoordinator(
            matchID: UUID(),
            expectedPlayers: [(playerID: playerID, displayName: "Test", token: token)]
        )

        _ = await coordinator.playerConnected(playerID: playerID, token: token)
        await coordinator.updateLoadProgress(playerID: playerID, progress: 0.5)

        let state = await coordinator.connectionState(for: playerID)
        #expect(state?.loadProgress == 0.5)
    }

    @Test("Average load progress")
    func averageLoadProgress() async {
        let player1 = UUID()
        let player2 = UUID()
        let coordinator = MatchStartCoordinator(
            matchID: UUID(),
            expectedPlayers: [
                (playerID: player1, displayName: "P1", token: "t1"),
                (playerID: player2, displayName: "P2", token: "t2")
            ]
        )

        _ = await coordinator.playerConnected(playerID: player1, token: "t1")
        _ = await coordinator.playerConnected(playerID: player2, token: "t2")

        await coordinator.updateLoadProgress(playerID: player1, progress: 0.4)
        await coordinator.updateLoadProgress(playerID: player2, progress: 0.6)

        let avgProgress = await coordinator.averageLoadProgress
        #expect(avgProgress == 0.5)
    }

    // MARK: - Wait Tests

    @Test("Wait returns when all connected")
    func waitReturnsWhenAllConnected() async {
        let playerID = UUID()
        let token = "test-token"
        let coordinator = MatchStartCoordinator(
            matchID: UUID(),
            expectedPlayers: [(playerID: playerID, displayName: "Test", token: token)],
            timeout: .seconds(5)
        )

        // Connect in background
        Task {
            try? await Task.sleep(for: .milliseconds(100))
            await coordinator.playerConnected(playerID: playerID, token: token)
        }

        let result = await coordinator.waitForPlayers()

        if case .allConnected(let players) = result {
            #expect(players.count == 1)
            #expect(players.contains(playerID))
        } else {
            Issue.record("Expected allConnected result")
        }
    }

    @Test("Wait returns immediately if all connected")
    func waitReturnsImmediatelyIfAllConnected() async {
        let playerID = UUID()
        let token = "test-token"
        let coordinator = MatchStartCoordinator(
            matchID: UUID(),
            expectedPlayers: [(playerID: playerID, displayName: "Test", token: token)],
            timeout: .seconds(5)
        )

        // Connect before waiting
        _ = await coordinator.playerConnected(playerID: playerID, token: token)

        let result = await coordinator.waitForPlayers()

        if case .allConnected(let players) = result {
            #expect(players.count == 1)
        } else {
            Issue.record("Expected allConnected result")
        }
    }

    @Test("Wait times out with missing players")
    func waitTimesOutWithMissingPlayers() async {
        let player1 = UUID()
        let player2 = UUID()
        let coordinator = MatchStartCoordinator(
            matchID: UUID(),
            expectedPlayers: [
                (playerID: player1, displayName: "P1", token: "t1"),
                (playerID: player2, displayName: "P2", token: "t2")
            ],
            timeout: .milliseconds(200)  // Short timeout for test
        )

        // Only connect one player
        _ = await coordinator.playerConnected(playerID: player1, token: "t1")

        let result = await coordinator.waitForPlayers()

        if case .timeout(let connected, let missing) = result {
            #expect(connected.count == 1)
            #expect(connected.contains(player1))
            #expect(missing.count == 1)
            #expect(missing.contains(player2))
        } else {
            Issue.record("Expected timeout result")
        }
    }

    @Test("Cancel returns canceled result")
    func cancelReturnsCanceledResult() async {
        let coordinator = MatchStartCoordinator(
            matchID: UUID(),
            playerIDs: [UUID()],
            timeout: .seconds(10)
        )

        // Cancel in background
        Task {
            try? await Task.sleep(for: .milliseconds(50))
            await coordinator.cancel()
        }

        let result = await coordinator.waitForPlayers()

        if case .canceled = result {
            // Expected
        } else {
            Issue.record("Expected canceled result")
        }
    }

    @Test("Cancel before wait returns canceled")
    func cancelBeforeWaitReturnsCanceled() async {
        let coordinator = MatchStartCoordinator(
            matchID: UUID(),
            playerIDs: [UUID()],
            timeout: .seconds(10)
        )

        await coordinator.cancel()
        let result = await coordinator.waitForPlayers()

        if case .canceled = result {
            // Expected
        } else {
            Issue.record("Expected canceled result")
        }
    }

    // MARK: - Token Validation Tests

    @Test("Expected token retrieval")
    func expectedTokenRetrieval() async {
        let playerID = UUID()
        let token = "specific-token"
        let coordinator = MatchStartCoordinator(
            matchID: UUID(),
            expectedPlayers: [(playerID: playerID, displayName: "Test", token: token)]
        )

        let expectedToken = await coordinator.expectedToken(for: playerID)
        #expect(expectedToken == token)

        let unknownToken = await coordinator.expectedToken(for: UUID())
        #expect(unknownToken == nil)
    }

    @Test("Validate token")
    func validateToken() async {
        let playerID = UUID()
        let token = "valid-token"
        let coordinator = MatchStartCoordinator(
            matchID: UUID(),
            expectedPlayers: [(playerID: playerID, displayName: "Test", token: token)]
        )

        let validResult = await coordinator.validateToken(token, for: playerID)
        #expect(validResult == true)

        let invalidResult = await coordinator.validateToken("wrong", for: playerID)
        #expect(invalidResult == false)

        let unknownResult = await coordinator.validateToken(token, for: UUID())
        #expect(unknownResult == false)
    }

    // MARK: - State Query Tests

    @Test("All connection states")
    func allConnectionStates() async {
        let player1 = UUID()
        let player2 = UUID()
        let coordinator = MatchStartCoordinator(
            matchID: UUID(),
            expectedPlayers: [
                (playerID: player1, displayName: "P1", token: "t1"),
                (playerID: player2, displayName: "P2", token: "t2")
            ]
        )

        let states = await coordinator.allConnectionStates
        #expect(states.count == 2)
    }

    @Test("Connection state for player")
    func connectionStateForPlayer() async {
        let playerID = UUID()
        let coordinator = MatchStartCoordinator(
            matchID: UUID(),
            expectedPlayers: [(playerID: playerID, displayName: "TestPlayer", token: "token")]
        )

        let state = await coordinator.connectionState(for: playerID)
        #expect(state?.playerID == playerID)
        #expect(state?.displayName == "TestPlayer")
        #expect(state?.connected == false)

        let unknownState = await coordinator.connectionState(for: UUID())
        #expect(unknownState == nil)
    }
}

@Suite("MatchStartResult")
struct MatchStartResultTests {

    @Test("Result cases are distinct")
    func resultCasesDistinct() {
        let results: [MatchStartCoordinator.Result] = [
            .allConnected([UUID()]),
            .timeout(connected: [UUID()], missing: [UUID()]),
            .canceled
        ]

        #expect(results.count == 3)
    }
}

@Suite("PlayerConnectionState")
struct PlayerConnectionStateTests {

    @Test("Initial state values")
    func initialStateValues() {
        let playerID = UUID()
        let state = MatchStartCoordinator.PlayerConnectionState(
            playerID: playerID,
            displayName: "TestPlayer",
            token: "test-token"
        )

        #expect(state.playerID == playerID)
        #expect(state.displayName == "TestPlayer")
        #expect(state.token == "test-token")
        #expect(state.connected == false)
        #expect(state.loadProgress == 0.0)
        #expect(state.connectionTime == nil)
    }
}

@Suite("MatchAuthTokenGenerator")
struct MatchAuthTokenGeneratorTests {

    @Test("Generate token creates non-empty string")
    func generateTokenCreatesNonEmptyString() {
        let token = MatchAuthTokenGenerator.generateToken(
            matchID: UUID(),
            playerID: UUID()
        )

        #expect(!token.isEmpty)
        #expect(token.contains("-"))
    }

    @Test("Generated tokens are unique")
    func generatedTokensAreUnique() {
        let matchID = UUID()
        let playerID = UUID()

        let token1 = MatchAuthTokenGenerator.generateToken(matchID: matchID, playerID: playerID)
        let token2 = MatchAuthTokenGenerator.generateToken(matchID: matchID, playerID: playerID)

        #expect(token1 != token2)
    }

    @Test("Token contains match ID")
    func tokenContainsMatchID() {
        let matchID = UUID()
        let token = MatchAuthTokenGenerator.generateToken(
            matchID: matchID,
            playerID: UUID()
        )

        #expect(token.contains(matchID.uuidString))
    }
}
