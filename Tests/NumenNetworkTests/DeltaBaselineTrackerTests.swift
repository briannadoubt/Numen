import NumenCore
import Testing
@testable import NumenNetwork

@Test func trackerRequiresBootstrapBeforeDeltas() async throws {
    var tracker = DeltaBaselineTracker()
    let peer = PlayerID(rawValue: 1)
    switch tracker.decision(for: peer, expectingBaselineTick: Tick(rawValue: 10)) {
    case .needsBootstrap(let reason):
        #expect(reason == .missingBaseline)
    default:
        Issue.record("Expected bootstrap decision when baseline missing")
    }
}

@Test func trackerServesBaselinesWhenAcksArrive() async throws {
    var tracker = DeltaBaselineTracker()
    let peer = PlayerID(rawValue: 2)
    let snapshot = makeSnapshot(tick: Tick(rawValue: 120))
    tracker.acknowledgeSnapshot(snapshot, for: peer)

    switch tracker.decision(for: peer, expectingBaselineTick: snapshot.tick) {
    case .delta(let baseline):
        #expect(baseline.tick == snapshot.tick)
    default:
        Issue.record("Expected delta decision once baseline recorded")
    }
}

@Test func trackerDetectsTickMismatchesAndCountsDivergence() async throws {
    var tracker = DeltaBaselineTracker()
    let peer = PlayerID(rawValue: 3)
    let snapshot = makeSnapshot(tick: Tick(rawValue: 200))
    tracker.acknowledgeSnapshot(snapshot, for: peer)

    switch tracker.decision(for: peer, expectingBaselineTick: Tick(rawValue: 199)) {
    case .needsBootstrap(let reason):
        if case let .tickMismatch(expected, actual) = reason {
            #expect(expected == Tick(rawValue: 199))
            #expect(actual == snapshot.tick)
        } else {
            Issue.record("Expected tick mismatch reason")
        }
    default:
        Issue.record("Expected bootstrap decision on mismatch")
    }

    let state = tracker.state(for: peer)
    #expect(state?.divergenceCount == 1)
}

@Test func trackerAppliesAcknowledgedDeltas() async throws {
    var tracker = DeltaBaselineTracker()
    let peer = PlayerID(rawValue: 4)
    let baselineTick = Tick(rawValue: 300)
    tracker.acknowledgeSnapshot(makeSnapshot(tick: baselineTick), for: peer)

    let delta = makeDelta(tick: baselineTick.advanced(by: 1))
    try tracker.acknowledgeDelta(delta, for: peer)

    let state = try #require(tracker.state(for: peer))
    #expect(state.acknowledgedSnapshot.tick == delta.tick)
}

@Test func trackerAggregatesCompressionMetrics() async throws {
    var tracker = DeltaBaselineTracker()
    let peer = PlayerID(rawValue: 5)
    tracker.acknowledgeSnapshot(makeSnapshot(tick: Tick(rawValue: 10)), for: peer)

    tracker.recordCompressionMetrics(DeltaCompressionMetrics(beforeBytes: 120, afterBytes: 60), for: peer)
    tracker.recordCompressionMetrics(DeltaCompressionMetrics(beforeBytes: 80, afterBytes: 40), for: peer)

    let state = try #require(tracker.state(for: peer))
    #expect(state.lastCompression?.afterBytes == 40)
    #expect(state.compressionSamples == 2)
    if let average = state.averageReductionRatio {
        #expect(average > 0)
    } else {
        Issue.record("Expected rolling average after recording metrics")
    }
}
