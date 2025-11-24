import Foundation
import NumenCore

/// Asynchronous callback invoked whenever the transport publishes an event.
/// The runtime should install a single handler per transport and forward the
/// events onto whatever actor or task hierarchy coordinates simulation ticks.
public typealias NetworkTransportEventHandler = @Sendable (NetworkTransportEvent) async -> Void

/// Categorises the different transport-level failures so callers can
/// distinguish between transient hiccups and fatal errors that require a full
/// teardown of the connection stack.
public enum NetworkTransportError: Error, Equatable, Sendable {
    case notConnected
    case peerUnavailable
    case recoverable(description: String)
    case fatal(description: String)
    case codec(PacketBinaryCodec.Error)
    case validation(PacketValidationError)
    case tlsFailure(description: String)
    case authenticationFailed(description: String)

    /// Indicates whether the error can be retried without rebuilding the
    /// transport (e.g. packet drops, congestion backoffs, reconnection loops).
    public var isRecoverable: Bool {
        switch self {
        case .notConnected, .peerUnavailable, .recoverable, .codec, .validation, .tlsFailure, .authenticationFailed:
            return true
        case .fatal:
            return false
        }
    }
}

/// Identifies a remote peer that the transport exchanges packets with. The ID
/// intentionally wraps a UUID to keep the networking layer agnostic of player
/// identifiers managed by higher layers.
@frozen
public struct NetworkPeerID: RawRepresentable, Sendable, Hashable, Codable {
    public var rawValue: UUID

    public init(rawValue: UUID) {
        self.rawValue = rawValue
    }

    public static func random() -> NetworkPeerID {
        NetworkPeerID(rawValue: UUID())
    }
}

/// Metadata describing a peer plus optional UI-friendly label used in logs.
@frozen
public struct NetworkPeer: Sendable, Hashable, Codable {
    public var id: NetworkPeerID
    public var label: String

    public init(id: NetworkPeerID = .random(), label: String) {
        self.id = id
        self.label = label
    }
}

/// Advises the runtime how the transport prefers to schedule read/write tasks.
/// Runtime code can use this hint to decide whether networking runs on the same
/// tick loop or via a background task.
public enum NetworkTransportSchedulingHint: String, Sendable, Equatable {
    case shareRuntimeLoop
    case dedicatedTask
}

/// Configuration shared by all `NetworkTransport` implementations so runtime
/// layers can introspect the selected role and scheduling expectations.
@frozen
public struct NetworkTransportConfiguration: Sendable, Equatable {
    public enum Role: String, Sendable, Equatable {
        case host
        case client
        case peer
    }

    public var role: Role
    public var localPeer: NetworkPeer
    public var label: String
    public var schedulingHint: NetworkTransportSchedulingHint

    public init(
        role: Role,
        localPeer: NetworkPeer = NetworkPeer(label: "local"),
        label: String? = nil,
        schedulingHint: NetworkTransportSchedulingHint = .dedicatedTask
    ) {
        self.role = role
        self.localPeer = localPeer
        self.label = label ?? localPeer.label
        self.schedulingHint = schedulingHint
    }
}

/// Represents the lifecycle of a transport's connection to its remote peer.
public enum NetworkConnectionState: Sendable, Equatable {
    case idle
    case connecting
    case connected(peer: NetworkPeer)
    case disconnecting(reason: NetworkTransportError?)
    case disconnected(reason: NetworkTransportError?)

    public var isConnected: Bool {
        if case .connected = self { return true }
        return false
    }
}

/// Encapsulates an encoded packet. Transports forward opaque bytes to keep the
/// networking module decoupled from socket implementations while still exposing
/// helpers for decoding into strongly typed packet structs when needed.
@frozen
public struct NetworkPacket: Sendable, Equatable {
    public var channel: PacketHeader.Channel
    public var payload: Data

    public init(channel: PacketHeader.Channel, payload: Data) {
        self.channel = channel
        self.payload = payload
    }

    /// Convenience initializer for callers that already have a strongly typed
    /// packet and simply need to forward the encoded bytes across the wire.
    public init(
        _ packet: PacketBinaryCodec.Payload,
        endianness: NumenCodec.Binary.Endianness = .little
    ) throws {
        switch packet {
        case let .commands(value):
            self.payload = try PacketBinaryCodec.encode(value, endianness: endianness)
        case let .snapshots(value):
            self.payload = try PacketBinaryCodec.encode(value, endianness: endianness)
        case let .deltas(value):
            self.payload = try PacketBinaryCodec.encode(value, endianness: endianness)
        case let .timeSync(value):
            self.payload = try PacketBinaryCodec.encode(value, endianness: endianness)
        }
        self.channel = packet.channel
    }

    /// Decodes the payload back into its strongly typed representation.
    public func decode() throws -> PacketBinaryCodec.Payload {
        try PacketBinaryCodec.decode(payload, as: channel)
    }

    public var byteCount: Int {
        payload.count
    }
}

/// Context wrapper used when a packet arrives from a remote peer.
@frozen
public struct NetworkPacketContext: Sendable, Equatable {
    public var packet: NetworkPacket
    public var remotePeer: NetworkPeer

    public init(packet: NetworkPacket, remotePeer: NetworkPeer) {
        self.packet = packet
        self.remotePeer = remotePeer
    }
}

/// Publishes latency samples captured either via explicit time-sync packets or
/// transport-specific telemetry (e.g., WebSocket pings).
@frozen
public struct NetworkLatencyEvent: Sendable, Equatable {
    public var peer: NetworkPeer
    public var sample: LatencySample

    public init(peer: NetworkPeer, sample: LatencySample) {
        self.peer = peer
        self.sample = sample
    }
}

/// Event stream produced by a transport. Runtime consumers typically install a
/// single handler and forward these messages into the simulation graph.
public enum NetworkTransportEvent: Sendable, Equatable {
    case stateChanged(NetworkConnectionState)
    case packetReceived(NetworkPacketContext)
    case latencySample(NetworkLatencyEvent)
}

/// Unified protocol for moving encoded packets between peers. Implementations
/// are expected to be fully asynchronous and must invoke the registered event
/// handler whenever their internal state or inbound packet queue changes.
public protocol NetworkTransport: AnyObject, Sendable {
    var configuration: NetworkTransportConfiguration { get }

    /// Current connection state. Callers should treat the value as a snapshot.
    func currentState() async -> NetworkConnectionState

    /// Installs the event handler. Only a single handler is supported per
    /// transport instance; install it before calling `connect()`.
    func setEventHandler(_ handler: @escaping NetworkTransportEventHandler) async

    /// Initiates the underlying connection. Transports may emit `.stateChanged`
    /// events synchronously within this call.
    func connect() async

    /// Tears down the connection. Transports should emit one final
    /// `.stateChanged(.disconnected)` event before returning.
    func disconnect(reason: NetworkTransportError?) async

    /// Sends the provided packet to the remote peer. Implementations may throw
    /// `NetworkTransportError.fatal` if the connection is no longer viable.
    func send(_ packet: NetworkPacket) async throws
}

public extension NetworkTransport {
    func disconnect() async {
        await disconnect(reason: nil)
    }
}
