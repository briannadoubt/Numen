import Foundation
import NumenCore

/// Simple in-process transport that pipes packets directly to its paired
/// endpoint. The implementation intentionally keeps the scheduling and
/// connection semantics identical to production transports so the runtime can
/// exercise send/receive loops without sockets.
public actor InProcessNetworkTransport: NetworkTransport {
    public let configuration: NetworkTransportConfiguration

    private var state: NetworkConnectionState = .idle
    private var peer: InProcessNetworkTransport?
    private var eventHandler: NetworkTransportEventHandler?
    private var bufferedEvents: [NetworkTransportEvent] = []

    public init(configuration: NetworkTransportConfiguration) {
        self.configuration = configuration
    }

    /// Creates two transports that are already paired with one another. Each
    /// caller is still responsible for setting an event handler and calling
    /// `connect()` to start the flow of state updates.
    public static func makePair(
        hostConfiguration: NetworkTransportConfiguration,
        clientConfiguration: NetworkTransportConfiguration
    ) async -> (host: InProcessNetworkTransport, client: InProcessNetworkTransport) {
        let host = InProcessNetworkTransport(configuration: hostConfiguration)
        let client = InProcessNetworkTransport(configuration: clientConfiguration)
        await host.attachPeer(client)
        await client.attachPeer(host)
        return (host, client)
    }

    @discardableResult
    public func attachPeer(_ peer: InProcessNetworkTransport) async -> Bool {
        guard self.peer !== peer else { return true }
        self.peer = peer
        return true
    }

    public func currentState() async -> NetworkConnectionState {
        state
    }

    public func setEventHandler(_ handler: @escaping NetworkTransportEventHandler) async {
        eventHandler = handler
        if !bufferedEvents.isEmpty {
            let events = bufferedEvents
            bufferedEvents.removeAll()
            for event in events {
                await handler(event)
            }
        }
    }

    public func connect() async {
        let canReconnect: Bool
        switch state {
        case .idle, .disconnected:
            canReconnect = true
        default:
            canReconnect = false
        }

        guard canReconnect else { return }
        await transition(to: .connecting)
        guard let peer else {
            await transition(to: .disconnected(reason: .peerUnavailable))
            return
        }
        await transition(to: .connected(peer: peer.configuration.localPeer))
    }

    public func disconnect(reason: NetworkTransportError?) async {
        switch state {
        case .disconnected where reason == nil:
            return
        default:
            await transition(to: .disconnecting(reason: reason))
            await transition(to: .disconnected(reason: reason))
            if let peer {
                await peer.handleRemoteDisconnect(reason ?? .peerUnavailable)
            }
        }
    }

    public func send(_ packet: NetworkPacket) async throws {
        guard state.isConnected else {
            throw NetworkTransportError.notConnected
        }
        guard let peer else {
            throw NetworkTransportError.peerUnavailable
        }
        await peer.receive(packet, from: configuration.localPeer)
    }

    /// Allows tests to feed deterministic latency measurements into the
    /// runtime without crafting transport-specific time sync packets.
    public func emitLatencySample(_ sample: LatencySample) async throws {
        do {
            _ = try sample.validate()
        } catch let error as PacketValidationError {
            throw NetworkTransportError.validation(error)
        }

        guard let peer else {
            throw NetworkTransportError.peerUnavailable
        }

        await publish(.latencySample(.init(peer: peer.configuration.localPeer, sample: sample)))
    }

    private func receive(_ packet: NetworkPacket, from sender: NetworkPeer) async {
        guard state.isConnected else { return }
        await publish(.packetReceived(.init(packet: packet, remotePeer: sender)))
    }

    private func handleRemoteDisconnect(_ reason: NetworkTransportError) async {
        switch state {
        case .disconnecting, .disconnected:
            return
        default:
            await transition(to: .disconnecting(reason: reason))
            await transition(to: .disconnected(reason: reason))
        }
    }

    private func transition(to newState: NetworkConnectionState) async {
        state = newState
        await publish(.stateChanged(newState))
    }

    private func publish(_ event: NetworkTransportEvent) async {
        if let handler = eventHandler {
            await handler(event)
        } else {
            bufferedEvents.append(event)
        }
    }
}
