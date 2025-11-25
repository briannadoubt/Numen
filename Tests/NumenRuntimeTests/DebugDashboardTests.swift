import Foundation
import Testing
@testable import NumenRuntime
@testable import NumenCore
@testable import NumenNetwork
@testable import NumenSimulation

@MainActor
@Test func dashboardAggregatesFramesAndDiagnostics() async throws {
    let recorder = DebugDashboardRecorder(isEnabled: true, maxSnapshots: 8, maxTimelineSamples: 8)
    let hooks = await recorder.mergedHooks()

    let snapshot = WorldSnapshot(
        tick: Tick(rawValue: 9),
        timestamp: SimTime.seconds(0.3),
        version: WorldSnapshot.initialVersion,
        entities: [
            WorldSnapshot.EntityState(
                entity: EntityID(rawValue: 1),
                components: [
                    WorldSnapshot.ComponentState(
                        identifier: ComponentIdentifier(rawValue: "transform"),
                        payload: .init(bytes: [1, 2, 3])
                    )
                ]
            )
        ]
    )

    let frame = RendererFrame(
        snapshot: snapshot,
        delta: nil,
        reason: .manual("ui"),
        metrics: SnapshotDeltaGenerator.SnapshotMetrics(snapshot: snapshot),
        deltaMetrics: nil,
        predictionWindow: nil,
        provenance: .authoritative
    )

    hooks.renderer.onFrame?(frame)

    let networking = NumenEngine.SubsystemStatus.Networking(
        authorityMode: .singlePlayer,
        autoConnect: false,
        supportsPeerToPeerFallback: false,
        endpoints: [],
        connections: [
            .init(
                role: .commands,
                remotePeer: NetworkPeer(label: "loopback"),
                playerID: nil,
                state: .connected(peer: NetworkPeer(label: "loopback")),
                queuedCommands: 0,
                lastAckedTick: Tick(rawValue: 8),
                lastSnapshotTick: Tick(rawValue: 7),
                lastCommandSequence: 1,
                bytesSentThisTick: 32,
                snapshotBudgetBytes: 512,
                lastCompressionRatio: 0.5,
                timeSyncOffsetMicros: 1_000,
                timeSyncRTTMicros: 2_000,
                timeSyncDriftWarning: false,
                diagnostics: NetworkConnectionDiagnostics(
                    peer: NetworkPeer(label: "loopback"),
                    role: .commands,
                    latencyP50Millis: 2.0,
                    latencyP95Millis: 5.5,
                    jitterMillis: 0.5,
                    packetLoss: 0.01,
                    inFlightPackets: 0,
                    samples: 1,
                    latencyHistogram: [],
                    lastLatencyMillis: 5.5,
                    driftMicros: nil,
                    driftWarning: false
                )
            )
        ],
        timeSync: nil,
        diagnosticAlerts: []
    )

    let diagnostics = RuntimeDiagnosticsSnapshot(
        loopSample: RuntimeLoopSample(
            frameIndex: 1,
            hostDelta: SimTime.seconds(0.016),
            targetDelta: SimTime.seconds(0.016),
            processedTicks: 1,
            phases: [.dispatchRenderer(lastTick: Tick(rawValue: 9))],
            overrunBy: nil,
            suggestedSleep: nil,
            lagAfterFrame: SimTime.seconds(0.0),
            warnings: []
        ),
        status: NumenEngine.SubsystemStatus(
            simulation: .init(
                tickRate: 60,
                interpolationDelayTicks: 2,
                currentTick: Tick(rawValue: 9),
                lag: SimTime.seconds(0)
            ),
            networking: networking,
            renderer: .init(
                isRendererEnabled: true,
                callbackDispatch: .automatic,
                automaticallyCreatesDefaultScene: true,
                hookIdentifier: nil,
                despawnGraceTicks: 2,
                state: .attached
            )
        ),
        lastTick: Tick(rawValue: 9)
    )

    hooks.diagnostics.onSnapshot?(diagnostics)

    let latest = await recorder.waitForState { state in
        state.entities.isEmpty == false && state.snapshots.isEmpty == false && state.network.isEmpty == false
    }

    #expect(latest?.entities.count == 1)
    #expect(latest?.snapshots.count == 1)
    #expect(latest?.network.first?.latencyP95Millis == 5.5)
    #expect(latest?.timeline.first?.frameIndex == 1)
}

@MainActor
@Test func dashboardRespectsEnableToggle() async throws {
    let recorder = DebugDashboardRecorder(isEnabled: false, maxSnapshots: 2, maxTimelineSamples: 2)
    let hooks = await recorder.mergedHooks()

    let snapshot = WorldSnapshot(
        tick: Tick(rawValue: 1),
        timestamp: SimTime.seconds(0.1),
        version: WorldSnapshot.initialVersion,
        entities: []
    )

    let frame = RendererFrame(
        snapshot: snapshot,
        delta: nil,
        reason: .manual("off"),
        metrics: SnapshotDeltaGenerator.SnapshotMetrics(snapshot: snapshot),
        deltaMetrics: nil,
        predictionWindow: nil,
        provenance: .authoritative
    )

    hooks.renderer.onFrame?(frame)
    let before = await recorder.waitForState { !$0.snapshots.isEmpty }
    #expect(before == nil)

    await recorder.setEnabled(true)
    hooks.renderer.onFrame?(frame)
    let after = await recorder.waitForState { !$0.snapshots.isEmpty }
    #expect(after?.snapshots.count == 1)
}
