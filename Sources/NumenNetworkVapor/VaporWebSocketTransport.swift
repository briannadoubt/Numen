import Foundation
import Vapor
import NIOCore
import NIOPosix
import NumenNetwork
import NumenCore

/// Vapor-backed WebSocket transport that conforms to `NetworkTransport`.
/// Designed for headless/server deployments; mobile clients can link other transports.
public actor VaporWebSocketTransport: NetworkTransport {
    public enum Mode: Sendable, Equatable {
        case client(url: URL)
        case server(host: String, port: Int, path: String = "/")
    }

    public let configuration: NetworkTransportConfiguration
    public let mode: Mode
    public let security: VaporWebSocketSecurity

    private var eventHandler: NetworkTransportEventHandler?
    private var state: NetworkConnectionState = .idle
    private let io: IO

    // Vapor runtime state
    private var application: Application?
    private var running: ServerHandle?
    private var webSocket: WebSocketConnection?
    private var eventLoopGroup: EventLoopGroup?
    private var hasShutDownApplication = false

    // Simple backpressure control
    private let sendSemaphore = AsyncSemaphore(value: 32)

    public init(configuration: NetworkTransportConfiguration, mode: Mode, security: VaporWebSocketSecurity = VaporWebSocketSecurity(), io: IO = .live) {
        self.configuration = configuration
        self.mode = mode
        self.security = security
        self.io = io
    }

    public func currentState() async -> NetworkConnectionState { state }

    public func setEventHandler(_ handler: @escaping NetworkTransportEventHandler) async {
        eventHandler = handler
    }

    public func connect() async {
        switch state {
        case .idle, .disconnected:
            break
        default:
            return
        }

        await transition(to: .connecting)

        switch mode {
        case let .client(url):
            await connectClient(to: url)
        case let .server(host, port, path):
            await startServer(host: host, port: port, path: path)
        }
    }

    public func disconnect(reason: NetworkTransportError? = nil) async {
        switch state {
        case .disconnected where reason == nil:
            return
        default:
        await transition(to: .disconnecting(reason: reason))
        }

        if let ws = webSocket {
            try? await ws.close()
        }
        webSocket = nil

        if let running {
            try? await running.stop()
        }
        running = nil

        if let app = application, hasShutDownApplication == false {
            hasShutDownApplication = true
            if app.didShutdown == false {
                try? await app.asyncShutdown()
            }
        }
        application = nil

        if let group = eventLoopGroup {
            try? await shutdown(group)
        }
        eventLoopGroup = nil

        await transition(to: .disconnected(reason: reason))
    }

    public func send(_ packet: NetworkPacket) async throws {
        guard state.isConnected, let ws = webSocket else {
            throw NetworkTransportError.notConnected
        }
        guard await ws.isClosed == false else {
            throw NetworkTransportError.notConnected
        }

        await sendSemaphore.wait()
        // Signal must be awaited before returning to maintain backpressure guarantees.
        // Using do/catch instead of defer with fire-and-forget Task.
        do {
            try await ws.send(packet.payload)
            await sendSemaphore.signal()
        } catch {
            await sendSemaphore.signal()
            throw NetworkTransportError.recoverable(description: "send failed: \(error)")
        }
    }

    // MARK: - Private helpers

    private func connectClient(to url: URL) async {
        if security.tls.requiresTLS && url.scheme?.lowercased() != "wss" {
            await transition(to: .disconnected(reason: .tlsFailure(description: "TLS required but URL is not wss")))
            return
        }
        let group = MultiThreadedEventLoopGroup(numberOfThreads: 1)
        do {
            try await io.connectClient(
                url,
                group.next(),
                security,
                { [weak self] ws in
                    Task { [weak self] in await self?.installWebSocket(ws, remoteLabel: url.host ?? "remote", request: nil) }
                }
            )
            eventLoopGroup = group
        } catch {
            try? await shutdown(group)
            if let transportError = error as? NetworkTransportError {
                await transition(to: .disconnected(reason: transportError))
            } else if isTLSError(error) {
                await transition(to: .disconnected(reason: .tlsFailure(description: "TLS handshake failed: \(error)")))
            } else {
                await transition(to: .disconnected(reason: .peerUnavailable))
            }
        }
    }

    private func startServer(host: String, port: Int, path: String) async {
        // Use .production environment but override arguments to prevent Vapor
        // from parsing our CLI flags (e.g., --commands, --snapshots)
        var env = Environment.production
        env.arguments = ["vapor"]
        let app: Application
        do {
            app = try await Application.make(env)
        } catch {
            await transition(to: .disconnected(reason: .fatal(description: "server start failed: \(error)")))
            return
        }
        application = app
        hasShutDownApplication = false
        do {
            if let tls = try security.tls.makeServerTLSConfiguration() {
                app.http.server.configuration.tlsConfiguration = tls
            }

            let running = try await io.startServer(
                app,
                host,
                port,
                path,
                security,
                { [weak self] req, ws in
                    let label = req.remoteAddress?.description ?? "client"
                    Task { [weak self] in await self?.installWebSocket(ws, remoteLabel: label, request: req) }
                }
            )
            self.application = app
            self.running = running
        } catch {
            try? await app.asyncShutdown()
            hasShutDownApplication = true
            application = nil
            if let tlsError = error as? VaporWebSocketTLSConfiguration.TLSConfigurationError {
                await transition(to: .disconnected(reason: .tlsFailure(description: "tls configuration failed: \(tlsError)")))
            } else if let transportError = error as? NetworkTransportError {
                await transition(to: .disconnected(reason: transportError))
            } else {
                await transition(to: .disconnected(reason: .fatal(description: "server start failed: \(error)")))
            }
        }
    }

    private func installWebSocket(_ ws: WebSocketConnection, remoteLabel: String, request: Request?) async {
        if let validator = security.authValidator, case .server = mode, let request {
            let headers = request.headers.reduce(into: [String: String]()) { dict, pair in
                dict[pair.name] = pair.value
            }
            let metadata = VaporWebSocketSecurity.IncomingRequestMetadata(
                headers: headers,
                path: request.url.path,
                peerDescription: remoteLabel
            )
            do {
                try await validator(metadata)
            } catch {
                try? await ws.close()
                await dropConnection(reason: .authenticationFailed(description: "auth rejected: \(error)"))
                return
            }
        }

        webSocket = ws
        let peer = NetworkPeer(label: remoteLabel)
        await transition(to: .connected(peer: peer))

        ws.setBinaryHandler { [weak self] binary in
            let data = Data(binary.readableBytesView)
            Task { [weak self] in await self?.handleBinary(data, from: peer) }
        }

        ws.setCloseHandler { [weak self] in
            Task { [weak self] in
                guard let self else { return }
                if await self.state.isConnected {
                    await self.dropConnection(reason: .peerUnavailable)
                }
            }
        }
    }

    private func handleBinary(_ data: Data, from peer: NetworkPeer) async {
        let payload: PacketBinaryCodec.Payload
        do {
            payload = try PacketBinaryCodec.decode(data)
        } catch let codecError as PacketBinaryCodec.Error {
            await dropConnection(reason: .codec(codecError))
            return
        } catch {
            await dropConnection(reason: .fatal(description: "decode failed: \(error)"))
            return
        }

        guard let packet = try? NetworkPacket(payload) else { return }
        await publish(.packetReceived(.init(packet: packet, remotePeer: peer)))
    }

    private func publish(_ event: NetworkTransportEvent) async {
        if let handler = eventHandler {
            await handler(event)
        }
    }

    private func isTLSError(_ error: Error) -> Bool {
        let nsError = error as NSError
        // NIOSSLError and NIOOpenSSLError share domain "NIOSSL"; Vapor wraps some as Abort with underlying errors.
        if nsError.domain.contains("NIOSSL") { return true }
        if let abort = error as? Abort, abort.reason.lowercased().contains("ssl") { return true }
        return false
    }

    /// Drops the active WebSocket connection. In client mode this tears down the entire
    /// transport; in server mode it only closes the current socket so the listener stays up.
    private func dropConnection(reason: NetworkTransportError?) async {
        switch mode {
        case .client:
            await disconnect(reason: reason)
        case .server:
            if let ws = webSocket {
                try? await ws.close()
            }
            webSocket = nil
            await transition(to: .disconnected(reason: reason))
        }
    }

    private func transition(to newState: NetworkConnectionState) async {
        state = newState
        await publish(.stateChanged(newState))
    }

    private func shutdown(_ group: EventLoopGroup) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            group.shutdownGracefully { error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume()
                }
            }
        }
    }
}

// MARK: - IO wrappers

public struct IO: Sendable {
    public var connectClient: @Sendable (URL, EventLoop, VaporWebSocketSecurity, @escaping @Sendable (WebSocketConnection) -> Void) async throws -> Void
    public var startServer: @Sendable (Application, String, Int, String, VaporWebSocketSecurity, @escaping @Sendable (Request, WebSocketConnection) -> Void) async throws -> ServerHandle

    public static let live = IO(
        connectClient: { url, loop, security, onConnect in
            var headers = HTTPHeaders()
            for (key, value) in security.outgoingHeaders { headers.add(name: key, value: value) }
            let tlsConfig = try security.tls.makeClientTLSConfiguration()
            let clientConfig = WebSocketClient.Configuration(tlsConfiguration: tlsConfig)

            _ = try await WebSocket.connect(
                to: url.absoluteString,
                headers: headers,
                configuration: clientConfig,
                on: loop
            ) { ws in
                onConnect(VaporWebSocketConnection(ws))
            }
        },
        startServer: { app, host, port, path, security, onConnect in
            app.http.server.configuration.hostname = host
            app.http.server.configuration.port = port
            var components = path.split(separator: "/").map { PathComponent.constant(String($0)) }
            if components.isEmpty { components = [.constant("")] }
            app.webSocket(components) { req, ws in
                onConnect(req, VaporWebSocketConnection(ws))
            }
            try await app.startup()
            return ServerHandle {
                try await app.asyncShutdown()
            }
        }
    )
}

// MARK: - WebSocket abstraction

public protocol WebSocketConnection: Sendable {
    var isClosed: Bool { get async }
    func send(_ data: Data) async throws
    func close() async throws
    func setBinaryHandler(_ handler: @escaping @Sendable (ByteBuffer) -> Void)
    func setCloseHandler(_ handler: @escaping @Sendable () -> Void)
}

public struct VaporWebSocketConnection: WebSocketConnection {
    private let socket: WebSocket

    public init(_ socket: WebSocket) {
        self.socket = socket
    }

    public var isClosed: Bool { get async { socket.isClosed } }

    public func send(_ data: Data) async throws {
        try await socket.send(raw: data, opcode: .binary)
    }

    public func close() async throws {
        _ = try await socket.close(code: .normalClosure)
    }

    public func setBinaryHandler(_ handler: @escaping @Sendable (ByteBuffer) -> Void) {
        socket.eventLoop.execute {
            socket.onBinary { _, buffer in
                handler(buffer)
            }
        }
    }

    public func setCloseHandler(_ handler: @escaping @Sendable () -> Void) {
        socket.eventLoop.execute {
            socket.onClose.whenComplete { _ in handler() }
        }
    }
}

public struct ServerHandle: Sendable {
    private let stopClosure: @Sendable () async throws -> Void

    public init(stop: @escaping @Sendable () async throws -> Void) {
        self.stopClosure = stop
    }

    public func stop() async throws {
        try await stopClosure()
    }
}

/// Minimal async semaphore to guard backpressure-sensitive sections without blocking threads.
private actor AsyncSemaphore {
    private let maxPermits: Int
    private var available: Int
    private var waiters: [CheckedContinuation<Void, Never>] = []

    init(value: Int) {
        self.maxPermits = value
        self.available = value
    }

    func wait() async {
        if available > 0 {
            available -= 1
            return
        }
        await withCheckedContinuation { continuation in
            waiters.append(continuation)
        }
    }

    func signal() {
        if let waiter = waiters.popLast() {
            waiter.resume()
        } else if available < maxPermits {
            available += 1
        }
    }
}
