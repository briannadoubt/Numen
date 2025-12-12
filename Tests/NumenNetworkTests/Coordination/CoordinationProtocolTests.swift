import Foundation
import Testing
@testable import NumenNetwork

@Suite("Coordination Protocol")
struct CoordinationProtocolTests {

    // MARK: - Protocol Version Tests

    @Test("Protocol version comparison")
    func protocolVersionComparison() {
        let v1_0 = CoordinationProtocolVersion(major: 1, minor: 0)
        let v1_1 = CoordinationProtocolVersion(major: 1, minor: 1)
        let v2_0 = CoordinationProtocolVersion(major: 2, minor: 0)

        #expect(v1_0 < v1_1)
        #expect(v1_1 < v2_0)
        #expect(v1_0 < v2_0)
        #expect(!(v1_1 < v1_0))
    }

    @Test("Protocol version compatibility")
    func protocolVersionCompatibility() {
        let v1_0 = CoordinationProtocolVersion(major: 1, minor: 0)
        let v1_1 = CoordinationProtocolVersion(major: 1, minor: 1)
        let v2_0 = CoordinationProtocolVersion(major: 2, minor: 0)

        // Same major, higher minor is compatible
        #expect(v1_1.isCompatible(with: v1_0))

        // Same version is compatible
        #expect(v1_0.isCompatible(with: v1_0))

        // Lower minor not compatible (missing features)
        #expect(!v1_0.isCompatible(with: v1_1))

        // Different major not compatible
        #expect(!v2_0.isCompatible(with: v1_0))
        #expect(!v1_0.isCompatible(with: v2_0))
    }

    @Test("Protocol version codable round-trip")
    func protocolVersionCodable() throws {
        let version = CoordinationProtocolVersion.current
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()

        let data = try encoder.encode(version)
        let decoded = try decoder.decode(CoordinationProtocolVersion.self, from: data)

        #expect(decoded == version)
    }

    // MARK: - Server Registration Tests

    @Test("ServerRegistration codable round-trip")
    func serverRegistrationCodable() throws {
        let registration = ServerRegistration(
            serverID: UUID(),
            address: "192.168.1.100",
            port: 7777,
            region: "us-west-2",
            gameMode: "deathmatch",
            mapName: "arena_01",
            maxPlayers: 16,
            currentPlayers: 4,
            serverName: "Test Server",
            passwordProtected: true,
            metadata: ["custom": "value"]
        )

        let encoder = JSONEncoder()
        let decoder = JSONDecoder()

        let data = try encoder.encode(registration)
        let decoded = try decoder.decode(ServerRegistration.self, from: data)

        #expect(decoded == registration)
        #expect(decoded.serverID == registration.serverID)
        #expect(decoded.address == "192.168.1.100")
        #expect(decoded.port == 7777)
        #expect(decoded.region == "us-west-2")
        #expect(decoded.passwordProtected == true)
        #expect(decoded.metadata["custom"] == "value")
    }

    @Test("ServerHeartbeat codable round-trip")
    func serverHeartbeatCodable() throws {
        let heartbeat = ServerHeartbeat(
            serverID: UUID(),
            currentPlayers: 8,
            averageLatencyMs: 45,
            tickRate: 60,
            uptimeSeconds: 3600
        )

        let encoder = JSONEncoder()
        let decoder = JSONDecoder()

        let data = try encoder.encode(heartbeat)
        let decoded = try decoder.decode(ServerHeartbeat.self, from: data)

        #expect(decoded == heartbeat)
        #expect(decoded.averageLatencyMs == 45)
        #expect(decoded.uptimeSeconds == 3600)
    }

    // MARK: - Server Message Tests

    @Test("ServerToCoordinationMessage register case")
    func serverMessageRegister() throws {
        let registration = ServerRegistration(
            serverID: UUID(),
            address: "127.0.0.1",
            port: 7777,
            region: "us-east-1",
            gameMode: "ctf",
            mapName: "fortress",
            maxPlayers: 24,
            currentPlayers: 0,
            serverName: "CTF Server"
        )

        let message = ServerToCoordinationMessage.register(registration)

        let encoder = JSONEncoder()
        let decoder = JSONDecoder()

        let data = try encoder.encode(message)
        let decoded = try decoder.decode(ServerToCoordinationMessage.self, from: data)

        #expect(decoded == message)
    }

    @Test("ServerToCoordinationMessage heartbeat case")
    func serverMessageHeartbeat() throws {
        let heartbeat = ServerHeartbeat(
            serverID: UUID(),
            currentPlayers: 12,
            averageLatencyMs: 30,
            tickRate: 60,
            uptimeSeconds: 7200
        )

        let message = ServerToCoordinationMessage.heartbeat(heartbeat)

        let encoder = JSONEncoder()
        let decoder = JSONDecoder()

        let data = try encoder.encode(message)
        let decoded = try decoder.decode(ServerToCoordinationMessage.self, from: data)

        #expect(decoded == message)
    }

    @Test("ServerToCoordinationMessage deregister case")
    func serverMessageDeregister() throws {
        let message = ServerToCoordinationMessage.deregister

        let encoder = JSONEncoder()
        let decoder = JSONDecoder()

        let data = try encoder.encode(message)
        let decoded = try decoder.decode(ServerToCoordinationMessage.self, from: data)

        #expect(decoded == message)
    }

    // MARK: - Client Message Tests

    @Test("ClientToCoordinationMessage listServers case")
    func clientMessageListServers() throws {
        let request = ListServersRequest(
            regionFilter: "us-west-2",
            gameModeFilter: "deathmatch",
            hideFullServers: true,
            hideEmptyServers: false,
            limit: 50
        )

        let message = ClientToCoordinationMessage.listServers(request)

        let encoder = JSONEncoder()
        let decoder = JSONDecoder()

        let data = try encoder.encode(message)
        let decoded = try decoder.decode(ClientToCoordinationMessage.self, from: data)

        #expect(decoded == message)
    }

    @Test("ClientToCoordinationMessage createLobby case")
    func clientMessageCreateLobby() throws {
        let request = CreateLobbyRequest(
            lobbyName: "My Lobby",
            gameMode: "team-deathmatch",
            mapName: "warehouse",
            maxPlayers: 8,
            password: "secret",
            isPublic: true,
            preferredRegion: "eu-west-1"
        )

        let message = ClientToCoordinationMessage.createLobby(request)

        let encoder = JSONEncoder()
        let decoder = JSONDecoder()

        let data = try encoder.encode(message)
        let decoded = try decoder.decode(ClientToCoordinationMessage.self, from: data)

        #expect(decoded == message)
    }

    @Test("ClientToCoordinationMessage joinLobby case")
    func clientMessageJoinLobby() throws {
        let request = JoinLobbyRequest(
            lobbyID: UUID(),
            password: "secret"
        )

        let message = ClientToCoordinationMessage.joinLobby(request)

        let encoder = JSONEncoder()
        let decoder = JSONDecoder()

        let data = try encoder.encode(message)
        let decoded = try decoder.decode(ClientToCoordinationMessage.self, from: data)

        #expect(decoded == message)
    }

    @Test("ClientToCoordinationMessage setReady case")
    func clientMessageSetReady() throws {
        let message = ClientToCoordinationMessage.setReady(true)

        let encoder = JSONEncoder()
        let decoder = JSONDecoder()

        let data = try encoder.encode(message)
        let decoded = try decoder.decode(ClientToCoordinationMessage.self, from: data)

        #expect(decoded == message)
    }

    @Test("ClientToCoordinationMessage joinQueue case")
    func clientMessageJoinQueue() throws {
        let request = JoinQueueRequest(
            gameMode: "ranked",
            preferredRegions: ["us-west-2", "us-west-1"],
            criteria: ["skill": "1500"]
        )

        let message = ClientToCoordinationMessage.joinQueue(request)

        let encoder = JSONEncoder()
        let decoder = JSONDecoder()

        let data = try encoder.encode(message)
        let decoded = try decoder.decode(ClientToCoordinationMessage.self, from: data)

        #expect(decoded == message)
    }

    // MARK: - Coordination Response Tests

    @Test("CoordinationToClientMessage serverList case")
    func coordinationMessageServerList() throws {
        let servers = [
            ServerInfo(
                serverID: UUID(),
                serverName: "Server 1",
                address: "1.2.3.4",
                port: 7777,
                region: "us-west-2",
                gameMode: "deathmatch",
                mapName: "arena",
                playerCount: 8,
                maxPlayers: 16,
                pingMs: 25
            ),
            ServerInfo(
                serverID: UUID(),
                serverName: "Server 2",
                address: "5.6.7.8",
                port: 7778,
                region: "us-east-1",
                gameMode: "ctf",
                mapName: "fortress",
                playerCount: 12,
                maxPlayers: 24,
                pingMs: 45,
                passwordProtected: true
            )
        ]

        let response = ServerListResponse(servers: servers, totalCount: 2)
        let message = CoordinationToClientMessage.serverList(response)

        let encoder = JSONEncoder()
        let decoder = JSONDecoder()

        let data = try encoder.encode(message)
        let decoded = try decoder.decode(CoordinationToClientMessage.self, from: data)

        #expect(decoded == message)
    }

    @Test("CoordinationToClientMessage lobbyState case")
    func coordinationMessageLobbyState() throws {
        let players = [
            LobbyPlayer(playerID: UUID(), displayName: "Alice", isReady: true, isHost: true),
            LobbyPlayer(playerID: UUID(), displayName: "Bob", isReady: false, isHost: false, team: 1, pingMs: 30)
        ]

        let settings = LobbySettings(
            gameMode: "team-deathmatch",
            mapName: "warehouse",
            maxPlayers: 8,
            isPublic: true,
            hasPassword: false
        )

        let state = LobbyState(
            lobbyID: UUID(),
            lobbyName: "Alice's Lobby",
            hostPlayerID: players[0].playerID,
            players: players,
            settings: settings,
            status: .waiting
        )

        let message = CoordinationToClientMessage.lobbyState(state)

        let encoder = JSONEncoder()
        let decoder = JSONDecoder()

        let data = try encoder.encode(message)
        let decoded = try decoder.decode(CoordinationToClientMessage.self, from: data)

        #expect(decoded == message)
    }

    @Test("CoordinationToClientMessage matchReady case")
    func coordinationMessageMatchReady() throws {
        let matchInfo = MatchInfo(
            serverAddress: "game.example.com",
            serverPort: 7777,
            authToken: "abc123",
            expectedPlayers: 8
        )

        let message = CoordinationToClientMessage.matchReady(matchInfo)

        let encoder = JSONEncoder()
        let decoder = JSONDecoder()

        let data = try encoder.encode(message)
        let decoded = try decoder.decode(CoordinationToClientMessage.self, from: data)

        #expect(decoded == message)
    }

    @Test("CoordinationToClientMessage error case")
    func coordinationMessageError() throws {
        let error = CoordinationError(
            code: .lobbyFull,
            message: "The lobby is full"
        )

        let message = CoordinationToClientMessage.error(error)

        let encoder = JSONEncoder()
        let decoder = JSONDecoder()

        let data = try encoder.encode(message)
        let decoded = try decoder.decode(CoordinationToClientMessage.self, from: data)

        #expect(decoded == message)
    }

    // MARK: - Lobby Types Tests

    @Test("LobbyStatus all cases codable")
    func lobbyStatusCodable() throws {
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()

        for status in [LobbyStatus.waiting, .countdown, .starting, .inGame, .closed] {
            let data = try encoder.encode(status)
            let decoded = try decoder.decode(LobbyStatus.self, from: data)
            #expect(decoded == status)
        }
    }

    @Test("LobbyPlayer with all fields")
    func lobbyPlayerAllFields() throws {
        let player = LobbyPlayer(
            playerID: UUID(),
            displayName: "TestPlayer",
            isReady: true,
            isHost: true,
            team: 2,
            pingMs: 55
        )

        let encoder = JSONEncoder()
        let decoder = JSONDecoder()

        let data = try encoder.encode(player)
        let decoded = try decoder.decode(LobbyPlayer.self, from: data)

        #expect(decoded == player)
        #expect(decoded.id == player.playerID)
        #expect(decoded.team == 2)
        #expect(decoded.pingMs == 55)
    }

    // MARK: - Error Tests

    @Test("CoordinationError all codes codable")
    func coordinationErrorCodesCodable() throws {
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()

        let allCodes: [CoordinationError.ErrorCode] = [
            .serverNotFound, .lobbyNotFound, .lobbyFull, .invalidPassword,
            .notInLobby, .notHost, .alreadyInLobby, .alreadyInQueue,
            .notInQueue, .matchmakingFailed, .serverUnavailable,
            .invalidRequest, .rateLimited, .protocolMismatch, .internalError
        ]

        for code in allCodes {
            let error = CoordinationError(code: code, message: "Test error")
            let data = try encoder.encode(error)
            let decoded = try decoder.decode(CoordinationError.self, from: data)
            #expect(decoded.code == code)
        }
    }

    // MARK: - Envelope Tests

    @Test("CoordinationEnvelope wraps message with version")
    func coordinationEnvelopeWrapsMessage() throws {
        let message = ClientToCoordinationMessage.leaveLobby
        let envelope = CoordinationEnvelope(message: message)

        #expect(envelope.version == .current)
        #expect(envelope.timestamp > 0)

        let encoder = JSONEncoder()
        let decoder = JSONDecoder()

        let data = try encoder.encode(envelope)
        let decoded = try decoder.decode(CoordinationEnvelope<ClientToCoordinationMessage>.self, from: data)

        #expect(decoded.message == message)
        #expect(decoded.version == .current)
    }

    // MARK: - Constants Tests

    @Test("Coordination constants have expected values")
    func coordinationConstantsValues() {
        #expect(CoordinationConstants.defaultHeartbeatInterval == 30)
        #expect(CoordinationConstants.serverTimeoutSeconds == 90)
        #expect(CoordinationConstants.defaultCountdownSeconds == 5)
        #expect(CoordinationConstants.matchAcceptTimeout == 30)
    }

    // MARK: - Queue Tests

    @Test("QueueStatus codable round-trip")
    func queueStatusCodable() throws {
        let status = QueueStatus(
            position: 5,
            estimatedWaitSeconds: 120,
            playersFound: 3,
            playersNeeded: 4
        )

        let encoder = JSONEncoder()
        let decoder = JSONDecoder()

        let data = try encoder.encode(status)
        let decoded = try decoder.decode(QueueStatus.self, from: data)

        #expect(decoded == status)
        #expect(decoded.position == 5)
        #expect(decoded.estimatedWaitSeconds == 120)
    }

    @Test("MatchFoundNotification codable round-trip")
    func matchFoundNotificationCodable() throws {
        let matchInfo = MatchInfo(
            serverAddress: "match.server.com",
            serverPort: 8080,
            authToken: "token123",
            expectedPlayers: 10
        )

        let notification = MatchFoundNotification(
            matchInfo: matchInfo,
            acceptTimeoutSeconds: 45
        )

        let encoder = JSONEncoder()
        let decoder = JSONDecoder()

        let data = try encoder.encode(notification)
        let decoded = try decoder.decode(MatchFoundNotification.self, from: data)

        #expect(decoded == notification)
        #expect(decoded.acceptTimeoutSeconds == 45)
    }

    // MARK: - Server Response Tests

    @Test("RegistrationAcknowledgment codable round-trip")
    func registrationAckCodable() throws {
        let ack = RegistrationAcknowledgment(
            serverID: UUID(),
            heartbeatIntervalSeconds: 45
        )

        let encoder = JSONEncoder()
        let decoder = JSONDecoder()

        let data = try encoder.encode(ack)
        let decoded = try decoder.decode(RegistrationAcknowledgment.self, from: data)

        #expect(decoded == ack)
        #expect(decoded.heartbeatIntervalSeconds == 45)
    }

    @Test("PlayersAssignedNotification codable round-trip")
    func playersAssignedCodable() throws {
        let notification = PlayersAssignedNotification(
            matchID: UUID(),
            expectedTokens: ["token1", "token2", "token3"],
            gameMode: "ranked"
        )

        let encoder = JSONEncoder()
        let decoder = JSONDecoder()

        let data = try encoder.encode(notification)
        let decoded = try decoder.decode(PlayersAssignedNotification.self, from: data)

        #expect(decoded == notification)
        #expect(decoded.expectedTokens.count == 3)
    }
}
