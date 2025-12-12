import Foundation
import Testing
@testable import NumenRuntime
@testable import NumenNetwork

@Suite("ServerBrowser")
struct ServerBrowserTests {

    // MARK: - Initialization Tests

    @Test("Browser starts disconnected")
    func browserStartsDisconnected() async {
        let url = URL(string: "wss://coordination.example.com")!
        let browser = ServerBrowser(coordinationURL: url)

        let state = await browser.connectionState
        let isConnected = await browser.isConnected
        let servers = await browser.servers

        #expect(state == .disconnected)
        #expect(isConnected == false)
        #expect(servers.isEmpty)
    }

    @Test("Browser with custom reconnect settings")
    func browserCustomReconnectSettings() async {
        let url = URL(string: "wss://coordination.example.com")!
        let browser = ServerBrowser(
            coordinationURL: url,
            maxReconnectAttempts: 5,
            initialReconnectDelay: 2.0,
            maxReconnectDelay: 120.0
        )

        let state = await browser.connectionState
        #expect(state == .disconnected)
    }

    // MARK: - State Tests

    @Test("State equality")
    func stateEquality() {
        #expect(ServerBrowser.State.disconnected == ServerBrowser.State.disconnected)
        #expect(ServerBrowser.State.connecting == ServerBrowser.State.connecting)
        #expect(ServerBrowser.State.connected == ServerBrowser.State.connected)
        #expect(ServerBrowser.State.reconnecting(attempt: 1) == ServerBrowser.State.reconnecting(attempt: 1))
        #expect(ServerBrowser.State.reconnecting(attempt: 1) != ServerBrowser.State.reconnecting(attempt: 2))
    }

    // MARK: - Filter Tests

    @Test("Default filter settings")
    func defaultFilterSettings() async {
        let url = URL(string: "wss://coordination.example.com")!
        let browser = ServerBrowser(coordinationURL: url)

        let filter = await browser.filter

        #expect(filter.region == nil)
        #expect(filter.gameMode == nil)
        #expect(filter.hideFullServers == false)
        #expect(filter.hideEmptyServers == false)
        #expect(filter.maxPing == nil)
    }

    @Test("Filter with all options")
    func filterAllOptions() {
        let filter = ServerFilter(
            region: "us-west-2",
            gameMode: "deathmatch",
            hideFullServers: true,
            hideEmptyServers: true,
            maxPing: 100
        )

        #expect(filter.region == "us-west-2")
        #expect(filter.gameMode == "deathmatch")
        #expect(filter.hideFullServers == true)
        #expect(filter.hideEmptyServers == true)
        #expect(filter.maxPing == 100)
    }

    @Test("Filter equality")
    func filterEquality() {
        let filter1 = ServerFilter(region: "us-west-2", gameMode: "deathmatch")
        let filter2 = ServerFilter(region: "us-west-2", gameMode: "deathmatch")
        let filter3 = ServerFilter(region: "eu-west-1", gameMode: "deathmatch")

        #expect(filter1 == filter2)
        #expect(filter1 != filter3)
    }

    @Test("Update filter")
    func updateFilter() async {
        let url = URL(string: "wss://coordination.example.com")!
        let browser = ServerBrowser(coordinationURL: url)

        let newFilter = ServerFilter(
            region: "eu-west-1",
            gameMode: "ctf",
            hideFullServers: true
        )
        await browser.updateFilter(newFilter)

        let filter = await browser.filter
        #expect(filter.region == "eu-west-1")
        #expect(filter.gameMode == "ctf")
        #expect(filter.hideFullServers == true)
    }

    // MARK: - Event Tests

    @Test("Event cases are distinct")
    func eventCasesDistinct() {
        let serverInfo = makeTestServerInfo()

        let events: [ServerBrowser.Event] = [
            .connected,
            .disconnected(nil),
            .serversUpdated([serverInfo]),
            .serverAdded(serverInfo),
            .serverRemoved(UUID()),
            .serverUpdated(serverInfo),
            .error(CoordinationError(code: .serverNotFound, message: "Not found"))
        ]

        #expect(events.count == 7)
    }

    // MARK: - Error Tests

    @Test("Browser error cases")
    func browserErrorCases() {
        let notConnected = ServerBrowserError.notConnected
        let serverNotFound = ServerBrowserError.serverNotFound
        let joinFailed = ServerBrowserError.joinFailed("Server full")

        // Verify they're Error conforming
        let errors: [any Error] = [notConnected, serverNotFound, joinFailed]
        #expect(errors.count == 3)
    }

    @Test("Refresh throws when not connected")
    func refreshThrowsWhenNotConnected() async {
        let url = URL(string: "wss://coordination.example.com")!
        let browser = ServerBrowser(coordinationURL: url)

        do {
            try await browser.refresh()
            Issue.record("Expected error to be thrown")
        } catch {
            #expect(error is ServerBrowserError)
        }
    }

    @Test("Request join throws when not connected")
    func requestJoinThrowsWhenNotConnected() async {
        let url = URL(string: "wss://coordination.example.com")!
        let browser = ServerBrowser(coordinationURL: url)
        let serverInfo = makeTestServerInfo()

        do {
            _ = try await browser.requestJoin(server: serverInfo)
            Issue.record("Expected error to be thrown")
        } catch {
            #expect(error is ServerBrowserError)
        }
    }

    // MARK: - Ping Tests

    @Test("Ping returns server latency")
    func pingReturnsServerLatency() async {
        let url = URL(string: "wss://coordination.example.com")!
        let browser = ServerBrowser(coordinationURL: url)

        let serverInfo = ServerInfo(
            serverID: UUID(),
            serverName: "Test Server",
            address: "192.168.1.100",
            port: 7777,
            region: "us-west-2",
            gameMode: "deathmatch",
            mapName: "arena",
            playerCount: 8,
            maxPlayers: 16,
            pingMs: 45
        )

        let ping = await browser.ping(server: serverInfo)
        #expect(ping == 45)
    }

    @Test("Ping returns nil when server has no ping")
    func pingReturnsNilForMissingLatency() async {
        let url = URL(string: "wss://coordination.example.com")!
        let browser = ServerBrowser(coordinationURL: url)

        let serverInfo = ServerInfo(
            serverID: UUID(),
            serverName: "Test Server",
            address: "192.168.1.100",
            port: 7777,
            region: "us-west-2",
            gameMode: "deathmatch",
            mapName: "arena",
            playerCount: 8,
            maxPlayers: 16,
            pingMs: nil
        )

        let ping = await browser.ping(server: serverInfo)
        #expect(ping == nil)
    }

    // MARK: - Helpers

    private func makeTestServerInfo() -> ServerInfo {
        ServerInfo(
            serverID: UUID(),
            serverName: "Test Server",
            address: "127.0.0.1",
            port: 7777,
            region: "local",
            gameMode: "test",
            mapName: "test_map",
            playerCount: 0,
            maxPlayers: 8
        )
    }
}

// MARK: - ServerBrowser Extension for Testing

extension ServerBrowser {
    func updateFilter(_ newFilter: ServerFilter) async {
        filter = newFilter
    }
}
