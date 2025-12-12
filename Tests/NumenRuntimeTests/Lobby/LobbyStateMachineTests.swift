import Foundation
import Testing
@testable import NumenRuntime
@testable import NumenNetwork

@Suite("LobbyStateMachine")
struct LobbyStateMachineTests {

    // MARK: - Initialization Tests

    @Test("Creates lobby in waiting state")
    func createsLobbyInWaitingState() async {
        let lobby = await makeLobby()

        let state = await lobby.state
        #expect(state.status == .waiting)
        #expect(state.players.count == 1)
        #expect(state.players[0].isHost == true)
        #expect(state.countdownSeconds == nil)
    }

    @Test("Host is first player")
    func hostIsFirstPlayer() async {
        let hostID = UUID()
        let lobby = await makeLobby(hostID: hostID, hostName: "HostPlayer")

        let state = await lobby.state
        #expect(state.hostPlayerID == hostID)
        #expect(state.players[0].playerID == hostID)
        #expect(state.players[0].displayName == "HostPlayer")
    }

    // MARK: - Player Join Tests

    @Test("Player can join lobby")
    func playerCanJoin() async throws {
        let hostID = UUID()
        let lobby = await makeLobby(hostID: hostID)
        let playerID = UUID()

        let state = try await lobby.apply(.playerJoin(playerID, displayName: "Player2"), by: playerID)

        #expect(state.players.count == 2)
        #expect(state.players[1].displayName == "Player2")
        #expect(state.players[1].isHost == false)
        #expect(state.players[1].isReady == false)
    }

    @Test("Cannot join full lobby")
    func cannotJoinFullLobby() async throws {
        let hostID = UUID()
        let settings = MutableLobbySettings(maxPlayers: 2)
        let lobby = await makeLobby(hostID: hostID, settings: settings)

        // Add one player to fill the lobby
        let player2 = UUID()
        try await lobby.apply(.playerJoin(player2, displayName: "Player2"), by: player2)

        // Try to add third player
        let player3 = UUID()
        await #expect(throws: LobbyStateMachine.LobbyError.self) {
            try await lobby.apply(.playerJoin(player3, displayName: "Player3"), by: player3)
        }
    }

    @Test("Cannot join twice")
    func cannotJoinTwice() async throws {
        let hostID = UUID()
        let lobby = await makeLobby(hostID: hostID)
        let playerID = UUID()

        try await lobby.apply(.playerJoin(playerID, displayName: "Player2"), by: playerID)

        await #expect(throws: LobbyStateMachine.LobbyError.self) {
            try await lobby.apply(.playerJoin(playerID, displayName: "Player2Again"), by: playerID)
        }
    }

    @Test("Cannot join during countdown")
    func cannotJoinDuringCountdown() async throws {
        let hostID = UUID()
        let settings = MutableLobbySettings(minPlayers: 1)
        let lobby = await makeLobby(hostID: hostID, settings: settings)

        // Host readies up and starts countdown
        try await lobby.apply(.playerReady(hostID, true), by: hostID)
        try await lobby.apply(.startCountdown, by: hostID)

        let playerID = UUID()
        await #expect(throws: LobbyStateMachine.LobbyError.self) {
            try await lobby.apply(.playerJoin(playerID, displayName: "LatePlayer"), by: playerID)
        }
    }

    // MARK: - Player Leave Tests

    @Test("Player can leave lobby")
    func playerCanLeave() async throws {
        let hostID = UUID()
        let lobby = await makeLobby(hostID: hostID)
        let playerID = UUID()

        try await lobby.apply(.playerJoin(playerID, displayName: "Player2"), by: playerID)
        let state = try await lobby.apply(.playerLeave(playerID), by: playerID)

        #expect(state.players.count == 1)
        #expect(state.players[0].playerID == hostID)
    }

    @Test("Host leaving migrates to next player")
    func hostLeavingMigratesHost() async throws {
        let hostID = UUID()
        let lobby = await makeLobby(hostID: hostID)
        let player2ID = UUID()

        try await lobby.apply(.playerJoin(player2ID, displayName: "Player2"), by: player2ID)
        let state = try await lobby.apply(.playerLeave(hostID), by: hostID)

        #expect(state.players.count == 1)
        #expect(state.hostPlayerID == player2ID)
        #expect(state.players[0].isHost == true)
    }

    @Test("Player leaving during countdown cancels if below minimum")
    func playerLeavingCancelsCountdown() async throws {
        let hostID = UUID()
        let settings = MutableLobbySettings(minPlayers: 2)
        let lobby = await makeLobby(hostID: hostID, settings: settings)
        let player2ID = UUID()

        try await lobby.apply(.playerJoin(player2ID, displayName: "Player2"), by: player2ID)
        try await lobby.apply(.playerReady(hostID, true), by: hostID)
        try await lobby.apply(.playerReady(player2ID, true), by: player2ID)
        try await lobby.apply(.startCountdown, by: hostID)

        var state = await lobby.state
        #expect(state.status == .countdown)

        state = try await lobby.apply(.playerLeave(player2ID), by: player2ID)
        #expect(state.status == .waiting)
        #expect(state.countdownSeconds == nil)
    }

    // MARK: - Ready State Tests

    @Test("Player can ready up")
    func playerCanReady() async throws {
        let hostID = UUID()
        let lobby = await makeLobby(hostID: hostID)

        let state = try await lobby.apply(.playerReady(hostID, true), by: hostID)

        #expect(state.players[0].isReady == true)
    }

    @Test("Player can unready")
    func playerCanUnready() async throws {
        let hostID = UUID()
        let lobby = await makeLobby(hostID: hostID)

        try await lobby.apply(.playerReady(hostID, true), by: hostID)
        let state = try await lobby.apply(.playerReady(hostID, false), by: hostID)

        #expect(state.players[0].isReady == false)
    }

    // MARK: - Countdown Tests

    @Test("Host can start countdown when enough players ready")
    func hostCanStartCountdown() async throws {
        let hostID = UUID()
        let settings = MutableLobbySettings(minPlayers: 1, countdownSeconds: 5)
        let lobby = await makeLobby(hostID: hostID, settings: settings)

        try await lobby.apply(.playerReady(hostID, true), by: hostID)
        let state = try await lobby.apply(.startCountdown, by: hostID)

        #expect(state.status == .countdown)
        #expect(state.countdownSeconds == 5)
    }

    @Test("Cannot start countdown without enough ready players")
    func cannotStartCountdownWithoutReady() async throws {
        let hostID = UUID()
        let settings = MutableLobbySettings(minPlayers: 2)
        let lobby = await makeLobby(hostID: hostID, settings: settings)
        let player2ID = UUID()

        try await lobby.apply(.playerJoin(player2ID, displayName: "Player2"), by: player2ID)
        try await lobby.apply(.playerReady(hostID, true), by: hostID)
        // Player2 not ready

        await #expect(throws: LobbyStateMachine.LobbyError.self) {
            try await lobby.apply(.startCountdown, by: hostID)
        }
    }

    @Test("Non-host cannot start countdown")
    func nonHostCannotStartCountdown() async throws {
        let hostID = UUID()
        let settings = MutableLobbySettings(minPlayers: 1)
        let lobby = await makeLobby(hostID: hostID, settings: settings)
        let player2ID = UUID()

        try await lobby.apply(.playerJoin(player2ID, displayName: "Player2"), by: player2ID)
        try await lobby.apply(.playerReady(hostID, true), by: hostID)

        await #expect(throws: LobbyStateMachine.LobbyError.self) {
            try await lobby.apply(.startCountdown, by: player2ID)
        }
    }

    @Test("Host can cancel countdown")
    func hostCanCancelCountdown() async throws {
        let hostID = UUID()
        let settings = MutableLobbySettings(minPlayers: 1)
        let lobby = await makeLobby(hostID: hostID, settings: settings)

        try await lobby.apply(.playerReady(hostID, true), by: hostID)
        try await lobby.apply(.startCountdown, by: hostID)

        let state = try await lobby.apply(.cancelCountdown, by: hostID)

        #expect(state.status == .waiting)
        #expect(state.countdownSeconds == nil)
    }

    @Test("Countdown tick decrements timer")
    func countdownTickDecrements() async throws {
        let hostID = UUID()
        let settings = MutableLobbySettings(minPlayers: 1, countdownSeconds: 3)
        let lobby = await makeLobby(hostID: hostID, settings: settings)

        try await lobby.apply(.playerReady(hostID, true), by: hostID)
        try await lobby.apply(.startCountdown, by: hostID)

        var state = await lobby.tick()
        #expect(state.status == .countdown)
        #expect(state.countdownSeconds == 2)

        state = await lobby.tick()
        #expect(state.countdownSeconds == 1)

        state = await lobby.tick()
        #expect(state.status == .starting)
        #expect(state.countdownSeconds == nil)
    }

    // MARK: - Force Start Tests

    @Test("Host can force start")
    func hostCanForceStart() async throws {
        let hostID = UUID()
        let lobby = await makeLobby(hostID: hostID)

        let state = try await lobby.apply(.forceStart, by: hostID)

        #expect(state.status == .starting)
    }

    @Test("Force start from countdown")
    func forceStartFromCountdown() async throws {
        let hostID = UUID()
        let settings = MutableLobbySettings(minPlayers: 1)
        let lobby = await makeLobby(hostID: hostID, settings: settings)

        try await lobby.apply(.playerReady(hostID, true), by: hostID)
        try await lobby.apply(.startCountdown, by: hostID)

        let state = try await lobby.apply(.forceStart, by: hostID)

        #expect(state.status == .starting)
    }

    // MARK: - Settings Tests

    @Test("Host can update settings")
    func hostCanUpdateSettings() async throws {
        let hostID = UUID()
        let lobby = await makeLobby(hostID: hostID)

        let newSettings = MutableLobbySettings(
            minPlayers: 4,
            maxPlayers: 16,
            gameMode: "deathmatch",
            mapName: "arena"
        )
        let state = try await lobby.apply(.updateSettings(newSettings), by: hostID)

        #expect(state.settings.gameMode == "deathmatch")
        #expect(state.settings.mapName == "arena")
        #expect(state.settings.maxPlayers == 16)
    }

    @Test("Non-host cannot update settings")
    func nonHostCannotUpdateSettings() async throws {
        let hostID = UUID()
        let lobby = await makeLobby(hostID: hostID)
        let player2ID = UUID()

        try await lobby.apply(.playerJoin(player2ID, displayName: "Player2"), by: player2ID)

        let newSettings = MutableLobbySettings(gameMode: "ctf")
        await #expect(throws: LobbyStateMachine.LobbyError.self) {
            try await lobby.apply(.updateSettings(newSettings), by: player2ID)
        }
    }

    @Test("Cannot update settings during countdown")
    func cannotUpdateSettingsDuringCountdown() async throws {
        let hostID = UUID()
        let settings = MutableLobbySettings(minPlayers: 1)
        let lobby = await makeLobby(hostID: hostID, settings: settings)

        try await lobby.apply(.playerReady(hostID, true), by: hostID)
        try await lobby.apply(.startCountdown, by: hostID)

        let newSettings = MutableLobbySettings(gameMode: "ctf")
        await #expect(throws: LobbyStateMachine.LobbyError.self) {
            try await lobby.apply(.updateSettings(newSettings), by: hostID)
        }
    }

    // MARK: - Team Tests

    @Test("Player can set own team")
    func playerCanSetOwnTeam() async throws {
        let hostID = UUID()
        let lobby = await makeLobby(hostID: hostID)

        let state = try await lobby.apply(.setTeam(hostID, team: 1), by: hostID)

        #expect(state.players[0].team == 1)
    }

    @Test("Host can set any player team")
    func hostCanSetAnyTeam() async throws {
        let hostID = UUID()
        let lobby = await makeLobby(hostID: hostID)
        let player2ID = UUID()

        try await lobby.apply(.playerJoin(player2ID, displayName: "Player2"), by: player2ID)
        let state = try await lobby.apply(.setTeam(player2ID, team: 2), by: hostID)

        #expect(state.players[1].team == 2)
    }

    @Test("Non-host cannot set other player team")
    func nonHostCannotSetOtherTeam() async throws {
        let hostID = UUID()
        let lobby = await makeLobby(hostID: hostID)
        let player2ID = UUID()

        try await lobby.apply(.playerJoin(player2ID, displayName: "Player2"), by: player2ID)

        await #expect(throws: LobbyStateMachine.LobbyError.self) {
            try await lobby.apply(.setTeam(hostID, team: 2), by: player2ID)
        }
    }

    // MARK: - Kick Tests

    @Test("Host can kick player")
    func hostCanKickPlayer() async throws {
        let hostID = UUID()
        let lobby = await makeLobby(hostID: hostID)
        let player2ID = UUID()

        try await lobby.apply(.playerJoin(player2ID, displayName: "Player2"), by: player2ID)
        let state = try await lobby.apply(.kickPlayer(player2ID), by: hostID)

        #expect(state.players.count == 1)
        #expect(!state.players.contains { $0.playerID == player2ID })
    }

    @Test("Host cannot kick self")
    func hostCannotKickSelf() async throws {
        let hostID = UUID()
        let lobby = await makeLobby(hostID: hostID)

        await #expect(throws: LobbyStateMachine.LobbyError.self) {
            try await lobby.apply(.kickPlayer(hostID), by: hostID)
        }
    }

    @Test("Non-host cannot kick")
    func nonHostCannotKick() async throws {
        let hostID = UUID()
        let lobby = await makeLobby(hostID: hostID)
        let player2ID = UUID()
        let player3ID = UUID()

        try await lobby.apply(.playerJoin(player2ID, displayName: "Player2"), by: player2ID)
        try await lobby.apply(.playerJoin(player3ID, displayName: "Player3"), by: player3ID)

        await #expect(throws: LobbyStateMachine.LobbyError.self) {
            try await lobby.apply(.kickPlayer(player3ID), by: player2ID)
        }
    }

    // MARK: - State Transition Tests

    @Test("Transition to in-game")
    func transitionToInGame() async throws {
        let hostID = UUID()
        let settings = MutableLobbySettings(minPlayers: 1)
        let lobby = await makeLobby(hostID: hostID, settings: settings)

        try await lobby.apply(.playerReady(hostID, true), by: hostID)
        try await lobby.apply(.forceStart, by: hostID)
        await lobby.transitionToInGame()

        let state = await lobby.state
        #expect(state.status == .inGame)
    }

    // MARK: - Query Tests

    @Test("canStart returns correct value")
    func canStartReturnsCorrectValue() async throws {
        let hostID = UUID()
        let settings = MutableLobbySettings(minPlayers: 2)
        let lobby = await makeLobby(hostID: hostID, settings: settings)
        let player2ID = UUID()

        var canStart = await lobby.canStart
        #expect(canStart == false)

        try await lobby.apply(.playerJoin(player2ID, displayName: "Player2"), by: player2ID)
        canStart = await lobby.canStart
        #expect(canStart == false)

        try await lobby.apply(.playerReady(hostID, true), by: hostID)
        canStart = await lobby.canStart
        #expect(canStart == false)

        try await lobby.apply(.playerReady(player2ID, true), by: player2ID)
        canStart = await lobby.canStart
        #expect(canStart == true)
    }

    @Test("isFull returns correct value")
    func isFullReturnsCorrectValue() async throws {
        let hostID = UUID()
        let settings = MutableLobbySettings(maxPlayers: 2)
        let lobby = await makeLobby(hostID: hostID, settings: settings)
        let player2ID = UUID()

        var isFull = await lobby.isFull
        #expect(isFull == false)

        try await lobby.apply(.playerJoin(player2ID, displayName: "Player2"), by: player2ID)
        isFull = await lobby.isFull
        #expect(isFull == true)
    }

    // MARK: - Helpers

    private func makeLobby(
        hostID: UUID = UUID(),
        hostName: String = "Host",
        settings: MutableLobbySettings = MutableLobbySettings()
    ) async -> LobbyStateMachine {
        LobbyStateMachine(
            lobbyID: UUID(),
            lobbyName: "Test Lobby",
            hostPlayerID: hostID,
            hostDisplayName: hostName,
            settings: settings
        )
    }
}

@Suite("LobbyError")
struct LobbyErrorTests {

    @Test("Error cases are distinct")
    func errorCasesDistinct() {
        let errors: [LobbyStateMachine.LobbyError] = [
            .notHost,
            .lobbyFull,
            .playerNotFound,
            .invalidState("test"),
            .minimumPlayersNotReady,
            .alreadyInLobby
        ]

        #expect(errors.count == 6)
    }
}

@Suite("MutableLobbySettings")
struct MutableLobbySettingsTests {

    @Test("Default values")
    func defaultValues() {
        let settings = MutableLobbySettings()

        #expect(settings.minPlayers == 2)
        #expect(settings.maxPlayers == 8)
        #expect(settings.countdownSeconds == 5)
        #expect(settings.gameMode == "default")
        #expect(settings.mapName == "default")
        #expect(settings.isPublic == true)
        #expect(settings.hasPassword == false)
        #expect(settings.customSettings.isEmpty)
    }

    @Test("Custom values")
    func customValues() {
        let settings = MutableLobbySettings(
            minPlayers: 4,
            maxPlayers: 16,
            countdownSeconds: 10,
            gameMode: "deathmatch",
            mapName: "arena",
            isPublic: false,
            hasPassword: true,
            customSettings: ["score_limit": "100"]
        )

        #expect(settings.minPlayers == 4)
        #expect(settings.maxPlayers == 16)
        #expect(settings.countdownSeconds == 10)
        #expect(settings.gameMode == "deathmatch")
        #expect(settings.mapName == "arena")
        #expect(settings.isPublic == false)
        #expect(settings.hasPassword == true)
        #expect(settings.customSettings["score_limit"] == "100")
    }

    @Test("Converts to LobbySettings")
    func convertsToLobbySettings() {
        let mutable = MutableLobbySettings(
            maxPlayers: 12,
            gameMode: "ctf",
            mapName: "fortress",
            isPublic: true,
            hasPassword: false
        )

        let settings = mutable.toLobbySettings()

        #expect(settings.gameMode == "ctf")
        #expect(settings.mapName == "fortress")
        #expect(settings.maxPlayers == 12)
        #expect(settings.isPublic == true)
        #expect(settings.hasPassword == false)
    }
}
