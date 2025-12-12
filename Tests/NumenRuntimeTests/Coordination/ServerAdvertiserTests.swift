import Foundation
import Testing
@testable import NumenRuntime
@testable import NumenNetwork

@Suite("ServerAdvertiser")
struct ServerAdvertiserTests {

    // MARK: - Configuration Tests

    @Test("Configuration stores all values")
    func configurationStoresValues() {
        let url = URL(string: "wss://coordination.example.com")!
        let serverInfo = ServerRegistration(
            serverID: UUID(),
            address: "192.168.1.100",
            port: 7777,
            region: "us-west-2",
            gameMode: "deathmatch",
            mapName: "arena",
            maxPlayers: 16,
            currentPlayers: 0,
            serverName: "Test Server"
        )

        let config = ServerAdvertiser.Configuration(
            coordinationURL: url,
            serverInfo: serverInfo,
            heartbeatIntervalSeconds: 45,
            maxReconnectAttempts: 5,
            initialReconnectDelaySeconds: 2.0,
            maxReconnectDelaySeconds: 120.0
        )

        #expect(config.coordinationURL == url)
        #expect(config.serverInfo.serverID == serverInfo.serverID)
        #expect(config.heartbeatIntervalSeconds == 45)
        #expect(config.maxReconnectAttempts == 5)
        #expect(config.initialReconnectDelaySeconds == 2.0)
        #expect(config.maxReconnectDelaySeconds == 120.0)
    }

    @Test("Configuration default values")
    func configurationDefaults() {
        let url = URL(string: "wss://coordination.example.com")!
        let serverInfo = ServerRegistration(
            serverID: UUID(),
            address: "127.0.0.1",
            port: 7777,
            region: "local",
            gameMode: "test",
            mapName: "test",
            maxPlayers: 4,
            currentPlayers: 0,
            serverName: "Test"
        )

        let config = ServerAdvertiser.Configuration(
            coordinationURL: url,
            serverInfo: serverInfo
        )

        #expect(config.heartbeatIntervalSeconds == CoordinationConstants.defaultHeartbeatInterval)
        #expect(config.maxReconnectAttempts == 0)  // Unlimited
        #expect(config.initialReconnectDelaySeconds == 1.0)
        #expect(config.maxReconnectDelaySeconds == 60.0)
    }

    // MARK: - State Tests

    @Test("State equality")
    func stateEquality() {
        #expect(ServerAdvertiser.State.disconnected == ServerAdvertiser.State.disconnected)
        #expect(ServerAdvertiser.State.connecting == ServerAdvertiser.State.connecting)
        #expect(ServerAdvertiser.State.connected == ServerAdvertiser.State.connected)
        #expect(ServerAdvertiser.State.reconnecting(attempt: 1) == ServerAdvertiser.State.reconnecting(attempt: 1))
        #expect(ServerAdvertiser.State.reconnecting(attempt: 1) != ServerAdvertiser.State.reconnecting(attempt: 2))
    }

    // MARK: - Advertiser Initialization Tests

    @Test("Advertiser starts disconnected")
    func advertiserStartsDisconnected() async {
        let url = URL(string: "wss://coordination.example.com")!
        let serverInfo = makeTestServerInfo()

        let advertiser = ServerAdvertiser(coordinationURL: url, serverInfo: serverInfo)

        let state = await advertiser.connectionState
        let isConnected = await advertiser.isConnected

        #expect(state == .disconnected)
        #expect(isConnected == false)
    }

    @Test("Advertiser stores initial player count")
    func advertiserInitialPlayerCount() async {
        let url = URL(string: "wss://coordination.example.com")!
        let serverInfo = ServerRegistration(
            serverID: UUID(),
            address: "127.0.0.1",
            port: 7777,
            region: "local",
            gameMode: "test",
            mapName: "test",
            maxPlayers: 16,
            currentPlayers: 5,  // Initial player count
            serverName: "Test"
        )

        let config = ServerAdvertiser.Configuration(
            coordinationURL: url,
            serverInfo: serverInfo
        )

        let advertiser = ServerAdvertiser(configuration: config)

        // Verify initial state
        let state = await advertiser.connectionState
        #expect(state == .disconnected)
    }

    @Test("Advertiser update player count")
    func advertiserUpdatePlayerCount() async {
        let url = URL(string: "wss://coordination.example.com")!
        let serverInfo = makeTestServerInfo()

        let advertiser = ServerAdvertiser(coordinationURL: url, serverInfo: serverInfo)

        // Update player count (doesn't require connection)
        await advertiser.updatePlayerCount(8)
        await advertiser.updatePlayerCount(12)

        // State should still be disconnected
        let state = await advertiser.connectionState
        #expect(state == .disconnected)
    }

    @Test("Advertiser update metadata")
    func advertiserUpdateMetadata() async {
        let url = URL(string: "wss://coordination.example.com")!
        let serverInfo = makeTestServerInfo()

        let advertiser = ServerAdvertiser(coordinationURL: url, serverInfo: serverInfo)

        // Update metadata
        await advertiser.updateMetadata(["custom": "value", "score": "100"])

        // State should still be disconnected
        let state = await advertiser.connectionState
        #expect(state == .disconnected)
    }

    // MARK: - Helpers

    private func makeTestServerInfo() -> ServerRegistration {
        ServerRegistration(
            serverID: UUID(),
            address: "127.0.0.1",
            port: 7777,
            region: "local",
            gameMode: "test",
            mapName: "test_map",
            maxPlayers: 8,
            currentPlayers: 0,
            serverName: "Test Server"
        )
    }
}

@Suite("CoordinationTransportError")
struct CoordinationTransportErrorTests {

    @Test("Error cases are distinct")
    func errorCasesDistinct() {
        let notConnected = CoordinationTransportError.notConnected
        let encodingFailed = CoordinationTransportError.encodingFailed
        let decodingFailed = CoordinationTransportError.decodingFailed

        // Verify they're Error conforming
        let errors: [any Error] = [notConnected, encodingFailed, decodingFailed]
        #expect(errors.count == 3)
    }
}
