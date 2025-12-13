import Foundation
import NumenCore
import NumenNetwork
import NumenRuntime

/// Callback type for creating and attaching network transports.
/// Matches the signature expected by NumenDSL's DSLEngineController.
public typealias TransportFactory = @Sendable (
    NetworkEndpoint,
    NetworkConfiguration.EndpointRole,
    NumenEngine
) async -> Void

/// A factory that creates WebSocket transports for client connections to a Numen multiplayer server.
///
/// Use this factory with `NumenView` or `DSLEngineController` to enable multiplayer networking:
/// ```swift
/// let factory = WebSocketClientFactory()
/// NumenView(scene: myScene, transportFactory: factory.transportFactory)
/// ```
///
/// The factory observes connection state changes across all created transports.
public final class WebSocketClientFactory: Sendable {
    /// Security configuration for WebSocket connections.
    public let security: VaporWebSocketSecurity

    /// Continuation for broadcasting connection events.
    private let eventContinuation: AsyncStream<ConnectionEvent>.Continuation

    /// Stream of connection events from all transports.
    public let connectionEvents: AsyncStream<ConnectionEvent>

    /// Events emitted by the factory when transport state changes.
    public enum ConnectionEvent: Sendable {
        case connecting(role: NetworkConfiguration.EndpointRole)
        case connected(role: NetworkConfiguration.EndpointRole, peer: NetworkPeer)
        case disconnected(role: NetworkConfiguration.EndpointRole, reason: NetworkTransportError?)
        case error(role: NetworkConfiguration.EndpointRole, error: NetworkTransportError)
    }

    /// Creates a new WebSocket client factory.
    ///
    /// - Parameter security: Security configuration for TLS and authentication headers.
    public init(security: VaporWebSocketSecurity = VaporWebSocketSecurity()) {
        self.security = security

        // Use makeStream to avoid IUO pattern - cleaner and safer
        let (stream, continuation) = AsyncStream<ConnectionEvent>.makeStream()
        self.connectionEvents = stream
        self.eventContinuation = continuation
    }

    /// Creates a transport for the given endpoint in client mode.
    ///
    /// The returned transport is ready to be attached to a NumenEngine via `attachTransport(_:role:)`.
    /// Connection state changes are broadcast via `connectionEvents`.
    ///
    /// - Parameters:
    ///   - endpoint: The server endpoint to connect to.
    ///   - role: The role this transport serves (commands, snapshots, or timeSync).
    /// - Returns: A configured transport, or nil if the endpoint is invalid.
    public func createTransport(
        for endpoint: NetworkEndpoint,
        role: NetworkConfiguration.EndpointRole
    ) -> VaporWebSocketTransport? {
        guard let url = endpoint.asURL else {
            eventContinuation.yield(.error(role: role, error: .fatal(description: "Invalid endpoint URL: \(endpoint)")))
            return nil
        }

        let config = NetworkTransportConfiguration(
            role: .client,
            localPeer: NetworkPeer(label: "client-\(role)")
        )

        let transport = VaporWebSocketTransport(
            configuration: config,
            mode: .client(url: url),
            security: security
        )

        // Capture role for event forwarding
        let capturedRole = role
        let continuation = eventContinuation

        // Set up event handler to forward state changes
        Task {
            await transport.setEventHandler { event in
                switch event {
                case .stateChanged(let state):
                    switch state {
                    case .connecting:
                        continuation.yield(.connecting(role: capturedRole))
                    case .connected(let peer):
                        continuation.yield(.connected(role: capturedRole, peer: peer))
                    case .disconnected(let reason):
                        continuation.yield(.disconnected(role: capturedRole, reason: reason))
                    case .disconnecting(let reason):
                        if let reason {
                            continuation.yield(.error(role: capturedRole, error: reason))
                        }
                    case .idle:
                        break
                    }
                case .packetReceived:
                    // Packets are handled by the engine, not surfaced here
                    break
                case .latencySample:
                    // Latency samples are handled by the engine
                    break
                }
            }
        }

        return transport
    }

    /// The transport factory callback to pass to `NumenView` or `DSLEngineController`.
    ///
    /// This creates a client-mode `VaporWebSocketTransport` for the given endpoint and attaches
    /// it to the engine. Connection state changes are broadcast via `connectionEvents`.
    public var transportFactory: TransportFactory {
        { [weak self] endpoint, role, engine in
            guard let self else { return }

            guard let transport = self.createTransport(for: endpoint, role: role) else {
                return
            }

            await engine.attachTransport(transport, role: role)
        }
    }

    deinit {
        eventContinuation.finish()
    }
}

// MARK: - NetworkEndpoint URL Extension

extension NetworkEndpoint {
    /// Converts this endpoint to a WebSocket URL.
    ///
    /// Returns `nil` if the endpoint cannot be represented as a valid URL
    /// (e.g., non-WebSocket transport types).
    public var asURL: URL? {
        guard transport == .webSocket else { return nil }

        var components = URLComponents()
        components.scheme = usesTLS ? "wss" : "ws"
        components.host = host
        components.port = Int(port)
        components.path = path ?? "/ws"

        return components.url
    }
}

// MARK: - Simple Transport Creation

/// Creates a client-mode WebSocket transport for the given endpoint.
///
/// This is a convenience function for simple cases. For connection state visibility,
/// use `WebSocketClientFactory` instead.
///
/// - Parameters:
///   - endpoint: The server endpoint to connect to.
///   - role: The role this transport serves.
///   - security: Optional security configuration for TLS and auth headers.
/// - Returns: A configured transport, or nil if the endpoint is invalid.
public func createWebSocketClientTransport(
    for endpoint: NetworkEndpoint,
    role: NetworkConfiguration.EndpointRole,
    security: VaporWebSocketSecurity = VaporWebSocketSecurity()
) -> VaporWebSocketTransport? {
    guard let url = endpoint.asURL else { return nil }

    let config = NetworkTransportConfiguration(
        role: .client,
        localPeer: NetworkPeer(label: "client-\(role)")
    )

    return VaporWebSocketTransport(
        configuration: config,
        mode: .client(url: url),
        security: security
    )
}

// MARK: - Convenience Factory Function

/// Creates a simple WebSocket transport factory without connection event tracking.
///
/// For most apps, use `WebSocketClientFactory` instead to get connection state visibility.
/// This function is provided for simple cases where you just need connectivity.
///
/// - Parameter security: Optional security configuration for TLS and auth headers.
/// - Returns: A `TransportFactory` callback for use with `NumenView` or `DSLEngineController`.
public func createWebSocketTransportFactory(
    security: VaporWebSocketSecurity = VaporWebSocketSecurity()
) -> TransportFactory {
    { endpoint, role, engine in
        guard let transport = createWebSocketClientTransport(
            for: endpoint,
            role: role,
            security: security
        ) else {
            return
        }

        await engine.attachTransport(transport, role: role)
    }
}
