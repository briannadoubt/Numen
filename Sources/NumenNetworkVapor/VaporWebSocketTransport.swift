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

    private var eventHandler: NetworkTransportEventHandler?
    private var state: NetworkConnectionState = .idle
    private let io: IO

    // Vapor runtime state
    private var application: Application?
    private var running: ServerHandle?
    private var webSocket: WebSocketConnection?
    private var eventLoopGroup: EventLoopGroup?

    // Simple backpressure control
    private let sendSemaphore = AsyncSemaphore(value: 32)

    public init(configuration: NetworkTransportConfiguration, mode: Mode, io: IO = .live) {
        self.configuration = configuration
        self.mode = mode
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
        defer { Task { await sendSemaphore.signal() } }

        do {
            try await ws.send(packet.payload)
        } catch {
            throw NetworkTransportError.recoverable(description: "send failed: \(error)")
        }
    }

    // MARK: - Private helpers

    private func connectClient(to url: URL) async {
        let group = MultiThreadedEventLoopGroup(numberOfThreads: 1)
        do {
            try await io.connectClient(
                url,
                group.next(),
                { [weak self] ws in
                    Task { [weak self] in await self?.installWebSocket(ws, remoteLabel: url.host ?? "remote") }
                }
            )
            eventLoopGroup = group
        } catch {
            try? await shutdown(group)
            await transition(to: .disconnected(reason: .peerUnavailable))
        }
    }

    private func startServer(host: String, port: Int, path: String) async {
        let app = Application(.production)
        application = app
        do {
            let running = try await io.startServer(
                app,
                host,
                port,
                path,
                { [weak self] req, ws in
                    let label = req.remoteAddress?.description ?? "client"
                    Task { [weak self] in await self?.installWebSocket(ws, remoteLabel: label) }
                }
            )
            self.application = app
            self.running = running
        } catch {
            app.shutdown()
            application = nil
            await transition(to: .disconnected(reason: .fatal(description: "server start failed: \(error)")))
        }
    }

    private func installWebSocket(_ ws: WebSocketConnection, remoteLabel: String) async {
        webSocket = ws
        let peer = NetworkPeer(label: remoteLabel)
        await transition(to: .connected(peer: peer))

        ws.setBinaryHandler { [weak self] binary in
            Task { [weak self] in await self?.handleBinary(binary, from: peer) }
        }

        ws.setCloseHandler { [weak self] in
            Task { [weak self] in await self?.dropConnection(reason: .peerUnavailable) }
        }
    }

    private func handleBinary(_ buffer: ByteBuffer, from peer: NetworkPeer) async {
        let data = Data(buffer.readableBytesView)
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
    public var connectClient: @Sendable (URL, EventLoop, @escaping @Sendable (WebSocketConnection) -> Void) async throws -> Void
    public var startServer: @Sendable (Application, String, Int, String, @escaping @Sendable (Request, WebSocketConnection) -> Void) async throws -> ServerHandle

    public static let live = IO(
        connectClient: { url, loop, onConnect in
            _ = try await WebSocket.connect(to: url.absoluteString, on: loop) { ws in
                onConnect(VaporWebSocketConnection(ws))
            }
        },
        startServer: { app, host, port, path, onConnect in
            app.http.server.configuration.hostname = host
            app.http.server.configuration.port = port
            var components = path.split(separator: "/").map { PathComponent.constant(String($0)) }
            if components.isEmpty { components = [.constant("")] }
            app.webSocket(components) { req, ws in
                onConnect(req, VaporWebSocketConnection(ws))
            }
            try await app.startup()
            return ServerHandle {
                app.shutdown()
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
        socket.onBinary { _, buffer in
            handler(buffer)
        }
    }

    public func setCloseHandler(_ handler: @escaping @Sendable () -> Void) {
        socket.onClose.whenComplete { _ in handler() }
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
