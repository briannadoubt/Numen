import Foundation
import NumenCore
import NumenNetwork

/// Coordinates time-synchronization pings/pongs with remote peers and produces
/// smoothed clock offset estimates that the runtime can use to pace ticks.
struct TimeSynchronizer {
    struct Config {
        var pingInterval: SimTime = .seconds(0.10)
        var smoothingFactor: Double = 0.4
        var adjustmentGain: Double = 0.6
        var maxAdjustmentPerFrame: SimTime = SimTime(rawValue: 50_000) // 50 ms
        var driftWarningThreshold: SimTime = SimTime(rawValue: 30_000) // 30 ms
        var deadband: SimTime = SimTime(rawValue: 250) // 0.25 ms
        var pingTimeout: SimTime = SimTime(rawValue: 300_000) // 300 ms
    }

    struct Estimate: Sendable, Equatable {
        var offsetMicros: Double
        var rttMicros: Double
        var lastSampleAt: SimTime
    }

    struct PeerState {
        var nextRequestID: UInt32 = 1
        var lastPingAt: SimTime?
        var pendingRequestID: UInt32?
        var lastSendAt: SimTime?
        var estimate: Estimate?
        var allowsAdjustment: Bool = false
    }

    private var peers: [NetworkPeerID: PeerState] = [:]
    private(set) var elapsed: SimTime = .zero
    private let config: Config
    private(set) var lastStatus: TimeSyncStatus?
    private(set) var lastAppliedAdjustmentMicros: Int64 = 0

    init(config: Config = Config()) {
        self.config = config
    }

    mutating func reset() {
        peers.removeAll()
        elapsed = .zero
        lastStatus = nil
        lastAppliedAdjustmentMicros = 0
    }

    mutating func removePeer(_ peerID: NetworkPeerID) {
        peers[peerID] = nil
        if peers.isEmpty {
            lastStatus = nil
            lastAppliedAdjustmentMicros = 0
        }
    }

    mutating func setElapsed(_ time: SimTime) {
        elapsed = time
    }

    mutating func advance(by delta: SimTime) {
        elapsed = elapsed.advanced(by: delta)
    }

    mutating func shouldSendPing(to peerID: NetworkPeerID, role: NetworkTransportConfiguration.Role) -> Bool {
        guard role != .host else { return false }
        var state = peers[peerID] ?? PeerState()

        if state.pendingRequestID != nil, let last = state.lastPingAt {
            let elapsedSincePing = elapsed.rawValue &- last.rawValue
            if elapsedSincePing >= config.pingTimeout.rawValue {
                state.pendingRequestID = nil
            } else {
                peers[peerID] = state
                return false
            }
        }

        guard let last = state.lastPingAt else { return true }
        let shouldSend = elapsed.rawValue &- last.rawValue >= config.pingInterval.rawValue
        peers[peerID] = state
        return shouldSend
    }

    mutating func makePingSample(for peerID: NetworkPeerID) -> (requestID: UInt32, sample: LatencySample) {
        var state = peers[peerID] ?? PeerState()
        let requestID = state.nextRequestID
        state.nextRequestID &+= 1
        state.pendingRequestID = requestID
        state.lastSendAt = elapsed
        state.lastPingAt = elapsed
        state.allowsAdjustment = true
        peers[peerID] = state

        let sample = LatencySample(
            localSentAt: elapsed,
            remoteReceivedAt: .zero,
            remoteSentAt: .zero,
            localReceivedAt: elapsed
        )
        return (requestID, sample)
    }

    func makeResponseSample(for request: TimeSyncPacket, receivedAt: SimTime) -> LatencySample {
        LatencySample(
            localSentAt: request.latencySample.localSentAt,
            remoteReceivedAt: receivedAt,
            remoteSentAt: receivedAt,
            localReceivedAt: request.latencySample.localSentAt
        )
    }

    mutating func ingestResponse(
        from peerID: NetworkPeerID,
        packet: TimeSyncPacket,
        receivedAt: SimTime
    ) -> Estimate? {
        guard var state = peers[peerID],
              let pending = state.pendingRequestID,
              pending == packet.requestID else {
            return nil
        }

        let sample = packet.latencySample
        let processingMicros = max(
            0.0,
            Double(sample.remoteSentAt.rawValue) - Double(sample.remoteReceivedAt.rawValue)
        )
        let rttMicros = max(
            0.0,
            Double(receivedAt.rawValue) - Double(sample.localSentAt.rawValue) - processingMicros
        )

        let offsetMicros = (
            (Double(sample.remoteReceivedAt.rawValue) - Double(sample.localSentAt.rawValue)) +
            (Double(sample.remoteSentAt.rawValue) - Double(receivedAt.rawValue))
        ) / 2.0

        let smoothedOffset = smooth(state.estimate?.offsetMicros, offsetMicros)
        let smoothedRTT = smooth(state.estimate?.rttMicros, rttMicros)

        let estimate = Estimate(
            offsetMicros: smoothedOffset,
            rttMicros: smoothedRTT,
            lastSampleAt: receivedAt
        )
        state.estimate = estimate
        state.pendingRequestID = nil
        peers[peerID] = state
        return estimate
    }

    mutating func recordStatus(_ status: TimeSyncStatus) {
        lastStatus = status
    }

    mutating func recordAdjustment(_ micros: Int64) {
        lastAppliedAdjustmentMicros = micros
    }

    func bestEstimate() -> (NetworkPeerID, Estimate)? {
        let candidates = peers.compactMap { entry -> (NetworkPeerID, Estimate)? in
            guard entry.value.allowsAdjustment, let estimate = entry.value.estimate else { return nil }
            return (entry.key, estimate)
        }

        return candidates.min { lhs, rhs in
            lhs.1.rttMicros < rhs.1.rttMicros
        }
    }

    func driftWarningMagnitude() -> SimTime? {
        guard let (_, estimate) = bestEstimate() else { return nil }
        let magnitude = abs(estimate.offsetMicros)
        guard magnitude >= Double(config.driftWarningThreshold.rawValue) else { return nil }
        return SimTime(rawValue: UInt64(magnitude))
    }

    func pacingAdjustment(fixedDelta: SimTime, isAuthoritativeHost: Bool) -> Int64 {
        guard !isAuthoritativeHost, let (_, estimate) = bestEstimate() else { return 0 }
        let magnitude = abs(estimate.offsetMicros)
        if magnitude < Double(config.deadband.rawValue) {
            return 0
        }

        let raw = estimate.offsetMicros * config.adjustmentGain
        let capped = min(
            Double(config.maxAdjustmentPerFrame.rawValue),
            abs(raw)
        )
        let signed = raw >= 0 ? capped : -capped
        return Int64(signed.rounded())
    }

    func status(using lookup: (NetworkPeerID) -> NetworkPeer?) -> TimeSyncStatus? {
        guard let (peerID, estimate) = bestEstimate() else { return lastStatus }
        return TimeSyncStatus(
            peer: lookup(peerID),
            offsetMicros: Int64(estimate.offsetMicros.rounded()),
            estimatedRTTMicros: UInt64(estimate.rttMicros.rounded()),
            driftWarning: abs(estimate.offsetMicros) >= Double(config.driftWarningThreshold.rawValue),
            lastUpdatedAt: estimate.lastSampleAt,
            lastAppliedAdjustmentMicros: lastAppliedAdjustmentMicros
        )
    }

    var driftThreshold: SimTime {
        config.driftWarningThreshold
    }

    var maxPacingAdjustment: SimTime {
        config.maxAdjustmentPerFrame
    }

    private func smooth(_ previous: Double?, _ newValue: Double) -> Double {
        guard let previous else { return newValue }
        return (1 - config.smoothingFactor) * previous + config.smoothingFactor * newValue
    }
}

/// Lightweight status snapshot surfaced via diagnostics for UI overlays.
struct TimeSyncStatus: Sendable, Equatable {
    var peer: NetworkPeer?
    var offsetMicros: Int64?
    var estimatedRTTMicros: UInt64?
    var driftWarning: Bool
    var lastUpdatedAt: SimTime?
    var lastAppliedAdjustmentMicros: Int64
}
