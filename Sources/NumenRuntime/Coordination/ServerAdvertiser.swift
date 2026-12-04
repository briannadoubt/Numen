import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import NumenNetwork
import NumenCore
import Logging

/// Manages server advertisement to the coordination service.
///
/// Handles registration, heartbeats, and graceful deregistration.
/// Automatically reconnects on connection loss with exponential backoff.
public actor ServerAdvertiser {
    /// Connection state.
    public enum State: Sendable, Equatable {
        case disconnected
        case connecting
        case connected
        case reconnecting(attempt: Int)
    }

    /// Configuration for the advertiser.
    public struct Configuration: Sendable {
        /// URL of the coordination service.
        public let coordinationURL: URL

        /// Initial server registration info.
        public let serverInfo: ServerRegistration

        /// Heartbeat interval in seconds.
        public let heartbeatIntervalSeconds: Int

        /// Maximum reconnection attempts (0 = unlimited).
        public let maxReconnectAttempts: Int

        /// Initial reconnect delay in seconds.
        public let initialReconnectDelaySeconds: Double

        /// Maximum reconnect delay in seconds.
        public let maxReconnectDelaySeconds: Double

        public init(
            coordinationURL: URL,
            serverInfo: ServerRegistration,
            heartbeatIntervalSeconds: Int = CoordinationConstants.defaultHeartbeatInterval,
            maxReconnectAttempts: Int = 0,
            initialReconnectDelaySeconds: Double = 1.0,
            maxReconnectDelaySeconds: Double = 60.0
        ) {
            self.coordinationURL = coordinationURL
            self.serverInfo = serverInfo
            self.heartbeatIntervalSeconds = heartbeatIntervalSeconds
            self.maxReconnectAttempts = maxReconnectAttempts
            self.initialReconnectDelaySeconds = initialReconnectDelaySeconds
            self.maxReconnectDelaySeconds = maxReconnectDelaySeconds
        }
    }

    /// Delegate for advertiser events.
    public protocol Delegate: AnyObject, Sendable {
        func advertiserDidConnect(_ advertiser: ServerAdvertiser) async
        func advertiserDidDisconnect(_ advertiser: ServerAdvertiser, error: Error?) async
        func advertiserDidReceiveAcknowledgment(_ advertiser: ServerAdvertiser, ack: RegistrationAcknowledgment) async
        func advertiserDidReceivePlayersAssigned(_ advertiser: ServerAdvertiser, notification: PlayersAssignedNotification) async
    }

    private let configuration: Configuration
    private let logger: Logger

    private var state: State = .disconnected
    private var currentPlayerCount: Int
    private var currentMetadata: [String: String]
    private var heartbeatTask: Task<Void, Never>?
    private var reconnectTask: Task<Void, Never>?
    private var transport: CoordinationTransport?
    private var startTime: Date?
    private weak var delegate: (any Delegate)?

    // Configurable heartbeat interval from registration ack
    private var effectiveHeartbeatInterval: Int

    public init(configuration: Configuration, delegate: (any Delegate)? = nil) {
        self.configuration = configuration
        self.currentPlayerCount = configuration.serverInfo.currentPlayers
        self.currentMetadata = configuration.serverInfo.metadata
        self.effectiveHeartbeatInterval = configuration.heartbeatIntervalSeconds
        self.delegate = delegate
        self.logger = Logger(label: "numen.server-advertiser")
    }

    /// Convenience initializer.
    public init(
        coordinationURL: URL,
        serverInfo: ServerRegistration,
        delegate: (any Delegate)? = nil
    ) {
        self.init(
            configuration: Configuration(
                coordinationURL: coordinationURL,
                serverInfo: serverInfo
            ),
            delegate: delegate
        )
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

    /// Start advertising to the coordination service.
    public func start() async throws {
        guard state == .disconnected else {
            logger.warning("ServerAdvertiser already started")
            return
        }

        startTime = Date()
        try await connect()
    }

    /// Stop advertising and disconnect.
    public func stop() async {
        heartbeatTask?.cancel()
        heartbeatTask = nil
        reconnectTask?.cancel()
        reconnectTask = nil

        if state == .connected, let transport = transport {
            // Send deregistration
            let message = ServerToCoordinationMessage.deregister
            do {
                try await transport.send(message)
                logger.info("Sent deregistration to coordination service")
            } catch {
                logger.warning("Failed to send deregistration: \(error)")
            }

            await transport.disconnect()
        }

        transport = nil
        state = .disconnected
        startTime = nil

        logger.info("ServerAdvertiser stopped")
    }

    /// Update the current player count for the next heartbeat.
    public func updatePlayerCount(_ count: Int) {
        currentPlayerCount = count
    }

    /// Update custom metadata.
    public func updateMetadata(_ metadata: [String: String]) {
        currentMetadata = metadata
    }

    /// Notify that a match has started.
    public func notifyMatchStarted(lobbyID: UUID? = nil) async {
        guard state == .connected, let transport = transport else {
            logger.warning("Cannot notify match started - not connected")
            return
        }

        let notification = MatchStartedNotification(
            serverID: configuration.serverInfo.serverID,
            lobbyID: lobbyID,
            playerCount: currentPlayerCount
        )

        let message = ServerToCoordinationMessage.matchStarted(notification)

        do {
            try await transport.send(message)
            logger.info("Sent match started notification")
        } catch {
            logger.error("Failed to send match started notification: \(error)")
        }
    }

    /// Send a lobby state update.
    public func sendLobbyUpdate(_ state: LobbyState) async {
        guard self.state == .connected, let transport = transport else {
            logger.warning("Cannot send lobby update - not connected")
            return
        }

        let message = ServerToCoordinationMessage.lobbyUpdate(state)

        do {
            try await transport.send(message)
            logger.debug("Sent lobby update")
        } catch {
            logger.error("Failed to send lobby update: \(error)")
        }
    }

    // MARK: - Private

    private func connect() async throws {
        state = .connecting
        logger.info("Connecting to coordination service at \(configuration.coordinationURL)")

        let newTransport = CoordinationTransport(url: configuration.coordinationURL)
        transport = newTransport

        do {
            try await newTransport.connect()
            try await register(transport: newTransport)

            state = .connected
            logger.info("Connected and registered with coordination service")

            await delegate?.advertiserDidConnect(self)

            startHeartbeatLoop()
            startReceiveLoop(transport: newTransport)
        } catch {
            state = .disconnected
            transport = nil
            throw error
        }
    }

    private func register(transport: CoordinationTransport) async throws {
        let message = ServerToCoordinationMessage.register(configuration.serverInfo)
        try await transport.send(message)
        logger.debug("Sent registration message")
    }

    private func startHeartbeatLoop() {
        heartbeatTask?.cancel()
        heartbeatTask = Task { [weak self] in
            guard let self = self else { return }

            while !Task.isCancelled {
                let interval = await self.effectiveHeartbeatInterval
                try? await Task.sleep(for: .seconds(interval))

                guard !Task.isCancelled else { break }
                await self.sendHeartbeat()
            }
        }
    }

    private func sendHeartbeat() async {
        guard state == .connected, let transport = transport else { return }

        let uptime: Int
        if let start = startTime {
            uptime = Int(Date().timeIntervalSince(start))
        } else {
            uptime = 0
        }

        let heartbeat = ServerHeartbeat(
            serverID: configuration.serverInfo.serverID,
            currentPlayers: currentPlayerCount,
            averageLatencyMs: nil,  // Could be calculated from session stats
            tickRate: 60,  // Could be from config
            uptimeSeconds: uptime
        )

        let message = ServerToCoordinationMessage.heartbeat(heartbeat)

        do {
            try await transport.send(message)
            logger.debug("Sent heartbeat: \(currentPlayerCount) players, uptime \(uptime)s")
        } catch {
            logger.error("Failed to send heartbeat: \(error)")
            await handleConnectionLoss(error: error)
        }
    }

    private func startReceiveLoop(transport: CoordinationTransport) {
        Task { [weak self] in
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

    private func handleMessage(_ message: CoordinationToServerMessage) async {
        switch message {
        case .registered(let ack):
            logger.info("Registration acknowledged, heartbeat interval: \(ack.heartbeatIntervalSeconds)s")
            effectiveHeartbeatInterval = ack.heartbeatIntervalSeconds
            await delegate?.advertiserDidReceiveAcknowledgment(self, ack: ack)

        case .playersAssigned(let notification):
            logger.info("Players assigned: matchID=\(notification.matchID), \(notification.expectedTokens.count) players")
            await delegate?.advertiserDidReceivePlayersAssigned(self, notification: notification)

        case .error(let error):
            logger.error("Coordination service error: \(error.code) - \(error.message)")
        }
    }

    private func handleConnectionLoss(error: Error) async {
        guard state == .connected else { return }

        logger.warning("Connection to coordination service lost: \(error)")
        state = .disconnected
        transport = nil

        await delegate?.advertiserDidDisconnect(self, error: error)

        // Start reconnection
        startReconnection()
    }

    private func startReconnection() {
        reconnectTask?.cancel()

        let initialDelay = configuration.initialReconnectDelaySeconds
        let maxDelay = configuration.maxReconnectDelaySeconds
        let maxAttempts = configuration.maxReconnectAttempts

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
                    try await self.connect()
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

// MARK: - Coordination Transport

/// WebSocket transport for coordination service communication.
actor CoordinationTransport {
    private let url: URL
    private var webSocketTask: URLSessionWebSocketTask?
    private var session: URLSession?
    private var messageStream: AsyncThrowingStream<CoordinationToServerMessage, Error>?
    private var messageContinuation: AsyncThrowingStream<CoordinationToServerMessage, Error>.Continuation?
    private var receiveTask: Task<Void, Never>?
    private var isInvalidated = false

    init(url: URL) {
        self.url = url
    }

    var messages: AsyncThrowingStream<CoordinationToServerMessage, Error> {
        get async {
            if let existing = messageStream {
                return existing
            }

            let (stream, continuation) = AsyncThrowingStream.makeStream(of: CoordinationToServerMessage.self)
            messageStream = stream
            messageContinuation = continuation
            return stream
        }
    }

    func connect() async throws {
        // Create a fresh session for each connection to ensure proper cleanup
        let newSession = URLSession(configuration: .default)
        session = newSession
        isInvalidated = false

        let task = newSession.webSocketTask(with: url)
        webSocketTask = task
        task.resume()

        // Start receive loop with structured cancellation
        receiveTask = Task { [weak self] in
            await self?.receiveLoop()
        }
    }

    func disconnect() async {
        // Cancel receive task first to stop processing
        receiveTask?.cancel()
        receiveTask = nil

        // Cancel WebSocket task
        webSocketTask?.cancel(with: .goingAway, reason: nil)
        webSocketTask = nil

        // Finish continuation to release any waiting consumers
        messageContinuation?.finish()
        messageContinuation = nil
        messageStream = nil

        // Invalidate session to release resources - must be called to prevent leaks
        if let session = session, !isInvalidated {
            session.invalidateAndCancel()
            isInvalidated = true
        }
        session = nil
    }

    func send(_ message: ServerToCoordinationMessage) async throws {
        guard let task = webSocketTask else {
            throw CoordinationTransportError.notConnected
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
                        CoordinationEnvelope<CoordinationToServerMessage>.self,
                        from: data
                    )
                    messageContinuation?.yield(envelope.message)

                case .string(let text):
                    guard let data = text.data(using: .utf8) else { continue }
                    let envelope = try JSONDecoder().decode(
                        CoordinationEnvelope<CoordinationToServerMessage>.self,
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

enum CoordinationTransportError: Error {
    case notConnected
    case encodingFailed
    case decodingFailed
}
