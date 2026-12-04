import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import NumenNetwork
import NumenCore
import Logging

/// Client-side server browser for discovering and joining game servers.
///
/// Connects to the coordination service to query available servers,
/// receive real-time updates, and measure latency.
public actor ServerBrowser {
    /// Connection state.
    public enum State: Sendable, Equatable {
        case disconnected
        case connecting
        case connected
        case reconnecting(attempt: Int)
    }

    /// Events emitted by the browser.
    public enum Event: Sendable {
        case connected
        case disconnected(Error?)
        case serversUpdated([ServerInfo])
        case serverAdded(ServerInfo)
        case serverRemoved(UUID)
        case serverUpdated(ServerInfo)
        case error(CoordinationError)
    }

    /// Delegate for browser events.
    public protocol Delegate: AnyObject, Sendable {
        func browserDidConnect(_ browser: ServerBrowser) async
        func browserDidDisconnect(_ browser: ServerBrowser, error: Error?) async
        func browser(_ browser: ServerBrowser, didReceiveServers servers: [ServerInfo]) async
        func browser(_ browser: ServerBrowser, didReceiveError error: CoordinationError) async
    }

    private let coordinationURL: URL
    private let logger: Logger

    private var state: State = .disconnected
    private var _servers: [ServerInfo] = []
    private var transport: ClientCoordinationTransport?
    private var receiveTask: Task<Void, Never>?
    private var updatesContinuation: AsyncStream<[ServerInfo]>.Continuation?
    private weak var delegate: (any Delegate)?

    // Reconnection settings
    private var maxReconnectAttempts: Int
    private var initialReconnectDelay: Double
    private var maxReconnectDelay: Double
    private var reconnectTask: Task<Void, Never>?

    /// Filter settings for server queries.
    public var filter: ServerFilter = ServerFilter()

    public init(
        coordinationURL: URL,
        delegate: (any Delegate)? = nil,
        maxReconnectAttempts: Int = 0,
        initialReconnectDelay: Double = 1.0,
        maxReconnectDelay: Double = 60.0
    ) {
        self.coordinationURL = coordinationURL
        self.delegate = delegate
        self.maxReconnectAttempts = maxReconnectAttempts
        self.initialReconnectDelay = initialReconnectDelay
        self.maxReconnectDelay = maxReconnectDelay
        self.logger = Logger(label: "numen.server-browser")
    }

    // MARK: - Public Interface

    /// Current connection state.
    public var connectionState: State {
        state
    }

    /// Whether currently connected to coordination service.
    public var isConnected: Bool {
        state == .connected
    }

    /// Current list of discovered servers.
    public var servers: [ServerInfo] {
        _servers
    }

    /// Stream of server list updates.
    public var updates: AsyncStream<[ServerInfo]> {
        AsyncStream { continuation in
            self.updatesContinuation = continuation
            // Emit current state immediately
            continuation.yield(_servers)
        }
    }

    /// Connect to the coordination service and start receiving updates.
    public func connect() async throws {
        guard state == .disconnected else {
            logger.warning("ServerBrowser already connected or connecting")
            return
        }

        try await performConnect()
    }

    /// Disconnect from the coordination service.
    public func disconnect() async {
        reconnectTask?.cancel()
        reconnectTask = nil
        receiveTask?.cancel()
        receiveTask = nil

        if let transport = transport {
            await transport.disconnect()
        }

        transport = nil
        state = .disconnected
        _servers = []
        updatesContinuation?.finish()
        updatesContinuation = nil

        logger.info("ServerBrowser disconnected")
    }

    /// Request a refresh of the server list.
    public func refresh() async throws {
        guard state == .connected, let transport = transport else {
            throw ServerBrowserError.notConnected
        }

        let request = ListServersRequest(
            regionFilter: filter.region,
            gameModeFilter: filter.gameMode,
            hideFullServers: filter.hideFullServers,
            hideEmptyServers: filter.hideEmptyServers,
            limit: 100
        )

        let message = ClientToCoordinationMessage.listServers(request)
        try await transport.send(message)

        logger.debug("Sent server list request")
    }

    /// Ping a specific server to measure latency.
    ///
    /// Returns latency in milliseconds, or nil if ping failed.
    public func ping(server: ServerInfo) async -> Int? {
        // For now, return the ping from coordination service
        // Direct pinging would require UDP support
        return server.pingMs
    }

    /// Request to join a specific server.
    ///
    /// This notifies the coordination service; actual connection
    /// should be established separately using the server address.
    public func requestJoin(server: ServerInfo) async throws -> ServerInfo {
        guard state == .connected, let _ = transport else {
            throw ServerBrowserError.notConnected
        }

        // Could send a join request to coordination service for tracking
        // For now, just return the server info for direct connection
        logger.info("Requesting to join server: \(server.serverName) at \(server.address):\(server.port)")

        return server
    }

    // MARK: - Private

    private func performConnect() async throws {
        state = .connecting
        logger.info("Connecting to coordination service at \(coordinationURL)")

        let newTransport = ClientCoordinationTransport(url: coordinationURL)
        transport = newTransport

        do {
            try await newTransport.connect()
            state = .connected
            logger.info("Connected to coordination service")

            await delegate?.browserDidConnect(self)

            startReceiveLoop(transport: newTransport)

            // Request initial server list
            try await refresh()
        } catch {
            state = .disconnected
            transport = nil
            throw error
        }
    }

    private func startReceiveLoop(transport: ClientCoordinationTransport) {
        receiveTask?.cancel()
        receiveTask = Task { [weak self] in
            do {
                let messageStream = await transport.messages
                for try await message in messageStream {
                    guard let self = self else { break }
                    await self.handleMessage(message)
                }
            } catch {
                guard let self = self else { return }
                await self.handleConnectionLoss(error: error)
            }
        }
    }

    private func handleMessage(_ message: CoordinationToClientMessage) async {
        switch message {
        case .serverList(let response):
            logger.info("Received server list: \(response.servers.count) servers")
            _servers = response.servers
            updatesContinuation?.yield(_servers)
            await delegate?.browser(self, didReceiveServers: _servers)

        case .serverAdded(let server):
            logger.debug("Server added: \(server.serverName)")
            if !_servers.contains(where: { $0.serverID == server.serverID }) {
                _servers.append(server)
                updatesContinuation?.yield(_servers)
                await delegate?.browser(self, didReceiveServers: _servers)
            }

        case .serverRemoved(let serverID):
            logger.debug("Server removed: \(serverID)")
            _servers.removeAll { $0.serverID == serverID }
            updatesContinuation?.yield(_servers)
            await delegate?.browser(self, didReceiveServers: _servers)

        case .serverUpdated(let server):
            logger.debug("Server updated: \(server.serverName)")
            if let index = _servers.firstIndex(where: { $0.serverID == server.serverID }) {
                _servers[index] = server
                updatesContinuation?.yield(_servers)
                await delegate?.browser(self, didReceiveServers: _servers)
            }

        case .lobbyState, .lobbyJoined, .lobbyLeft, .lobbyCreated, .matchReady, .queueStatus, .matchFound, .pong:
            // Not handled by browser
            break

        case .error(let error):
            logger.error("Coordination error: \(error.code) - \(error.message)")
            await delegate?.browser(self, didReceiveError: error)
        }
    }

    private func handleConnectionLoss(error: Error) async {
        guard state == .connected else { return }

        logger.warning("Connection lost: \(error)")
        state = .disconnected
        transport = nil

        await delegate?.browserDidDisconnect(self, error: error)

        // Start reconnection
        startReconnection()
    }

    private func startReconnection() {
        reconnectTask?.cancel()

        let initialDelay = initialReconnectDelay
        let maxDelay = maxReconnectDelay
        let maxAttempts = maxReconnectAttempts

        reconnectTask = Task { [weak self] in
            guard let self = self else { return }

            var attempt = 1
            var delay = initialDelay

            while !Task.isCancelled {
                if maxAttempts > 0 && attempt > maxAttempts {
                    self.logger.error("Max reconnection attempts (\(maxAttempts)) reached")
                    break
                }

                await self.setState(.reconnecting(attempt: attempt))
                self.logger.info("Reconnection attempt \(attempt), waiting \(delay)s")

                try? await Task.sleep(for: .seconds(delay))
                guard !Task.isCancelled else { break }

                do {
                    try await self.performConnect()
                    self.logger.info("Reconnection successful")
                    return
                } catch {
                    self.logger.warning("Reconnection attempt \(attempt) failed: \(error)")
                    attempt += 1
                    delay = min(delay * 2, maxDelay)
                }
            }

            await self.setState(.disconnected)
        }
    }

    private func setState(_ newState: State) {
        state = newState
    }
}

// MARK: - Supporting Types

/// Filter settings for server queries.
public struct ServerFilter: Sendable, Equatable {
    /// Filter by region (e.g., "us-west-2").
    public var region: String?

    /// Filter by game mode (e.g., "deathmatch").
    public var gameMode: String?

    /// Hide servers that are full.
    public var hideFullServers: Bool

    /// Hide servers with no players.
    public var hideEmptyServers: Bool

    /// Maximum ping in milliseconds.
    public var maxPing: Int?

    public init(
        region: String? = nil,
        gameMode: String? = nil,
        hideFullServers: Bool = false,
        hideEmptyServers: Bool = false,
        maxPing: Int? = nil
    ) {
        self.region = region
        self.gameMode = gameMode
        self.hideFullServers = hideFullServers
        self.hideEmptyServers = hideEmptyServers
        self.maxPing = maxPing
    }
}

/// Errors from the server browser.
public enum ServerBrowserError: Error, Sendable {
    case notConnected
    case connectionFailed(Error)
    case serverNotFound
    case joinFailed(String)
}

// MARK: - Client Coordination Transport

/// WebSocket transport for client coordination service communication.
actor ClientCoordinationTransport {
    private let url: URL
    private var webSocketTask: URLSessionWebSocketTask?
    private let session: URLSession
    private var messageStream: AsyncThrowingStream<CoordinationToClientMessage, Error>?
    private var messageContinuation: AsyncThrowingStream<CoordinationToClientMessage, Error>.Continuation?

    init(url: URL) {
        self.url = url
        self.session = URLSession(configuration: .default)
    }

    var messages: AsyncThrowingStream<CoordinationToClientMessage, Error> {
        get async {
            if let existing = messageStream {
                return existing
            }

            let (stream, continuation) = AsyncThrowingStream.makeStream(of: CoordinationToClientMessage.self)
            messageStream = stream
            messageContinuation = continuation
            return stream
        }
    }

    func connect() async throws {
        let task = session.webSocketTask(with: url)
        webSocketTask = task
        task.resume()

        // Start receive loop
        Task {
            await receiveLoop()
        }
    }

    func disconnect() async {
        webSocketTask?.cancel(with: .goingAway, reason: nil)
        webSocketTask = nil
        messageContinuation?.finish()
    }

    func send(_ message: ClientToCoordinationMessage) async throws {
        guard let task = webSocketTask else {
            throw ServerBrowserError.notConnected
        }

        let envelope = CoordinationEnvelope(message: message)
        let data = try JSONEncoder().encode(envelope)
        try await task.send(.data(data))
    }

    private func receiveLoop() async {
        guard let task = webSocketTask else { return }

        do {
            while true {
                let message = try await task.receive()

                switch message {
                case .data(let data):
                    let envelope = try JSONDecoder().decode(
                        CoordinationEnvelope<CoordinationToClientMessage>.self,
                        from: data
                    )
                    messageContinuation?.yield(envelope.message)

                case .string(let text):
                    guard let data = text.data(using: .utf8) else { continue }
                    let envelope = try JSONDecoder().decode(
                        CoordinationEnvelope<CoordinationToClientMessage>.self,
                        from: data
                    )
                    messageContinuation?.yield(envelope.message)

                @unknown default:
                    continue
                }
            }
        } catch {
            messageContinuation?.finish(throwing: error)
        }
    }
}
