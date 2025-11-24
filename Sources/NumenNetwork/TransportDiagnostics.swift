import Foundation

/// Lightweight counters and last-seen timings exposed by network transports so the runtime can
/// build richer diagnostics without coupling to transport-specific internals.
public struct TransportDiagnosticsSnapshot: Sendable, Equatable {
    public var packetsSent: Int
    public var packetsDelivered: Int
    public var packetsDropped: Int
    public var bytesSent: Int
    public var bytesDelivered: Int
    public var lastLatency: Duration
    public var lastBandwidthDelay: Duration
    public var inFlightPackets: Int

    public init(
        packetsSent: Int = 0,
        packetsDelivered: Int = 0,
        packetsDropped: Int = 0,
        bytesSent: Int = 0,
        bytesDelivered: Int = 0,
        lastLatency: Duration = .zero,
        lastBandwidthDelay: Duration = .zero,
        inFlightPackets: Int = 0
    ) {
        self.packetsSent = packetsSent
        self.packetsDelivered = packetsDelivered
        self.packetsDropped = packetsDropped
        self.bytesSent = bytesSent
        self.bytesDelivered = bytesDelivered
        self.lastLatency = lastLatency
        self.lastBandwidthDelay = lastBandwidthDelay
        self.inFlightPackets = inFlightPackets
    }
}

/// Common diagnostic stream emitted by transports.
public enum TransportDiagnosticsEvent: Sendable, Equatable {
    case scheduled(peer: NetworkPeer, channel: PacketHeader.Channel, delay: Duration, byteCount: Int)
    case dropped(peer: NetworkPeer, channel: PacketHeader.Channel, reason: DropReason)
    case delivered(peer: NetworkPeer, channel: PacketHeader.Channel, latency: Duration, byteCount: Int)

    public enum DropReason: Sendable, Equatable {
        case simulatedLoss
        case disconnected
        case peerUnavailable
    }
}

public typealias TransportDiagnosticsHandler = @Sendable (TransportDiagnosticsEvent) async -> Void

/// Optional protocol transports can adopt to surface diagnostic events and snapshots.
public protocol DiagnosticsCapableNetworkTransport: NetworkTransport {
    func setDiagnosticsHandler(_ handler: TransportDiagnosticsHandler?) async
    func diagnosticsSnapshot() async -> TransportDiagnosticsSnapshot
}
