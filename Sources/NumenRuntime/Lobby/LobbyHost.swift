import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import NumenNetwork
import NumenCore
import Logging

/// Server-side lobby host that manages lobby state and broadcasts to participants.
///
/// Integrates with `LobbyStateMachine` for state management and handles
/// communication with the coordination service.
public actor LobbyHost {

    // MARK: - Types

    /// Delegate for lobby host events.
    public protocol Delegate: AnyObject, Sendable {
        func lobbyHost(_ host: LobbyHost, stateDidChange state: LobbyState) async
        func lobbyHost(_ host: LobbyHost, matchStarted matchInfo: MatchInfo) async
        func lobbyHost(_ host: LobbyHost, playerJoined player: LobbyPlayer) async
        func lobbyHost(_ host: LobbyHost, playerLeft playerID: UUID) async
    }

    /// Configuration for the lobby host.
    public struct Configuration: Sendable {
        /// Coordination service URL.
        public let coordinationURL: URL

        /// Server address for match connections.
        public let serverAddress: String

        /// Server port for match connections.
        public let serverPort: UInt16

        public init(
            coordinationURL: URL,
            serverAddress: String,
            serverPort: UInt16
        ) {
            self.coordinationURL = coordinationURL
            self.serverAddress = serverAddress
            self.serverPort = serverPort
        }
    }

    // MARK: - Properties

    private let configuration: Configuration
    private let stateMachine: LobbyStateMachine
    private let logger: Logger

    private var transport: HostLobbyTransport?
    private var receiveTask: Task<Void, Never>?
    private var countdownTask: Task<Void, Never>?

    private weak var delegate: (any Delegate)?

    /// Current lobby state.
    public var state: LobbyState {
        get async {
            await stateMachine.state
        }
    }

    /// Lobby ID.
    public nonisolated let lobbyID: UUID

    /// Whether the lobby is active.
    public private(set) var isActive: Bool = false

    // MARK: - Initialization

    public init(
        configuration: Configuration,
        lobbyID: UUID,
        lobbyName: String,
        hostPlayerID: UUID,
        hostDisplayName: String,
        settings: MutableLobbySettings = MutableLobbySettings(),
        delegate: (any Delegate)? = nil
    ) {
        self.configuration = configuration
        self.lobbyID = lobbyID
        self.delegate = delegate
        self.logger = Logger(label: "numen.lobby-host.\(lobbyID.uuidString.prefix(8))")

        self.stateMachine = LobbyStateMachine(
            lobbyID: lobbyID,
            lobbyName: lobbyName,
            hostPlayerID: hostPlayerID,
            hostDisplayName: hostDisplayName,
            settings: settings
        )
    }

    // MARK: - Lifecycle

    /// Start the lobby host and connect to coordination service.
    public func start() async throws {
        guard !isActive else {
            logger.warning("Lobby host already active")
            return
        }

        logger.info("Starting lobby host")

        let newTransport = HostLobbyTransport(url: configuration.coordinationURL)
        transport = newTransport

        try await newTransport.connect()
        isActive = true

        startReceiveLoop(transport: newTransport)

        // Broadcast initial state
        await broadcastState()
    }

    /// Stop the lobby host.
    public func stop() async {
        guard isActive else { return }

        countdownTask?.cancel()
        countdownTask = nil
        receiveTask?.cancel()
        receiveTask = nil

        if let transport = transport {
            await transport.disconnect()
        }

        transport = nil
        isActive = false

        logger.info("Lobby host stopped")
    }

    // MARK: - Player Management

    /// Handle a player joining the lobby.
    public func playerJoined(playerID: UUID, displayName: String) async throws {
        let state = try await stateMachine.apply(
            .playerJoin(playerID, displayName: displayName),
            by: playerID
        )

        if let player = state.players.first(where: { $0.playerID == playerID }) {
            await delegate?.lobbyHost(self, playerJoined: player)
        }

        await broadcastState()
    }

    /// Handle a player leaving the lobby.
    public func playerLeft(playerID: UUID) async throws {
        _ = try await stateMachine.apply(.playerLeave(playerID), by: playerID)

        await delegate?.lobbyHost(self, playerLeft: playerID)
        await broadcastState()
    }

    /// Handle a player setting ready state.
    public func playerSetReady(playerID: UUID, ready: Bool) async throws {
        _ = try await stateMachine.apply(.playerReady(playerID, ready), by: playerID)
        await broadcastState()
    }

    // MARK: - Host Actions

    /// Update lobby settings (host only).
    public func updateSettings(_ settings: MutableLobbySettings, by hostID: UUID) async throws {
        _ = try await stateMachine.apply(.updateSettings(settings), by: hostID)
        await broadcastState()
    }

    /// Start countdown to match.
    public func startCountdown(by hostID: UUID) async throws {
        _ = try await stateMachine.apply(.startCountdown, by: hostID)
        await broadcastState()

        // Start countdown timer
        startCountdownTimer()
    }

    /// Cancel countdown.
    public func cancelCountdown(by hostID: UUID) async throws {
        _ = try await stateMachine.apply(.cancelCountdown, by: hostID)
        countdownTask?.cancel()
        await broadcastState()
    }

    /// Force start match immediately.
    public func forceStart(by hostID: UUID) async throws {
        _ = try await stateMachine.apply(.forceStart, by: hostID)
        countdownTask?.cancel()
        await broadcastState()
        await startMatch()
    }

    /// Kick a player from the lobby.
    public func kickPlayer(playerID: UUID, by hostID: UUID) async throws {
        _ = try await stateMachine.apply(.kickPlayer(playerID), by: hostID)
        await delegate?.lobbyHost(self, playerLeft: playerID)
        await broadcastState()
    }

    // MARK: - Private

    private func startReceiveLoop(transport: HostLobbyTransport) {
        receiveTask = Task { [weak self] in
            do {
                let messageStream = await transport.messages
                for try await message in messageStream {
                    guard let self = self else { break }
                    await self.handleMessage(message)
                }
            } catch {
                guard let self = self else { return }
                self.logger.error("Transport error: \(error)")
            }
        }
    }

    private func handleMessage(_ message: ClientToCoordinationMessage) async {
        // In a real implementation, messages would come tagged with player ID
        // For now, this shows the structure
        switch message {
        case .setReady(let ready):
            // Would need player ID from message context
            logger.debug("Received set ready: \(ready)")

        case .startMatch:
            logger.debug("Received start match request")

        case .leaveLobby:
            logger.debug("Received leave lobby request")

        default:
            break
        }
    }

    private func startCountdownTimer() {
        countdownTask?.cancel()
        countdownTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { break }

                guard let self = self else { break }
                let state = await self.stateMachine.tick()

                await self.broadcastState()

                if state.status == .starting {
                    await self.startMatch()
                    break
                }
            }
        }
    }

    private func startMatch() async {
        logger.info("Match starting")

        let matchInfo = MatchInfo(
            serverAddress: configuration.serverAddress,
            serverPort: configuration.serverPort,
            authToken: UUID().uuidString,  // Generate real token
            expectedPlayers: await stateMachine.playerCount
        )

        // Transition to in-game
        await stateMachine.transitionToInGame()

        await delegate?.lobbyHost(self, matchStarted: matchInfo)
        await delegate?.lobbyHost(self, stateDidChange: await stateMachine.state)

        // Notify coordination service
        try? await broadcastMatchReady(matchInfo)
    }

    private func broadcastState() async {
        let state = await stateMachine.state

        // Send to coordination service for relay to clients
        if let transport = transport {
            let message = ServerToCoordinationMessage.lobbyUpdate(state)
            try? await transport.send(message)
        }

        await delegate?.lobbyHost(self, stateDidChange: state)
    }

    private func broadcastMatchReady(_ matchInfo: MatchInfo) async throws {
        // In a real implementation, notify coordination service
        // which would then notify all lobby participants
        logger.info("Broadcasting match ready: \(matchInfo.serverAddress):\(matchInfo.serverPort)")
    }
}

// MARK: - Host Transport

/// WebSocket transport for lobby host communication with coordination service.
actor HostLobbyTransport {
    private let url: URL
    private var webSocketTask: URLSessionWebSocketTask?
    private let session: URLSession
    private var messageStream: AsyncThrowingStream<ClientToCoordinationMessage, Error>?
    private var messageContinuation: AsyncThrowingStream<ClientToCoordinationMessage, Error>.Continuation?

    init(url: URL) {
        self.url = url
        self.session = URLSession(configuration: .default)
    }

    var messages: AsyncThrowingStream<ClientToCoordinationMessage, Error> {
        get async {
            if let existing = messageStream {
                return existing
            }

            let (stream, continuation) = AsyncThrowingStream.makeStream(of: ClientToCoordinationMessage.self)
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

    func send(_ message: ServerToCoordinationMessage) async throws {
        guard let task = webSocketTask else {
            throw LobbyHostError.notConnected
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
                        CoordinationEnvelope<ClientToCoordinationMessage>.self,
                        from: data
                    )
                    messageContinuation?.yield(envelope.message)

                case .string(let text):
                    guard let data = text.data(using: .utf8) else { continue }
                    let envelope = try JSONDecoder().decode(
                        CoordinationEnvelope<ClientToCoordinationMessage>.self,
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

// MARK: - Errors

/// Errors from the lobby host.
public enum LobbyHostError: Error, Sendable {
    case notConnected
    case notActive
    case invalidState
}
