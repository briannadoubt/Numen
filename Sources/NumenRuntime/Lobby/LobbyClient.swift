import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import NumenNetwork
import NumenCore
import Logging

/// Client-side lobby management for joining and participating in lobbies.
///
/// Handles communication with the coordination service, state synchronization,
/// and provides streams of lobby updates for UI binding.
public actor LobbyClient {

    // MARK: - Types

    /// Connection state.
    public enum State: Sendable, Equatable {
        case disconnected
        case connecting
        case connected
        case inLobby(UUID)
    }

    /// Events emitted by the lobby client.
    public enum Event: Sendable {
        case playerJoined(LobbyPlayer)
        case playerLeft(UUID)
        case playerReadyChanged(UUID, Bool)
        case settingsChanged(LobbySettings)
        case countdownStarted(seconds: Int)
        case countdownTick(seconds: Int)
        case countdownCanceled
        case matchStarting(MatchInfo)
        case kicked
        case error(CoordinationError)
    }

    /// Delegate for lobby client events.
    public protocol Delegate: AnyObject, Sendable {
        func lobbyClient(_ client: LobbyClient, didConnect lobbyID: UUID) async
        func lobbyClient(_ client: LobbyClient, didDisconnect error: Error?) async
        func lobbyClient(_ client: LobbyClient, didReceiveState state: LobbyState) async
        func lobbyClient(_ client: LobbyClient, didReceiveEvent event: Event) async
        func lobbyClient(_ client: LobbyClient, matchStarting info: MatchInfo) async
    }

    // MARK: - Properties

    private let coordinationURL: URL
    private let playerID: UUID
    private let displayName: String
    private let logger: Logger

    private var connectionState: State = .disconnected
    private var transport: LobbyTransport?
    private var receiveTask: Task<Void, Never>?

    private var _currentState: LobbyState?
    private var stateUpdatesContinuation: AsyncStream<LobbyState>.Continuation?
    private var eventsContinuation: AsyncStream<Event>.Continuation?

    private weak var delegate: (any Delegate)?

    /// Current connection state.
    public var state: State {
        connectionState
    }

    /// Whether currently connected.
    public var isConnected: Bool {
        if case .connected = connectionState { return true }
        if case .inLobby = connectionState { return true }
        return false
    }

    /// Whether currently in a lobby.
    public var isInLobby: Bool {
        if case .inLobby = connectionState { return true }
        return false
    }

    /// Current lobby state (nil if not in lobby).
    public var currentLobbyState: LobbyState? {
        _currentState
    }

    /// Stream of lobby state updates.
    public var stateUpdates: AsyncStream<LobbyState> {
        AsyncStream { continuation in
            self.stateUpdatesContinuation = continuation
            // Emit current state if available
            if let state = _currentState {
                continuation.yield(state)
            }
        }
    }

    /// Stream of lobby events.
    public var events: AsyncStream<Event> {
        AsyncStream { continuation in
            self.eventsContinuation = continuation
        }
    }

    // MARK: - Initialization

    public init(
        coordinationURL: URL,
        playerID: UUID,
        displayName: String,
        delegate: (any Delegate)? = nil
    ) {
        self.coordinationURL = coordinationURL
        self.playerID = playerID
        self.displayName = displayName
        self.delegate = delegate
        self.logger = Logger(label: "numen.lobby-client")
    }

    // MARK: - Connection

    /// Connect to the coordination service.
    public func connect() async throws {
        guard connectionState == .disconnected else {
            logger.warning("Already connected or connecting")
            return
        }

        connectionState = .connecting
        logger.info("Connecting to coordination service at \(coordinationURL)")

        let newTransport = LobbyTransport(url: coordinationURL)
        transport = newTransport

        do {
            try await newTransport.connect()
            connectionState = .connected
            logger.info("Connected to coordination service")

            startReceiveLoop(transport: newTransport)
        } catch {
            connectionState = .disconnected
            transport = nil
            throw error
        }
    }

    /// Disconnect from the coordination service.
    public func disconnect() async {
        receiveTask?.cancel()
        receiveTask = nil

        if let transport = transport {
            await transport.disconnect()
        }

        transport = nil
        connectionState = .disconnected
        _currentState = nil

        stateUpdatesContinuation?.finish()
        stateUpdatesContinuation = nil
        eventsContinuation?.finish()
        eventsContinuation = nil

        logger.info("Disconnected from coordination service")
    }

    // MARK: - Lobby Operations

    /// Create a new lobby (become host).
    @discardableResult
    public func createLobby(
        name: String,
        settings: MutableLobbySettings
    ) async throws -> LobbyState {
        guard isConnected else {
            throw LobbyClientError.notConnected
        }

        let request = CreateLobbyRequest(
            lobbyName: name,
            gameMode: settings.gameMode,
            mapName: settings.mapName,
            maxPlayers: settings.maxPlayers,
            password: settings.hasPassword ? "" : nil,  // Actual password would be passed
            isPublic: settings.isPublic,
            preferredRegion: nil
        )

        let message = ClientToCoordinationMessage.createLobby(request)
        try await transport?.send(message)

        logger.info("Sent create lobby request: \(name)")

        // Wait for lobbyCreated or error response
        // In a real implementation, we'd use a response handler
        // For now, return a placeholder that will be updated by the receive loop
        return try await waitForLobbyState()
    }

    /// Join an existing lobby.
    @discardableResult
    public func joinLobby(id: UUID, password: String? = nil) async throws -> LobbyState {
        guard isConnected else {
            throw LobbyClientError.notConnected
        }

        let request = JoinLobbyRequest(lobbyID: id, password: password)
        let message = ClientToCoordinationMessage.joinLobby(request)
        try await transport?.send(message)

        logger.info("Sent join lobby request: \(id)")

        return try await waitForLobbyState()
    }

    /// Leave the current lobby.
    public func leaveLobby() async {
        guard case .inLobby = connectionState else {
            return
        }

        let message = ClientToCoordinationMessage.leaveLobby
        try? await transport?.send(message)

        connectionState = .connected
        _currentState = nil

        logger.info("Left lobby")
    }

    /// Set ready state.
    public func setReady(_ ready: Bool) async throws {
        guard case .inLobby = connectionState else {
            throw LobbyClientError.notInLobby
        }

        let message = ClientToCoordinationMessage.setReady(ready)
        try await transport?.send(message)

        logger.debug("Sent ready state: \(ready)")
    }

    /// Send chat message.
    public func sendChat(_ text: String) async throws {
        guard case .inLobby = connectionState else {
            throw LobbyClientError.notInLobby
        }

        let message = ClientToCoordinationMessage.lobbyChat(text)
        try await transport?.send(message)
    }

    /// Start match (host only).
    public func startMatch() async throws {
        guard case .inLobby = connectionState else {
            throw LobbyClientError.notInLobby
        }

        let message = ClientToCoordinationMessage.startMatch
        try await transport?.send(message)

        logger.info("Sent start match request")
    }

    // MARK: - Private

    private func startReceiveLoop(transport: LobbyTransport) {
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
        case .lobbyCreated(let response):
            logger.info("Lobby created: \(response.lobbyID)")
            connectionState = .inLobby(response.lobbyID)
            await delegate?.lobbyClient(self, didConnect: response.lobbyID)

        case .lobbyJoined(let state):
            logger.info("Joined lobby: \(state.lobbyID)")
            connectionState = .inLobby(state.lobbyID)
            _currentState = state
            stateUpdatesContinuation?.yield(state)
            await delegate?.lobbyClient(self, didConnect: state.lobbyID)
            await delegate?.lobbyClient(self, didReceiveState: state)

        case .lobbyLeft:
            logger.info("Left lobby")
            connectionState = .connected
            _currentState = nil

        case .lobbyState(let state):
            handleStateUpdate(state)
            await delegate?.lobbyClient(self, didReceiveState: state)

        case .matchReady(let matchInfo):
            let event = Event.matchStarting(matchInfo)
            eventsContinuation?.yield(event)
            await delegate?.lobbyClient(self, didReceiveEvent: event)
            await delegate?.lobbyClient(self, matchStarting: matchInfo)

        case .error(let error):
            logger.error("Coordination error: \(error.code) - \(error.message)")
            let event = Event.error(error)
            eventsContinuation?.yield(event)
            await delegate?.lobbyClient(self, didReceiveEvent: event)

        case .serverList, .serverAdded, .serverRemoved, .serverUpdated,
             .queueStatus, .matchFound, .pong:
            // Not handled by lobby client
            break
        }
    }

    private func handleStateUpdate(_ newState: LobbyState) {
        let oldState = _currentState
        _currentState = newState
        stateUpdatesContinuation?.yield(newState)

        // Generate events for changes
        if let old = oldState {
            generateEvents(from: old, to: newState)
        }
    }

    private func generateEvents(from oldState: LobbyState, to newState: LobbyState) {
        // Check for new players
        let oldPlayerIDs = Set(oldState.players.map(\.playerID))
        let newPlayerIDs = Set(newState.players.map(\.playerID))

        for player in newState.players {
            if !oldPlayerIDs.contains(player.playerID) {
                let event = Event.playerJoined(player)
                eventsContinuation?.yield(event)
                Task { await delegate?.lobbyClient(self, didReceiveEvent: event) }
            }
        }

        // Check for removed players
        for playerID in oldPlayerIDs.subtracting(newPlayerIDs) {
            let event = Event.playerLeft(playerID)
            eventsContinuation?.yield(event)
            Task { await delegate?.lobbyClient(self, didReceiveEvent: event) }
        }

        // Check for ready state changes
        for newPlayer in newState.players {
            if let oldPlayer = oldState.players.first(where: { $0.playerID == newPlayer.playerID }) {
                if oldPlayer.isReady != newPlayer.isReady {
                    let event = Event.playerReadyChanged(newPlayer.playerID, newPlayer.isReady)
                    eventsContinuation?.yield(event)
                    Task { await delegate?.lobbyClient(self, didReceiveEvent: event) }
                }
            }
        }

        // Check for countdown changes
        if oldState.status != .countdown && newState.status == .countdown {
            if let seconds = newState.countdownSeconds {
                let event = Event.countdownStarted(seconds: seconds)
                eventsContinuation?.yield(event)
                Task { await delegate?.lobbyClient(self, didReceiveEvent: event) }
            }
        } else if oldState.status == .countdown && newState.status == .waiting {
            let event = Event.countdownCanceled
            eventsContinuation?.yield(event)
            Task { await delegate?.lobbyClient(self, didReceiveEvent: event) }
        } else if oldState.status == .countdown && newState.status == .countdown {
            if let newSeconds = newState.countdownSeconds,
               let oldSeconds = oldState.countdownSeconds,
               newSeconds != oldSeconds {
                let event = Event.countdownTick(seconds: newSeconds)
                eventsContinuation?.yield(event)
                Task { await delegate?.lobbyClient(self, didReceiveEvent: event) }
            }
        }
    }

    private func handleConnectionLoss(error: Error) async {
        logger.warning("Connection lost: \(error)")
        connectionState = .disconnected
        transport = nil
        _currentState = nil

        await delegate?.lobbyClient(self, didDisconnect: error)
    }

    private func waitForLobbyState() async throws -> LobbyState {
        // Simple polling for initial state
        // In production, use proper async/await continuation
        for _ in 0..<50 {  // 5 second timeout
            try await Task.sleep(for: .milliseconds(100))
            if let state = _currentState {
                return state
            }
        }
        throw LobbyClientError.timeout
    }
}

// MARK: - Errors

/// Errors from the lobby client.
public enum LobbyClientError: Error, Sendable {
    case notConnected
    case notInLobby
    case timeout
    case lobbyFull
    case invalidPassword
    case lobbyNotFound
}

// MARK: - Transport

/// WebSocket transport for lobby communication.
actor LobbyTransport {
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
            throw LobbyClientError.notConnected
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
