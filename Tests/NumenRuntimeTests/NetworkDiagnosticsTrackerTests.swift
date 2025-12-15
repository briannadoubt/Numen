import Foundation
import NumenCore
import NumenNetwork
import Testing
@testable import NumenRuntime

actor TransportDiagnosticsRecorder {
    private var events: [TransportDiagnosticsEvent] = []

    func append(_ event: TransportDiagnosticsEvent) {
        events.append(event)
    }

    func snapshot() -> [TransportDiagnosticsEvent] {
        events
    }
}

@Test func trackerRaisesAlertsForLatencyLossAndDrift() async throws {
    let peer = NetworkPeer(label: "latency-peer")
    var tracker = NetworkDiagnosticsTracker(
        configuration: .init(
            historyDepth: 8,
            histogramBucketsMillis: [10, 20, 40],
            latencyWarningMillis: 15,
            jitterWarningMillis: 5,
            packetLossWarning: 0.2,
            driftWarningMicros: 10_000
        )
    )

    tracker.record(.scheduled(peer: peer, channel: .commands, delay: .milliseconds(5), byteCount: 32), role: .commands)
    tracker.record(.delivered(peer: peer, channel: .commands, latency: .milliseconds(30), byteCount: 32), role: .commands)
    tracker.record(.delivered(peer: peer, channel: .commands, latency: .milliseconds(40), byteCount: 32), role: .commands)
    tracker.record(.dropped(peer: peer, channel: .commands, reason: .simulatedLoss), role: .commands)

    tracker.recordLatencySample(
        NetworkLatencyEvent(peer: peer, sample: LatencySample(localSentAt: .seconds(0.001), remoteReceivedAt: .seconds(0.002), remoteSentAt: .seconds(0.002), localReceivedAt: .seconds(0.003))),
        role: .commands
    )

    tracker.recordDrift(
        TimeSyncStatus(
            peer: peer,
            offsetMicros: 12_500,
            estimatedRTTMicros: 3_000,
            driftWarning: true,
            lastUpdatedAt: .seconds(0.1),
            lastAppliedAdjustmentMicros: 500
        )
    )

    let snapshot = tracker.snapshot()
    let key = NetworkDiagnosticsSnapshot.ConnectionKey(peerID: peer.id, role: .commands)
    guard let connection = snapshot.connections[key] else {
        Issue.record("Expected diagnostics for peer")
        return
    }

    #expect((connection.latencyP95Millis ?? 0) >= 30)
    #expect(connection.packetLoss >= 0.2)
    #expect(connection.driftWarning)
    #expect(!connection.latencyHistogram.isEmpty)
    #expect(snapshot.alerts.contains { alert in
        guard alert.peer == peer else { return false }
        switch alert.reason {
        case .latency, .packetLoss, .drift: return true
        default: return false
        }
    })
}

@Test func inProcessDiagnosticsFeedTracker() async throws {
    let behavior = InProcessNetworkTransport.Behavior(
        baseLatency: .milliseconds(50),
        jitter: .milliseconds(20),
        dropRate: 0.4,
        bandwidthLimitBytesPerSecond: nil,
        ordering: .preserve,
        randomSeed: 99
    )

    let hostPeer = NetworkPeer(label: "host")
    let clientPeer = NetworkPeer(label: "client")

    let (host, client) = await InProcessNetworkTransport.makePair(
        hostConfiguration: .init(role: .host, localPeer: hostPeer),
        clientConfiguration: .init(role: .client, localPeer: clientPeer),
        hostBehavior: behavior,
        clientBehavior: behavior
    )

    await host.setEventHandler { _ in }
    await client.setEventHandler { _ in }

    let diagnosticsRecorder = TransportDiagnosticsRecorder()
    await host.setDiagnosticsHandler { event in await diagnosticsRecorder.append(event) }

    await host.connect()
    await client.connect()

    let packet = NetworkPacket(channel: .commands, payload: Data([0x1, 0x2, 0x3, 0x4]))
    for _ in 0..<12 {
        try? await host.send(packet)
    }

    try? await Task.sleep(for: .milliseconds(200))

    let events = await diagnosticsRecorder.snapshot()
    var tracker = NetworkDiagnosticsTracker(configuration: .init(latencyWarningMillis: 40, jitterWarningMillis: 10, packetLossWarning: 0.1))
    events.forEach { tracker.record($0, role: .commands) }

    let snapshot = tracker.snapshot()
    let key = NetworkDiagnosticsSnapshot.ConnectionKey(peerID: clientPeer.id, role: .commands)
    guard let connection = snapshot.connections[key] ?? snapshot.connections.values.first else {
        Issue.record("Expected connection diagnostics from in-process transport")
        return
    }

    #expect(connection.samples > 0)
    #expect(connection.latencyHistogram.reduce(0, { $0 + $1.count }) >= connection.samples)
    #expect(snapshot.alerts.contains { alert in
        switch alert.reason {
        case .latency, .packetLoss: return true
        default: return false
        }
    })
}

@Test func removingPeerClearsDiagnostics() async throws {
    let peer = NetworkPeer(label: "to-drop")
    var tracker = NetworkDiagnosticsTracker(configuration: .init(historyDepth: 4, latencyWarningMillis: 10))

    tracker.record(.delivered(peer: peer, channel: .commands, latency: .milliseconds(12), byteCount: 1), role: .commands)
    let key = NetworkDiagnosticsSnapshot.ConnectionKey(peerID: peer.id, role: .commands)
    #expect(tracker.snapshot().connections[key] != nil)

    tracker.remove(peer.id)
    let cleared = tracker.snapshot()
    #expect(cleared.connections[key] == nil)
    #expect(cleared.alerts.isEmpty)
}

@Test func latencyCircularBufferRespectsCapacity() async throws {
    let peer = NetworkPeer(label: "buffer-test")
    let historyDepth = 8
    var tracker = NetworkDiagnosticsTracker(
        configuration: .init(historyDepth: historyDepth, latencyWarningMillis: 1000)
    )

    // Add more samples than the history depth
    for i in 0..<20 {
        tracker.record(
            .delivered(peer: peer, channel: .commands, latency: .milliseconds(10 + i), byteCount: 1),
            role: .commands
        )
    }

    let snapshot = tracker.snapshot()
    let key = NetworkDiagnosticsSnapshot.ConnectionKey(peerID: peer.id, role: .commands)
    guard let connection = snapshot.connections[key] else {
        Issue.record("Expected connection diagnostics")
        return
    }

    // Should have exactly historyDepth samples, not more
    #expect(connection.samples == historyDepth)

    // The most recent samples should be retained (values 22-29ms for i=12..19)
    // P50 should be around 25-26ms (middle of 22-29)
    if let p50 = connection.latencyP50Millis {
        #expect(p50 >= 20, "P50 should reflect recent samples, got \(p50)")
        #expect(p50 <= 30, "P50 should reflect recent samples, got \(p50)")
    }
}

@Test func latencyCircularBufferDoesNotGrowUnbounded() async throws {
    let peer = NetworkPeer(label: "growth-test")
    let historyDepth = 16
    var tracker = NetworkDiagnosticsTracker(
        configuration: .init(historyDepth: historyDepth, latencyWarningMillis: 1000)
    )

    // Simulate many packets over time - this would have caused O(n) removeFirst before
    for _ in 0..<1000 {
        tracker.record(
            .delivered(peer: peer, channel: .commands, latency: .milliseconds(15), byteCount: 1),
            role: .commands
        )
    }

    let snapshot = tracker.snapshot()
    let key = NetworkDiagnosticsSnapshot.ConnectionKey(peerID: peer.id, role: .commands)
    guard let connection = snapshot.connections[key] else {
        Issue.record("Expected connection diagnostics")
        return
    }

    // Should still be bounded by historyDepth
    #expect(connection.samples == historyDepth)
}
