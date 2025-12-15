import Foundation
import NumenCore
import NumenNetwork

public struct NetworkConnectionDiagnostics: Sendable, Equatable {
    public struct HistogramBin: Sendable, Equatable {
        public var upperBoundMillis: Double
        public var count: Int
    }

    public var peer: NetworkPeer
    public var role: NetworkConfiguration.EndpointRole?
    public var latencyP50Millis: Double?
    public var latencyP95Millis: Double?
    public var jitterMillis: Double?
    public var packetLoss: Double
    public var inFlightPackets: Int
    public var samples: Int
    public var latencyHistogram: [HistogramBin]
    public var lastLatencyMillis: Double?
    public var driftMicros: Int64?
    public var driftWarning: Bool
}

public struct NetworkDiagnosticsAlert: Sendable, Equatable {
    public enum Reason: Sendable, Equatable {
        case latency(Double)
        case jitter(Double)
        case packetLoss(Double)
        case drift(Int64)
    }

    public var peer: NetworkPeer?
    public var role: NetworkConfiguration.EndpointRole?
    public var reason: Reason
}

struct NetworkDiagnosticsSnapshot: Sendable, Equatable {
    struct ConnectionKey: Sendable, Hashable, Equatable {
        var peerID: NetworkPeerID
        var role: NetworkConfiguration.EndpointRole?
    }

    var connections: [ConnectionKey: NetworkConnectionDiagnostics]
    var alerts: [NetworkDiagnosticsAlert]
}

struct NetworkDiagnosticsTracker {
    private var metrics: [NetworkDiagnosticsSnapshot.ConnectionKey: RollingMetrics] = [:]
    private var timeSyncByPeer: [NetworkPeerID: TimeSyncStatus] = [:]
    private let config: NetworkConfiguration.DiagnosticsConfiguration

    init(configuration: NetworkConfiguration.DiagnosticsConfiguration) {
        self.config = configuration
    }

    mutating func reset() {
        metrics.removeAll()
        timeSyncByPeer.removeAll()
    }

    mutating func remove(_ peerID: NetworkPeerID) {
        metrics.keys
            .filter { $0.peerID == peerID }
            .forEach { metrics.removeValue(forKey: $0) }
        timeSyncByPeer.removeValue(forKey: peerID)
    }

    mutating func record(_ event: TransportDiagnosticsEvent, role: NetworkConfiguration.EndpointRole) {
        switch event {
        case .scheduled(let peer, _, _, _):
            updateMetrics(for: peer, role: role) { metric in
                metric.sent &+= 1
                metric.inFlight &+= 1
            }
        case .dropped(let peer, _, _):
            updateMetrics(for: peer, role: role) { metric in
                metric.dropped &+= 1
                metric.inFlight = max(0, metric.inFlight - 1)
            }
        case .delivered(let peer, _, let latency, _):
            let millis = latencyMillis(latency)
            let historyDepth = config.historyDepth
            updateMetrics(for: peer, role: role) { metric in
                metric.delivered &+= 1
                metric.inFlight = max(0, metric.inFlight - 1)
                metric.lastLatencyMillis = millis
                metric.appendLatency(millis, capacity: historyDepth)
            }
        }
    }

    mutating func recordLatencySample(_ sample: NetworkLatencyEvent, role: NetworkConfiguration.EndpointRole) {
        let millis = Double(sample.sample.roundTrip.rawValue) / 1_000.0
        let historyDepth = config.historyDepth
        updateMetrics(for: sample.peer, role: role) { metric in
            metric.lastLatencyMillis = millis
            metric.appendLatency(millis, capacity: historyDepth)
        }
    }

    mutating func recordDrift(_ status: TimeSyncStatus?) {
        guard let status, let peer = status.peer else { return }
        let peerID = peer.id
        timeSyncByPeer[peerID] = status
        updateMetrics(for: peer, role: nil) { metric in
            metric.driftMicros = status.offsetMicros
            metric.driftWarning = status.driftWarning
        }
    }

    func snapshot() -> NetworkDiagnosticsSnapshot {
        var connections: [NetworkDiagnosticsSnapshot.ConnectionKey: NetworkConnectionDiagnostics] = [:]
        var alerts: [NetworkDiagnosticsAlert] = []

        for (key, metric) in metrics {
            guard let peer = metric.peer else { continue }
            // Skip synthetic nil-role buckets when emitting connection snapshots/alerts to avoid duplicates.
            guard let role = metric.role else { continue }
            let latencies = metric.latencies
            // Sort once for both percentile calculations instead of sorting twice
            let sortedLatencies = latencies.sorted()
            let p50 = percentileFromSorted(sortedLatencies, 0.5)
            let p95 = percentileFromSorted(sortedLatencies, 0.95)
            let jitter = averageJitter(metric)
            let loss = lossRatio(for: metric)
            let histogram = makeHistogram(latencies)
            let driftMicros = metric.driftMicros ?? timeSyncByPeer[key.peerID]?.offsetMicros
            let driftWarning = metric.driftWarning || (timeSyncByPeer[key.peerID]?.driftWarning ?? false)

            if let p95, p95 >= config.latencyWarningMillis {
                alerts.append(NetworkDiagnosticsAlert(peer: peer, role: metric.role, reason: .latency(p95)))
            }
            if let jitter, jitter >= config.jitterWarningMillis {
                alerts.append(NetworkDiagnosticsAlert(peer: peer, role: metric.role, reason: .jitter(jitter)))
            }
            if loss >= config.packetLossWarning {
                alerts.append(NetworkDiagnosticsAlert(peer: peer, role: metric.role, reason: .packetLoss(loss)))
            }
            if let driftMicros, driftMicros >= config.driftWarningMicros {
                alerts.append(NetworkDiagnosticsAlert(peer: peer, role: metric.role, reason: .drift(driftMicros)))
            }

            connections[key] = NetworkConnectionDiagnostics(
                peer: peer,
                role: role,
                latencyP50Millis: p50,
                latencyP95Millis: p95,
                jitterMillis: jitter,
                packetLoss: loss,
                inFlightPackets: metric.inFlight,
                samples: latencies.count,
                latencyHistogram: histogram,
                lastLatencyMillis: metric.lastLatencyMillis,
                driftMicros: driftMicros,
                driftWarning: driftWarning
            )
        }

        return NetworkDiagnosticsSnapshot(connections: connections, alerts: alerts)
    }
}

private extension NetworkDiagnosticsTracker {
    struct RollingMetrics {
        var peer: NetworkPeer?
        var role: NetworkConfiguration.EndpointRole?
        /// Circular buffer for latency samples - use append(sample:capacity:) to add
        var latencies: [Double] = []
        /// Write index for circular buffer
        var latencyWriteIndex: Int = 0
        /// Whether the circular buffer has wrapped around
        var latencyWrapped: Bool = false
        var sent: Int = 0
        var delivered: Int = 0
        var dropped: Int = 0
        var inFlight: Int = 0
        var lastLatencyMillis: Double?
        var driftMicros: Int64?
        var driftWarning: Bool = false

        /// Appends a latency sample using O(1) circular buffer logic
        mutating func appendLatency(_ millis: Double, capacity: Int) {
            if latencies.count < capacity {
                latencies.append(millis)
                latencyWriteIndex = latencies.count
            } else {
                latencies[latencyWriteIndex % capacity] = millis
                latencyWriteIndex = (latencyWriteIndex + 1) % capacity
                latencyWrapped = true
            }
        }
    }

    mutating func updateMetrics(for peer: NetworkPeer, role: NetworkConfiguration.EndpointRole?, mutate: (inout RollingMetrics) -> Void) {
        let key = NetworkDiagnosticsSnapshot.ConnectionKey(peerID: peer.id, role: role)
        var rolling = metrics[key] ?? RollingMetrics()
        rolling.peer = peer
        if rolling.role == nil {
            rolling.role = role
        }
        mutate(&rolling)
        metrics[key] = rolling
    }

    func percentile(_ values: [Double], _ quantile: Double) -> Double? {
        guard !values.isEmpty else { return nil }
        return percentileFromSorted(values.sorted(), quantile)
    }

    /// Calculates percentile from pre-sorted array to avoid redundant sorting.
    func percentileFromSorted(_ sorted: [Double], _ quantile: Double) -> Double? {
        guard !sorted.isEmpty else { return nil }
        let position = quantile * Double(sorted.count - 1)
        let lower = Int(position.rounded(.down))
        let upper = Int(position.rounded(.up))
        if lower == upper { return sorted[lower] }
        let weight = position - Double(lower)
        return sorted[lower] * (1 - weight) + sorted[upper] * weight
    }

    /// Calculates average jitter accounting for circular buffer order.
    /// Uses writeIndex and wrapped flag to reconstruct temporal order.
    func averageJitter(_ metric: RollingMetrics) -> Double? {
        let values = metric.latencies
        guard values.count >= 2 else { return nil }

        // Reconstruct temporal order from circular buffer
        let temporalOrder: [Double]
        if metric.latencyWrapped {
            // Buffer has wrapped - oldest is at writeIndex, newest is at writeIndex-1
            let writeIdx = metric.latencyWriteIndex % values.count
            temporalOrder = Array(values[writeIdx...]) + Array(values[..<writeIdx])
        } else {
            // Buffer hasn't wrapped - data is in order
            temporalOrder = values
        }

        var totalDelta: Double = 0
        for index in 1..<temporalOrder.count {
            totalDelta += abs(temporalOrder[index] - temporalOrder[index - 1])
        }
        return totalDelta / Double(temporalOrder.count - 1)
    }

    func makeHistogram(_ values: [Double]) -> [NetworkConnectionDiagnostics.HistogramBin] {
        guard !values.isEmpty else { return [] }
        var buckets = config.histogramBucketsMillis.map { upper -> NetworkConnectionDiagnostics.HistogramBin in
            NetworkConnectionDiagnostics.HistogramBin(upperBoundMillis: upper, count: 0)
        }
        var overflow = 0
        for value in values {
            if let index = buckets.firstIndex(where: { value <= $0.upperBoundMillis }) {
                buckets[index].count &+= 1
            } else {
                overflow &+= 1
            }
        }
        if overflow > 0 {
            buckets.append(NetworkConnectionDiagnostics.HistogramBin(upperBoundMillis: .infinity, count: overflow))
        }
        return buckets
    }

    func lossRatio(for metric: RollingMetrics) -> Double {
        let total = metric.sent
        guard total > 0 else { return 0 }
        return Double(metric.dropped) / Double(total)
    }

    func latencyMillis(_ duration: Duration) -> Double {
        let components = duration.components
        let seconds = Double(components.seconds)
        let attoseconds = Double(components.attoseconds) / 1_000_000_000_000_000_000
        return (seconds + attoseconds) * 1_000
    }
}
