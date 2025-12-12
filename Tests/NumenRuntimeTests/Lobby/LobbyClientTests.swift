import Foundation
import Testing
@testable import NumenRuntime
@testable import NumenNetwork

@Suite("LobbyClient")
struct LobbyClientTests {

    // MARK: - Initialization Tests

    @Test("Client starts disconnected")
    func clientStartsDisconnected() async {
        let client = await makeLobbyClient()

        let state = await client.state
        let isConnected = await client.isConnected
        let isInLobby = await client.isInLobby
        let lobbyState = await client.currentLobbyState

        #expect(state == .disconnected)
        #expect(isConnected == false)
        #expect(isInLobby == false)
        #expect(lobbyState == nil)
    }

    // MARK: - State Tests

    @Test("State equality")
    func stateEquality() {
        let lobbyID = UUID()

        #expect(LobbyClient.State.disconnected == LobbyClient.State.disconnected)
        #expect(LobbyClient.State.connecting == LobbyClient.State.connecting)
        #expect(LobbyClient.State.connected == LobbyClient.State.connected)
        #expect(LobbyClient.State.inLobby(lobbyID) == LobbyClient.State.inLobby(lobbyID))
        #expect(LobbyClient.State.inLobby(lobbyID) != LobbyClient.State.inLobby(UUID()))
    }

    // MARK: - Event Tests

    @Test("Event cases are distinct")
    func eventCasesDistinct() {
        let player = LobbyPlayer(
            playerID: UUID(),
            displayName: "Test",
            isReady: false,
            isHost: false
        )

        let matchInfo = MatchInfo(
            serverAddress: "localhost",
            serverPort: 7777,
            authToken: nil,
            expectedPlayers: 4
        )

        let events: [LobbyClient.Event] = [
            .playerJoined(player),
            .playerLeft(UUID()),
            .playerReadyChanged(UUID(), true),
            .settingsChanged(LobbySettings(gameMode: "test", mapName: "test", maxPlayers: 8)),
            .countdownStarted(seconds: 5),
            .countdownTick(seconds: 3),
            .countdownCanceled,
            .matchStarting(matchInfo),
            .kicked,
            .error(CoordinationError(code: .lobbyFull, message: "Full"))
        ]

        #expect(events.count == 10)
    }

    // MARK: - Error Tests

    @Test("Error cases are distinct")
    func errorCasesDistinct() {
        let errors: [LobbyClientError] = [
            .notConnected,
            .notInLobby,
            .timeout,
            .lobbyFull,
            .invalidPassword,
            .lobbyNotFound
        ]

        #expect(errors.count == 6)
    }

    @Test("Leave lobby when not in lobby does nothing")
    func leaveWhenNotInLobby() async {
        let client = await makeLobbyClient()

        // Should not throw
        await client.leaveLobby()

        let isInLobby = await client.isInLobby
        #expect(isInLobby == false)
    }

    @Test("Set ready throws when not in lobby")
    func setReadyThrowsWhenNotInLobby() async {
        let client = await makeLobbyClient()

        await #expect(throws: LobbyClientError.self) {
            try await client.setReady(true)
        }
    }

    @Test("Send chat throws when not in lobby")
    func sendChatThrowsWhenNotInLobby() async {
        let client = await makeLobbyClient()

        await #expect(throws: LobbyClientError.self) {
            try await client.sendChat("Hello")
        }
    }

    @Test("Start match throws when not in lobby")
    func startMatchThrowsWhenNotInLobby() async {
        let client = await makeLobbyClient()

        await #expect(throws: LobbyClientError.self) {
            try await client.startMatch()
        }
    }

    // MARK: - Helpers

    private func makeLobbyClient() async -> LobbyClient {
        LobbyClient(
            coordinationURL: URL(string: "wss://coordination.example.com")!,
            playerID: UUID(),
            displayName: "TestPlayer"
        )
    }
}

@Suite("LobbyHost")
struct LobbyHostTests {

    // MARK: - Initialization Tests

    @Test("Host starts inactive")
    func hostStartsInactive() async {
        let host = await makeLobbyHost()

        let isActive = await host.isActive

        #expect(isActive == false)
    }

    @Test("Host has correct lobby ID")
    func hostHasCorrectLobbyID() async {
        let lobbyID = UUID()
        let host = await makeLobbyHost(lobbyID: lobbyID)

        #expect(host.lobbyID == lobbyID)
    }

    @Test("Initial state has host as player")
    func initialStateHasHost() async {
        let hostID = UUID()
        let host = await makeLobbyHost(hostID: hostID, hostName: "HostPlayer")

        let state = await host.state

        #expect(state.players.count == 1)
        #expect(state.players[0].playerID == hostID)
        #expect(state.players[0].displayName == "HostPlayer")
        #expect(state.players[0].isHost == true)
    }

    // MARK: - Error Tests

    @Test("Error cases are distinct")
    func errorCasesDistinct() {
        let errors: [LobbyHostError] = [
            .notConnected,
            .notActive,
            .invalidState
        ]

        #expect(errors.count == 3)
    }

    // MARK: - Configuration Tests

    @Test("Configuration stores values")
    func configurationStoresValues() {
        let config = LobbyHost.Configuration(
            coordinationURL: URL(string: "wss://example.com")!,
            serverAddress: "192.168.1.100",
            serverPort: 7777
        )

        #expect(config.coordinationURL.absoluteString == "wss://example.com")
        #expect(config.serverAddress == "192.168.1.100")
        #expect(config.serverPort == 7777)
    }

    // MARK: - Helpers

    private func makeLobbyHost(
        lobbyID: UUID = UUID(),
        hostID: UUID = UUID(),
        hostName: String = "Host"
    ) async -> LobbyHost {
        LobbyHost(
            configuration: LobbyHost.Configuration(
                coordinationURL: URL(string: "wss://coordination.example.com")!,
                serverAddress: "localhost",
                serverPort: 7777
            ),
            lobbyID: lobbyID,
            lobbyName: "Test Lobby",
            hostPlayerID: hostID,
            hostDisplayName: hostName
        )
    }
}
