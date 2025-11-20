import NumenCore

public struct DeltaCompressionMetrics: Sendable, Equatable {
    public var beforeBytes: Int
    public var afterBytes: Int

    public init(beforeBytes: Int, afterBytes: Int) {
        self.beforeBytes = max(beforeBytes, 0)
        self.afterBytes = max(afterBytes, 0)
    }

    public var savingsBytes: Int {
        max(beforeBytes - afterBytes, 0)
    }

    public var reductionRatio: Double {
        guard beforeBytes > 0 else { return 1.0 }
        return Double(afterBytes) / Double(beforeBytes)
    }
}

public enum DeltaBaselineTrackerError: Error, Equatable {
    case missingPeer(PlayerID)
    case outOfOrderDelta(expected: Tick, actual: Tick)
}

public struct DeltaBaselineTracker: Sendable {
    public enum DivergenceReason: Sendable, Equatable {
        case missingBaseline
        case tickMismatch(expected: Tick, actual: Tick)
    }

    public enum Decision: Sendable, Equatable {
        case needsBootstrap(DivergenceReason)
        case delta(baseline: WorldSnapshot)
    }

    public struct PeerState: Sendable, Equatable {
        public var peer: PlayerID
        public var acknowledgedSnapshot: WorldSnapshot
        public var divergenceCount: Int
        public var totalBeforeBytes: Int
        public var totalAfterBytes: Int
        public var compressionSamples: Int
        public var lastCompression: DeltaCompressionMetrics?

        public init(peer: PlayerID, snapshot: WorldSnapshot) {
            self.peer = peer
            self.acknowledgedSnapshot = snapshot
            self.divergenceCount = 0
            self.totalBeforeBytes = 0
            self.totalAfterBytes = 0
            self.compressionSamples = 0
            self.lastCompression = nil
        }

        public var averageReductionRatio: Double? {
            guard compressionSamples > 0, totalBeforeBytes > 0 else { return nil }
            return 1.0 - (Double(totalAfterBytes) / Double(totalBeforeBytes))
        }
    }

    private var peers: [PlayerID: PeerState]

    public init() {
        self.peers = [:]
    }

    public mutating func acknowledgeSnapshot(_ snapshot: WorldSnapshot, for peer: PlayerID) {
        var state = peers[peer] ?? PeerState(peer: peer, snapshot: snapshot)
        state.acknowledgedSnapshot = snapshot
        peers[peer] = state
    }

    public mutating func acknowledgeDelta(_ delta: DeltaUpdate, for peer: PlayerID) throws {
        guard var state = peers[peer] else {
            throw DeltaBaselineTrackerError.missingPeer(peer)
        }
        guard state.acknowledgedSnapshot.tick <= delta.tick else {
            throw DeltaBaselineTrackerError.outOfOrderDelta(
                expected: state.acknowledgedSnapshot.tick,
                actual: delta.tick
            )
        }
        state.acknowledgedSnapshot.apply(delta)
        peers[peer] = state
    }

    public mutating func removePeer(_ peer: PlayerID) {
        peers.removeValue(forKey: peer)
    }

    public mutating func markDivergence(for peer: PlayerID) {
        guard var state = peers[peer] else { return }
        state.divergenceCount &+= 1
        peers[peer] = state
    }

    public mutating func recordCompressionMetrics(_ metrics: DeltaCompressionMetrics, for peer: PlayerID) {
        guard var state = peers[peer] else { return }
        state.lastCompression = metrics
        state.totalBeforeBytes &+= metrics.beforeBytes
        state.totalAfterBytes &+= metrics.afterBytes
        state.compressionSamples &+= 1
        peers[peer] = state
    }

    public func state(for peer: PlayerID) -> PeerState? {
        peers[peer]
    }

    public mutating func decision(for peer: PlayerID, expectingBaselineTick tick: Tick) -> Decision {
        guard var state = peers[peer] else {
            return .needsBootstrap(.missingBaseline)
        }
        guard state.acknowledgedSnapshot.tick == tick else {
            state.divergenceCount &+= 1
            peers[peer] = state
            return .needsBootstrap(.tickMismatch(expected: tick, actual: state.acknowledgedSnapshot.tick))
        }
        peers[peer] = state
        return .delta(baseline: state.acknowledgedSnapshot)
    }
}
