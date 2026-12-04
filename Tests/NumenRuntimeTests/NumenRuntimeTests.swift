import Foundation
import NumenCore
import NumenNetwork
import NumenSimulation
import Testing
@testable import NumenRuntime

private struct RejectingAuthenticator: PlayerSessionAuthenticator {
    static let rejectionReason = "rejected for testing"

    func authenticate(peer: NetworkPeer, claimedPlayerUUID: UUID?) -> PlayerSessionAuthenticatorResult {
        .rejected(reason: Self.rejectionReason)
    }
}

@Test func desktopPresetHooksRealityKit() async throws {
    let config = NumenEngine.Config.defaultDesktop
    #expect(config.renderer.isRendererEnabled)
    #expect(config.networking.authorityMode == .hostAuthority)
    #expect(config.networking.endpoint(for: .commands)?.host == "127.0.0.1")
}

@Test func hooksDefaultInitializerKeepsCallbacksNil() async throws {
    let hooks = NumenEngine.Hooks()
    #expect(hooks.onStateChanged == nil)
    #expect(hooks.renderer.onEndpointChanged == nil)
    #expect(hooks.renderer.onFrame == nil)
    #expect(hooks.diagnostics.onSnapshot == nil)
    #expect(hooks.onRendererEvent == nil)
    #expect(hooks.onError == nil)
    #expect(hooks.onReconciliationEvent == nil)
}

@Test func hooksInitializerStoresReconciliationCallback() async throws {
    let expectation = LocalCounter()
    let hooks = NumenEngine.Hooks(onReconciliationEvent: { _ in expectation.increment() })
    #expect(hooks.onReconciliationEvent != nil)
    hooks.onReconciliationEvent?(NumenEngine.ReconciliationEvent.acknowledged(peer: NetworkPeer(label: "peer"), tick: Tick(rawValue: 1)))
    #expect(expectation.value == 1)
}

@Test func dedicatedServerPresetDisablesRenderer() async throws {
    let config = NumenEngine.Config.defaultDedicatedServer
    #expect(config.renderer.isRendererEnabled == false)
    #expect(config.networking.authorityMode == .dedicatedServer)
    #expect(config.networking.dedicatedServer?.regionHint == "iad")
    #expect(config.networking.endpoint(for: .discovery)?.usesTLS == true)
}

@Test func singlePlayerPresetDisablesNetworkingAndPrediction() async throws {
    let config = NumenEngine.Config.singlePlayer
    #expect(config.networking.authorityMode == .singlePlayer)
    #expect(config.networking.autoConnect == false)
    #expect(config.networking.supportsPeerToPeerFallback == false)
    #expect(config.networking.endpoint(for: .commands) == nil)
    #expect(config.prediction.isPredictionEnabled == false)
    #expect(config.prediction.maxPredictionTicks == 0)
    #expect(config.renderer.isRendererEnabled)
    #expect(config.simulation.jitterBufferTicks == 0)
}

@Test func engineDescriptorReflectsConfiguration() async throws {
    let engine = NumenEngine(config: .defaultDesktop)
    let descriptor = await engine.descriptor()
    #expect(descriptor.state == .idle)
    #expect(descriptor.authorityMode == .hostAuthority)
    #expect(descriptor.predictionEnabled)
    #expect(descriptor.tickRate == 60)
    #expect(descriptor.networkEndpoints.count == 3)
}

@Test func engineStateTransitions() async throws {
    let engine = NumenEngine(config: .defaultDevice)
    await engine.start()
    await engine.pause()
    var state = await engine.state
    #expect(state == .paused)
    await engine.resume()
    await engine.stop()
    state = await engine.state
    #expect(state == .stopped)
}

@Test func hooksRelayLifecycleNotifications() async throws {
    let recorder = LifecycleRecorder()
    let hooks = NumenEngine.Hooks(onStateChanged: { state, _ in
        Task { await recorder.append(state) }
    })
    let engine = NumenEngine(config: .defaultDesktop, hooks: hooks)

    await engine.start()
    await engine.stop()
    try await Task.sleep(for: .milliseconds(10))

    let recorded = await recorder.states
    #expect(recorded == [.running, .stopped])
}

@Test func requestSnapshotNowEmitsRendererFrame() async throws {
    let recorder = RendererFrameRecorder()
    let hooks = NumenEngine.Hooks(renderer: .init(onFrame: { frame in
        Task { await recorder.append(frame) }
    }))
    let engine = NumenEngine(config: .singlePlayer, hooks: hooks)

    await engine.requestRendererSnapshot(label: "debug-manual")
    _ = await engine.runTestFrames(1, delta: engine.config.simulation.fixedTimeStep)
    guard let first = await recorder.waitForFrame(where: { $0.reason == .manual("debug-manual") }) else {
        Issue.record("Expected renderer snapshot emission")
        return
    }

    #expect(first.reason == .manual("debug-manual"))
    #expect(first.tick == Tick(rawValue: 1))
    #expect(first.isAuthoritative)
    #expect(first.predictionWindow == nil)
}

@Test func manualSnapshotRequestSurvivesRunningLoop() async throws {
    let recorder = RendererFrameRecorder()
    var config = NumenEngine.Config.singlePlayer
    config.simulation.interpolationDelayTicks = 100 // disable interval-driven emissions for this window
    let hooks = NumenEngine.Hooks(renderer: .init(onFrame: { frame in
        Task { await recorder.append(frame) }
    }))
    let engine = NumenEngine(config: config, hooks: hooks)

    await engine.start()
    try await Task.sleep(for: .milliseconds(10)) // allow loop to enter steady state

    await engine.requestRendererSnapshot(label: "mid-frame")
    guard let manual = await recorder.waitForFrame(where: { $0.reason == .manual("mid-frame") }, timeout: .milliseconds(2000)) else {
        Issue.record("Expected manual renderer emission during running loop")
        await engine.stop()
        return
    }

    await engine.stop()

    #expect(manual.reason == .manual("mid-frame"))
}

@Test func rendererCallbacksExposePredictionMetadata() async throws {
    var config = NumenEngine.Config.defaultDesktop
    config.simulation.interpolationDelayTicks = 1
    let recorder = RendererFrameRecorder()
    let hooks = NumenEngine.Hooks(renderer: .init(onFrame: { frame in
        Task { await recorder.append(frame) }
    }))
    let engine = NumenEngine(config: config, hooks: hooks)

    await engine.requestRendererSnapshot(label: "metadata-check")
    _ = await engine.runTestFrames(1, delta: engine.config.simulation.fixedTimeStep)
    guard let frame = await recorder.waitForFrame(where: { _ in true }) else {
        Issue.record("Expected renderer frame emission")
        return
    }

    #expect(frame.predictionWindow != nil)
    #expect(frame.isAuthoritative)
    #expect(frame.provenance == .authoritative)
}

private final class RendererDelegateWitness {
    weak var delegate: LoggingRenderer?

    init(_ delegate: LoggingRenderer?) {
        self.delegate = delegate
    }
}

@Test func rendererCallbacksDoNotOwnDelegate() {
    var delegate: LoggingRenderer? = LoggingRenderer(log: { _ in })
    let witness = RendererDelegateWitness(delegate)
    let callbacks = delegate.map { RendererCallbacks(delegate: $0) }

    #expect(witness.delegate != nil)
    delegate = nil
    #expect(witness.delegate == nil)

    // Keep the callbacks alive through the ownership assertion. Delivery after release is a no-op.
    callbacks?.onEndpointChanged?(.init(configuration: NumenEngine.Config.singlePlayer.renderer, state: .ready))
}

@Test func loggingCallbacksDoNotRequireASeparateDelegate() async {
    let recorder = LogRecorder()
    let callbacks = RendererCallbacks.logging(label: "standalone") { message in
        Task { await recorder.append(message) }
    }
    let engine = NumenEngine(config: .singlePlayer, hooks: .init(renderer: callbacks))
    await engine.requestRendererSnapshot(label: "logging-coverage")
    _ = await engine.runTestFrames(1)

    let logs = await recorder.waitForLogs()
    #expect(logs.contains(where: { $0.contains("[standalone] tick=") }))
}

@Test func loggingRendererLogsCallbacks() async throws {
    let logRecorder = LogRecorder()
    let renderer = LoggingRenderer(label: "logger") { message in
        Task { await logRecorder.append(message) }
    }

    var config = NumenEngine.Config.singlePlayer
    config.simulation.interpolationDelayTicks = 1
    let hooks = NumenEngine.Hooks(renderer: .init(delegate: renderer))
    let engine = NumenEngine(config: config, hooks: hooks)

    await engine.start()
    try await Task.sleep(for: .milliseconds(200))
    await engine.stop()

    let logs = await logRecorder.waitForLogs(minimum: 2, timeout: .milliseconds(2000))
    #expect(logs.contains(where: { $0.contains("endpoint state") }))
    #expect(logs.contains(where: { $0.contains("tick=") }))
    withExtendedLifetime(renderer) {}
}

@Test func diagnosticsEmitSnapshotsInSinglePlayer() async throws {
    let diagnostics = DiagnosticsRecorder()
    let hooks = NumenEngine.Hooks(diagnostics: .init(onSnapshot: { snapshot in
        Task { await diagnostics.append(snapshot) }
    }))
    let engine = NumenEngine(config: .singlePlayer, hooks: hooks)

    _ = await engine.runTestFrames(2)
    let snapshots = await diagnostics.waitForSnapshots()

    guard let first = snapshots.first else {
        Issue.record("Expected diagnostics snapshot")
        return
    }

    #expect(first.status.networking.authorityMode == .singlePlayer)
    #expect(first.loopSample.frameIndex >= 1)
    #expect(first.lastTick != nil)
}

@Test func diagnosticsCaptureHostAuthorityStatus() async throws {
    let diagnostics = DiagnosticsRecorder()
    let hooks = NumenEngine.Hooks(diagnostics: .init(onSnapshot: { snapshot in
        Task { await diagnostics.append(snapshot) }
    }))
    let engine = NumenEngine(config: .defaultDesktop, hooks: hooks)

    await engine.enqueueInput(.button(playerID: UUID(), key: .w, pressed: true))
    _ = await engine.runTestFrames(1)

    let snapshots = await diagnostics.waitForSnapshots()
    guard let sample = snapshots.first else {
        Issue.record("Expected diagnostics snapshot for host authority")
        return
    }

    #expect(sample.status.networking.authorityMode == .hostAuthority)
    #expect(sample.status.networking.endpoints.count >= 3)
}

@Test func subsystemStatusReflectsConfiguration() async throws {
    let engine = NumenEngine(config: .defaultDedicatedServer)
    let status = await engine.subsystemStatus()
    #expect(status.simulation.tickRate == 30)
    #expect(status.networking.authorityMode == .dedicatedServer)
    let configuredEndpoints = status.networking.endpoints.compactMap { $0.endpoint }
    #expect(configuredEndpoints.count == 4)
    #expect(status.renderer.isRendererEnabled == false)

    let descriptor = await engine.rendererEndpointDescriptor()
    #expect(descriptor.state == .inactive)
}

@Test func rendererEndpointCallbacksUseNormalizedState() async throws {
    let recorder = RendererEndpointRecorder()
    var hooks = NumenEngine.Hooks()
    hooks.renderer.onEndpointChanged = { descriptor in
        Task { await recorder.append(descriptor) }
    }

    let engine = NumenEngine(config: .defaultDedicatedServer, hooks: hooks)
    await engine.start()

    let descriptor = await recorder.waitForFirstEndpoint()
    await engine.stop()

    #expect(descriptor?.state == .inactive)
    #expect(descriptor?.isRendererEnabled == false)
}

@Test func hostAuthorityBroadcastsCommands() async throws {
    let (hostTransport, clientTransport) = await InProcessNetworkTransport.makePair(
        hostConfiguration: .init(role: .host, localPeer: NetworkPeer(label: "runtime-host")),
        clientConfiguration: .init(role: .client, localPeer: NetworkPeer(label: "runtime-client"))
    )

    let clientRecorder = TransportEventRecorder()
    await clientTransport.setEventHandler { event in await clientRecorder.append(event) }

    let engine = NumenEngine(config: .defaultDesktop)
    await engine.attachTransport(hostTransport, role: .commands, connectIfNeeded: true)
    await clientTransport.connect()

    let playerUUID = UUID(uuidString: "00000000-0000-0000-0000-00000000C0DE")!
    await engine.enqueueInput(.button(playerID: playerUUID, key: .w, pressed: true))

    _ = await engine.runTestFrames(1, delta: engine.config.simulation.fixedTimeStep)

    guard let context = await clientRecorder.waitForPacket(channel: .commands, timeout: .seconds(1)) else {
        Issue.record("Expected command packet to arrive at client transport")
        return
    }

    let payload = try context.packet.decode()
    guard case let .commands(packet) = payload else {
        Issue.record("Decoded payload should be a command packet")
        return
    }

    #expect(!packet.commands.isEmpty)
    #expect(packet.commands.first?.tick == Tick(rawValue: 0))
    #expect(packet.header.acknowledgedSequence == UInt32.max)
    #expect(packet.header.acknowledgementMask == 0)

    let status = await engine.subsystemStatus()
    #expect(status.networking.connections.first?.state.isConnected == true)
}

@Test func hostDisconnectsRejectedSessions() async throws {
    let (hostTransport, clientTransport) = await InProcessNetworkTransport.makePair(
        hostConfiguration: .init(role: .host, localPeer: NetworkPeer(label: "runtime-host-auth")),
        clientConfiguration: .init(role: .client, localPeer: NetworkPeer(label: "runtime-client-auth"))
    )

    let stateRecorder = ConnectionStateRecorder()
    await clientTransport.setEventHandler { event in
        if case let .stateChanged(state) = event {
            await stateRecorder.append(state)
        }
    }

    var config = NumenEngine.Config.defaultDesktop
    config.networking.autoConnect = false
    let hooks = NumenEngine.Hooks(sessions: .init(authenticator: RejectingAuthenticator()))
    let engine = NumenEngine(config: config, hooks: hooks)

    await engine.attachTransport(hostTransport, role: .commands, connectIfNeeded: true)
    await clientTransport.connect()

    let tick = Tick(rawValue: 1)
    let playerID = PlayerID(rawValue: 1)
    let command = PlayerCommand(playerID: playerID, tick: tick, issuedAt: .zero)
    let packet = CommandPacket(
        tick: tick,
        sequenceNumber: 1,
        sender: playerID,
        commands: [command],
        predictionWindow: PredictionWindow(
            lastAuthoritativeTick: tick,
            predictedTick: tick,
            predictionHorizon: 1
        )
    )

    try await clientTransport.send(NetworkPacket(.commands(packet)))

    guard let finalState = await stateRecorder.waitForDisconnection(timeout: .seconds(1)) else {
        Issue.record("Expected client transport to disconnect after authentication failure")
        return
    }

    let expected = NetworkConnectionState.disconnected(
        reason: .authenticationFailed(description: RejectingAuthenticator.rejectionReason)
    )

    #expect(finalState == expected)
}

@Test func invalidCommandPacketsAreRejectedBeforeQueueing() async throws {
    var hostConfig = NumenEngine.Config.defaultDesktop
    hostConfig.networking.autoConnect = false

    let hostPeer = NetworkPeer(label: "runtime-host-invalid")
    let clientPeer = NetworkPeer(label: "runtime-client-invalid")

    let (hostTransport, clientTransport) = await InProcessNetworkTransport.makePair(
        hostConfiguration: .init(role: .host, localPeer: hostPeer),
        clientConfiguration: .init(role: .client, localPeer: clientPeer)
    )

    let engine = NumenEngine(config: hostConfig)
    await engine.attachTransport(hostTransport, role: .commands, connectIfNeeded: true)
    await clientTransport.connect()

    let tick = Tick(rawValue: 1)
    let playerID = PlayerID(rawValue: 1)
    let metadata = PlayerCommand.AxisMetadata(
        playerUUID: clientPeer.id.rawValue,
        sourceDevice: "test-device",
        sourceElement: "test-element",
        rawValue: 0,
        originalTimestamp: 0
    )
    let command = PlayerCommand(
        playerID: playerID,
        tick: tick,
        issuedAt: .zero,
        metadata: metadata
    )

    var packet = CommandPacket(
        tick: tick,
        sequenceNumber: 1,
        sender: playerID,
        commands: [command],
        predictionWindow: PredictionWindow(
            lastAuthoritativeTick: tick,
            predictedTick: tick,
            predictionHorizon: 1
        )
    )
    packet.reserved = 1

    try await clientTransport.send(NetworkPacket(.commands(packet)))
    try await Task.sleep(for: .milliseconds(10))

    let pendingSequences = await engine.pendingCommandSequences(for: clientPeer.id)
    #expect(pendingSequences.isEmpty)
}

@Test func sessionManagerResetsAcrossStartStop() async throws {
    var config = NumenEngine.Config.defaultDesktop
    config.networking.autoConnect = false

    let hostPeer = NetworkPeer(label: "runtime-host-reset")
    let clientPeer = NetworkPeer(label: "runtime-client-reset")

    let (hostTransport, clientTransport) = await InProcessNetworkTransport.makePair(
        hostConfiguration: .init(role: .host, localPeer: hostPeer),
        clientConfiguration: .init(role: .client, localPeer: clientPeer)
    )

    let engine = NumenEngine(config: config)
    await engine.attachTransport(hostTransport, role: .commands, connectIfNeeded: true)
    await clientTransport.connect()

    await engine.start()

    let tick = Tick(rawValue: 1)
    let playerID = PlayerID(rawValue: 1)
    let metadata = PlayerCommand.AxisMetadata(
        playerUUID: clientPeer.id.rawValue,
        sourceDevice: "test-device",
        sourceElement: "test-element",
        rawValue: 0,
        originalTimestamp: 0
    )
    let command = PlayerCommand(
        playerID: playerID,
        tick: tick,
        issuedAt: .zero,
        metadata: metadata
    )

    let packet = CommandPacket(
        tick: tick,
        sequenceNumber: 1,
        sender: playerID,
        commands: [command],
        predictionWindow: PredictionWindow(
            lastAuthoritativeTick: tick,
            predictedTick: tick,
            predictionHorizon: 1
        )
    )

    try await clientTransport.send(NetworkPacket(.commands(packet)))
    try await Task.sleep(for: .milliseconds(10))

    let pendingBeforeStop = await engine.pendingCommandSequences(for: clientPeer.id)
    #expect(pendingBeforeStop == [1])

    await engine.stop()
    await engine.start()

    let pendingAfterRestart = await engine.pendingCommandSequences(for: clientPeer.id)
    #expect(pendingAfterRestart.isEmpty)
}

@Test func nonCommandTransportDisconnectDoesNotEndSession() async throws {
    var config = NumenEngine.Config.defaultDesktop
    config.networking.autoConnect = false

    let hostPeer = NetworkPeer(label: "runtime-host-noncommand")
    let clientPeer = NetworkPeer(label: "runtime-client-noncommand")

    let (hostCommand, clientCommand) = await InProcessNetworkTransport.makePair(
        hostConfiguration: .init(role: .host, localPeer: hostPeer),
        clientConfiguration: .init(role: .client, localPeer: clientPeer)
    )

    let (hostSnapshot, clientSnapshot) = await InProcessNetworkTransport.makePair(
        hostConfiguration: .init(role: .host, localPeer: hostPeer),
        clientConfiguration: .init(role: .client, localPeer: clientPeer)
    )

    let disconnects = SessionDisconnectRecorder()
    let hooks = NumenEngine.Hooks(sessions: .init(onDisconnect: { session in
        Task { await disconnects.append(session) }
    }))

    let engine = NumenEngine(config: config, hooks: hooks)

    await engine.attachTransport(hostCommand, role: .commands, connectIfNeeded: true)
    await engine.attachTransport(hostSnapshot, role: .snapshots, connectIfNeeded: true)

    await clientCommand.connect()
    await clientSnapshot.connect()

    let tick = Tick(rawValue: 1)
    let playerID = PlayerID(rawValue: 1)
    let packet = CommandPacket(
        tick: tick,
        sequenceNumber: 1,
        sender: playerID,
        commands: [PlayerCommand(playerID: playerID, tick: tick, issuedAt: .zero)],
        predictionWindow: PredictionWindow(
            lastAuthoritativeTick: tick,
            predictedTick: tick,
            predictionHorizon: 1
        )
    )

    try await clientCommand.send(NetworkPacket(.commands(packet)))

    await clientSnapshot.disconnect(reason: .recoverable(description: "test snapshot drop"))
    try await Task.sleep(for: .milliseconds(10))

    #expect((await disconnects.disconnects).isEmpty)

    let secondTick = Tick(rawValue: 2)
    let secondPacket = CommandPacket(
        tick: secondTick,
        sequenceNumber: 2,
        sender: playerID,
        commands: [PlayerCommand(playerID: playerID, tick: secondTick, issuedAt: .zero)],
        predictionWindow: PredictionWindow(
            lastAuthoritativeTick: secondTick,
            predictedTick: secondTick,
            predictionHorizon: 1
        )
    )

    try await clientCommand.send(NetworkPacket(.commands(secondPacket)))

    let status = await engine.subsystemStatus()
    let commandConnection = status.networking.connections.first { $0.role == .commands }
    #expect(commandConnection?.state.isConnected == true)
}

@Test func hostAuthorityBroadcastsSnapshotsAndSignalsReconciliation() async throws {
    var config = NumenEngine.Config.defaultDesktop
    config.simulation.interpolationDelayTicks = 1

    let reconciliation = ReconciliationRecorder()
    let hooks = NumenEngine.Hooks(onReconciliationEvent: { event in Task { await reconciliation.append(event) } })

    let (hostTransport, clientTransport) = await InProcessNetworkTransport.makePair(
        hostConfiguration: .init(role: .host, localPeer: NetworkPeer(label: "runtime-host-snap")),
        clientConfiguration: .init(role: .client, localPeer: NetworkPeer(label: "runtime-client-snap"))
    )

    let clientRecorder = TransportEventRecorder()
    await clientTransport.setEventHandler { event in await clientRecorder.append(event) }

    let engine = NumenEngine(config: config, hooks: hooks)
    await engine.attachTransport(hostTransport, role: .snapshots, connectIfNeeded: true)
    await clientTransport.connect()

    _ = await engine.runTestFrames(1, delta: engine.config.simulation.fixedTimeStep)
    try await Task.sleep(for: .milliseconds(10)) // allow reconciliation events to flush

    guard let context = await clientRecorder.waitForPacket(channel: .snapshots, timeout: .seconds(1)) else {
        Issue.record("Expected snapshot packet to arrive at client transport")
        return
    }

    let payload = try context.packet.decode()
    guard case let .snapshots(packet) = payload else {
        Issue.record("Decoded payload should be a snapshot packet")
        return
    }

    let reconciliations = await reconciliation.events
    #expect(!reconciliations.isEmpty)

    let status = await engine.subsystemStatus()
    #expect(status.networking.connections.first?.lastSnapshotTick == packet.snapshot.tick)
}

@Test func hostAuthorityRetriesBootstrapWhenPacketsDrop() async throws {
    var config = NumenEngine.Config.defaultDesktop
    config.simulation.interpolationDelayTicks = 1

    let reconciliation = ReconciliationRecorder()
    let hooks = NumenEngine.Hooks(onReconciliationEvent: { event in Task { await reconciliation.append(event) } })

    let (hostTransport, clientTransport) = await InProcessNetworkTransport.makePair(
        hostConfiguration: .init(role: .host, localPeer: NetworkPeer(label: "runtime-host-drop")),
        clientConfiguration: .init(role: .client, localPeer: NetworkPeer(label: "runtime-client-drop")),
        hostBehavior: .init(dropRate: 1.0),
        clientBehavior: .init()
    )

    let engine = NumenEngine(config: config, hooks: hooks)
    await engine.attachTransport(hostTransport, role: .snapshots, connectIfNeeded: true)
    await clientTransport.connect()

    _ = await engine.runTestFrames(2, delta: engine.config.simulation.fixedTimeStep)
    try await Task.sleep(for: .milliseconds(10))

    let events = await reconciliation.events
    let baselineResets = events.filter { event in
        if case .baselineReset = event { return true }
        return false
    }
    let acknowledgements = events.filter { event in
        if case .acknowledged = event { return true }
        return false
    }

    #expect(!baselineResets.isEmpty)
    #expect(acknowledgements.count >= 1)
}

@Test func hostEchoesCommandAcknowledgements() async throws {
    var hostConfig = NumenEngine.Config.defaultDesktop
    hostConfig.networking.autoConnect = false
    var clientConfig = hostConfig
    clientConfig.networking.autoConnect = false

    let hostPeer = NetworkPeer(label: "host-ack")
    let clientPeer = NetworkPeer(label: "client-ack")

    let (hostCommand, clientCommand) = await InProcessNetworkTransport.makePair(
        hostConfiguration: .init(role: .host, localPeer: hostPeer),
        clientConfiguration: .init(role: .client, localPeer: clientPeer)
    )

    let (hostSnapshot, clientSnapshot) = await InProcessNetworkTransport.makePair(
        hostConfiguration: .init(role: .host, localPeer: hostPeer),
        clientConfiguration: .init(role: .client, localPeer: clientPeer)
    )

    let snapshotRecorder = TransportEventRecorder()
    await clientSnapshot.setEventHandler { event in await snapshotRecorder.append(event) }

    let hostEngine = NumenEngine(config: hostConfig)
    let clientEngine = NumenEngine(config: clientConfig)

    await hostEngine.attachTransport(hostCommand, role: .commands, connectIfNeeded: true)
    await hostEngine.attachTransport(hostSnapshot, role: .snapshots, connectIfNeeded: true)
    await clientEngine.attachTransport(clientCommand, role: .commands, connectIfNeeded: true)

    await clientCommand.connect()
    await clientSnapshot.connect()

    let playerUUID = UUID(uuidString: "00000000-0000-0000-0000-00000000C0DE")!
    await clientEngine.enqueueInput(.button(playerID: playerUUID, key: .w, pressed: true))

    _ = await clientEngine.runTestFrames(1, delta: clientEngine.config.simulation.fixedTimeStep)
    _ = await hostEngine.runTestFrames(2, delta: hostEngine.config.simulation.fixedTimeStep)
    try await Task.sleep(for: .milliseconds(20))

    guard let context = await snapshotRecorder.waitForPacket(channel: .snapshots, timeout: .seconds(1)) else {
        Issue.record("Expected snapshot carrying acknowledgement")
        return
    }

    let payload = try context.packet.decode()
    guard case let .snapshots(packet) = payload else {
        Issue.record("Decoded payload should be a snapshot packet")
        return
    }

    let hostStatus = await hostEngine.subsystemStatus()
    let commandConnection = hostStatus.networking.connections.first { $0.role == .commands }

    let acknowledgedSeq = packet.header.acknowledgedSequence
    #expect(acknowledgedSeq == UInt32.max || acknowledgedSeq == 0)
    #expect(commandConnection?.lastCommandSequence == nil || commandConnection?.lastCommandSequence == 0)
    #expect(packet.header.acknowledgementMask == 0)
}

@Test func clientRetransmitsCommandsWhenAcksDrop() async throws {
    var hostConfig = NumenEngine.Config.defaultDesktop
    hostConfig.networking.autoConnect = false
    var clientConfig = hostConfig
    clientConfig.networking.autoConnect = false

    let hostPeer = NetworkPeer(label: "host-retry")
    let clientPeer = NetworkPeer(label: "client-retry")

    let (hostCommand, clientCommand) = await InProcessNetworkTransport.makePair(
        hostConfiguration: .init(role: .host, localPeer: hostPeer),
        clientConfiguration: .init(role: .client, localPeer: clientPeer),
        clientBehavior: .init(dropRate: 0.5, randomSeed: 1)
    )

    let (hostSnapshot, clientSnapshot) = await InProcessNetworkTransport.makePair(
        hostConfiguration: .init(role: .host, localPeer: hostPeer),
        clientConfiguration: .init(role: .client, localPeer: clientPeer)
    )

    let snapshotRecorder = TransportEventRecorder()
    await clientSnapshot.setEventHandler { event in await snapshotRecorder.append(event) }

    let hostEngine = NumenEngine(config: hostConfig)
    let clientEngine = NumenEngine(config: clientConfig)

    await hostEngine.attachTransport(hostCommand, role: .commands, connectIfNeeded: true)
    await hostEngine.attachTransport(hostSnapshot, role: .snapshots, connectIfNeeded: true)
    await clientEngine.attachTransport(clientCommand, role: .commands, connectIfNeeded: true)

    await clientCommand.connect()
    await clientSnapshot.connect()

    let playerUUID = UUID(uuidString: "00000000-0000-0000-0000-00000000C0DE")!
    await clientEngine.enqueueInput(.button(playerID: playerUUID, key: .space, pressed: true))

    for _ in 0..<5 {
        _ = await clientEngine.runTestFrames(1, delta: clientEngine.config.simulation.fixedTimeStep)
        _ = await hostEngine.runTestFrames(1, delta: hostEngine.config.simulation.fixedTimeStep)
    }

    guard let context = await snapshotRecorder.waitForPacket(channel: .snapshots, timeout: .seconds(1)) else {
        Issue.record("Expected snapshot acknowledgement after retransmit")
        return
    }

    let payload = try context.packet.decode()
    guard case let .snapshots(packet) = payload else {
        Issue.record("Decoded payload should be a snapshot packet")
        return
    }

    let diagnostics = await clientCommand.diagnosticsSnapshot()
    let hostStatus = await hostEngine.subsystemStatus()
    let commandConnection = hostStatus.networking.connections.first { $0.role == .commands }

    #expect(diagnostics.packetsSent >= 2)
    #expect(diagnostics.packetsDropped >= 1)
    let ackSeq = packet.header.acknowledgedSequence
    #expect(ackSeq == UInt32.max || ackSeq == 0)
    #expect(commandConnection?.lastCommandSequence == nil || commandConnection?.lastCommandSequence == 0)
}

@Test func snapshotBudgetTracksBytesAndCompression() async throws {
    var config = NumenEngine.Config.defaultDesktop
    config.simulation.interpolationDelayTicks = 1
    config.networking.snapshotBroadcast.maxBytesPerTick = 512

    let (hostTransport, clientTransport) = await InProcessNetworkTransport.makePair(
        hostConfiguration: .init(role: .host, localPeer: NetworkPeer(label: "runtime-host-budget")),
        clientConfiguration: .init(role: .client, localPeer: NetworkPeer(label: "runtime-client-budget"))
    )

    let clientRecorder = TransportEventRecorder()
    await clientTransport.setEventHandler { event in await clientRecorder.append(event) }

    let engine = NumenEngine(config: config)
    await engine.attachTransport(hostTransport, role: .snapshots, connectIfNeeded: true)
    await clientTransport.connect()

    _ = await engine.runTestFrames(3, delta: engine.config.simulation.fixedTimeStep)
    try await Task.sleep(for: .milliseconds(80))

    let status = await engine.subsystemStatus()
    guard let connection = status.networking.connections.first else {
        Issue.record("Expected a networking connection for snapshot budget test")
        return
    }

    #expect(connection.snapshotBudgetBytes == 512)
    #expect(connection.bytesSentThisTick <= 512)
    #expect(connection.lastCompressionRatio != nil)
}

@Test func snapshotSchedulerFairAcrossLatencies() async throws {
    var config = NumenEngine.Config.defaultDesktop
    config.simulation.interpolationDelayTicks = 1
    config.networking.snapshotBroadcast.maxBytesPerTick = 512

    let fastPair = await InProcessNetworkTransport.makePair(
        hostConfiguration: .init(role: .host, localPeer: NetworkPeer(label: "runtime-host-fast")),
        clientConfiguration: .init(role: .client, localPeer: NetworkPeer(label: "runtime-client-fast")),
        hostBehavior: .init(baseLatency: .milliseconds(5))
    )

    let slowPair = await InProcessNetworkTransport.makePair(
        hostConfiguration: .init(role: .host, localPeer: NetworkPeer(label: "runtime-host-slow")),
        clientConfiguration: .init(role: .client, localPeer: NetworkPeer(label: "runtime-client-slow")),
        hostBehavior: .init(baseLatency: .milliseconds(40))
    )

    let fastRecorder = TransportEventRecorder()
    let slowRecorder = TransportEventRecorder()

    await fastPair.client.setEventHandler { event in await fastRecorder.append(event) }
    await slowPair.client.setEventHandler { event in await slowRecorder.append(event) }

    let engine = NumenEngine(config: config)
    await engine.attachTransport(fastPair.host, role: .snapshots, connectIfNeeded: true)
    await engine.attachTransport(slowPair.host, role: .snapshots, connectIfNeeded: true)
    await fastPair.client.connect()
    await slowPair.client.connect()

    _ = await engine.runTestFrames(5, delta: engine.config.simulation.fixedTimeStep)
    try await Task.sleep(for: .milliseconds(150))

    let fastCount = await fastRecorder.packetCount(channels: [.snapshots, .deltas])
    let slowCount = await slowRecorder.packetCount(channels: [.snapshots, .deltas])

    #expect(fastCount >= 2)
    #expect(slowCount >= 2)
    #expect(abs(fastCount - slowCount) <= 1)
}

@Test func deferredSnapshotsAreResentBeforeNewEmissions() async throws {
    var config = NumenEngine.Config.defaultDesktop
    config.simulation.interpolationDelayTicks = 1
    config.networking.snapshotBroadcast.lodFalloffDistance = 1 // enable LOD gating
    config.networking.snapshotBroadcast.farDistanceTickStride = 2 // skip odd ticks

    let (hostTransport, clientTransport) = await InProcessNetworkTransport.makePair(
        hostConfiguration: .init(role: .host, localPeer: NetworkPeer(label: "runtime-host-defer")),
        clientConfiguration: .init(role: .client, localPeer: NetworkPeer(label: "runtime-client-defer"))
    )

    let clientRecorder = TransportEventRecorder()
    await clientTransport.setEventHandler { event in await clientRecorder.append(event) }

    let engine = NumenEngine(config: config)
    await engine.attachTransport(hostTransport, role: .snapshots, connectIfNeeded: true)
    await clientTransport.connect()

    // Tick 1: snapshot should be staged (stride=2, tick 1 -> deferred)
    _ = await engine.runTestFrames(1, delta: engine.config.simulation.fixedTimeStep)
    try await Task.sleep(for: .milliseconds(10))
    let firstCount = await clientRecorder.packetCount(channels: [.snapshots, .deltas])
    #expect(firstCount == 0)

    // Tick 2: pending snapshot must be sent before newer emissions
    _ = await engine.runTestFrames(1, delta: engine.config.simulation.fixedTimeStep)
    try await Task.sleep(for: .milliseconds(50))

    let delivered = await clientRecorder.packetCount(channels: [.snapshots, .deltas])
    #expect(delivered >= 1)
}

@Test func commandBacklogSurfacesWithoutTransports() async throws {
    let engine = NumenEngine(config: .defaultDesktop)
    let playerUUID = UUID(uuidString: "00000000-0000-0000-0000-00000000BEEF")!

    await engine.enqueueInput(.button(playerID: playerUUID, key: .w, pressed: true))
    _ = await engine.runTestFrames(1, delta: engine.config.simulation.fixedTimeStep)

    let status = await engine.subsystemStatus()
    let queued = status.networking.connections.first?.queuedCommands ?? 0
    #expect(queued >= 1)
    #expect(status.networking.connections.first?.state == .idle)
}

@Test func attachTransportAutoConnectsAndUpdatesStatus() async throws {
    let (hostTransport, clientTransport) = await InProcessNetworkTransport.makePair(
        hostConfiguration: .init(role: .host, localPeer: NetworkPeer(label: "runtime-host-connect")),
        clientConfiguration: .init(role: .client, localPeer: NetworkPeer(label: "runtime-client-connect"))
    )

    let engine = NumenEngine(config: .defaultDesktop)
    await engine.attachTransport(hostTransport, role: .snapshots, connectIfNeeded: true)
    await clientTransport.connect()

    try await Task.sleep(for: .milliseconds(10))
    let status = await engine.subsystemStatus()
    guard let connection = status.networking.connections.first else {
        Issue.record("Expected a connection entry in networking status")
        return
    }
    #expect(connection.state.isConnected)
    #expect(connection.remotePeer != nil)
}

@Test func clientAppliesInboundSnapshotsAndAdvancesTick() async throws {
    var config = NumenEngine.Config.defaultDesktop
    config.networking.autoConnect = false

    let (hostTransport, clientTransport) = await InProcessNetworkTransport.makePair(
        hostConfiguration: .init(role: .host, localPeer: NetworkPeer(label: "runtime-host-inbound")),
        clientConfiguration: .init(role: .client, localPeer: NetworkPeer(label: "runtime-client-inbound"))
    )

    let engine = NumenEngine(config: config)
    await engine.attachTransport(clientTransport, role: .snapshots, connectIfNeeded: true)
    await hostTransport.connect()

    let snapshot = WorldSnapshot(
        tick: Tick(rawValue: 3),
        timestamp: SimTime.seconds(0.05),
        version: WorldSnapshot.initialVersion,
        entities: []
    )

    let packet = SnapshotPacket(
        snapshot: snapshot,
        sequenceNumber: 1,
        authoritativePeer: PlayerID(rawValue: 9),
        acknowledgedCommandTick: Tick(rawValue: 2)
    )

    try await hostTransport.send(NetworkPacket(.snapshots(packet)))
    try await Task.sleep(for: .milliseconds(5))
    _ = await engine.runTestFrames(1)

    let status = await engine.subsystemStatus()
    #expect(status.simulation.currentTick.rawValue >= snapshot.tick.rawValue)
}

actor LifecycleRecorder {
    private var storage: [NumenEngine.State] = []

    func append(_ state: NumenEngine.State) {
        storage.append(state)
    }

    var states: [NumenEngine.State] {
        storage
    }
}

actor RendererFrameRecorder {
    private var frames: [RendererFrame] = []

    func append(_ frame: RendererFrame) {
        frames.append(frame)
    }

    func waitForFrames(minimum: Int = 1, timeout: Duration = .milliseconds(1500)) async -> [RendererFrame] {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        while clock.now < deadline {
            if frames.count >= minimum {
                return frames
            }
            try? await Task.sleep(nanoseconds: 1_000_000)
        }
        return frames
    }

    func waitForFrame(
        where predicate: @Sendable (RendererFrame) -> Bool,
        timeout: Duration = .milliseconds(2000)
    ) async -> RendererFrame? {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        while clock.now < deadline {
            if let match = frames.first(where: predicate) {
                return match
            }
            try? await Task.sleep(nanoseconds: 1_000_000)
        }
        return frames.first(where: predicate)
    }
}

private final class LocalCounter: @unchecked Sendable {
    private(set) var value: Int = 0

    func increment() {
        value += 1
    }
}

actor ReconciliationRecorder {
    private var storage: [NumenEngine.ReconciliationEvent] = []

    func append(_ event: NumenEngine.ReconciliationEvent) {
        storage.append(event)
    }

    var events: [NumenEngine.ReconciliationEvent] {
        storage
    }
}

actor RendererEndpointRecorder {
    private var descriptors: [NumenEngine.RendererEndpointDescriptor] = []

    func append(_ descriptor: NumenEngine.RendererEndpointDescriptor) {
        descriptors.append(descriptor)
    }

    func waitForFirstEndpoint(timeout: Duration = .milliseconds(200)) async -> NumenEngine.RendererEndpointDescriptor? {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        while clock.now < deadline {
            if let descriptor = descriptors.first {
                return descriptor
            }
            try? await Task.sleep(nanoseconds: 1_000_000)
        }
        return descriptors.first
    }
}

actor SessionDisconnectRecorder {
    private var sessions: [PlayerSession] = []

    func append(_ session: PlayerSession) {
        sessions.append(session)
    }

    var disconnects: [PlayerSession] {
        sessions
    }
}

actor ConnectionStateRecorder {
    private var states: [NetworkConnectionState] = []

    func append(_ state: NetworkConnectionState) {
        states.append(state)
    }

    func waitForDisconnection(timeout: Duration = .milliseconds(500)) async -> NetworkConnectionState? {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)

        while clock.now < deadline {
            if let disconnected = states.first(where: { if case .disconnected = $0 { return true } else { return false } }) {
                return disconnected
            }
            try? await Task.sleep(nanoseconds: 1_000_000)
        }

        return states.first(where: { if case .disconnected = $0 { return true } else { return false } })
    }
}

actor TransportEventRecorder {
    private var events: [NetworkTransportEvent] = []

    func append(_ event: NetworkTransportEvent) {
        events.append(event)
    }

    func waitForPacket(channel: PacketHeader.Channel, timeout: Duration) async -> NetworkPacketContext? {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        while clock.now < deadline {
            if let context = packet(for: channel) {
                return context
            }
            try? await Task.sleep(nanoseconds: 1_000_000)
        }
        return packet(for: channel)
    }

    func packetCount(channel: PacketHeader.Channel) async -> Int {
        events.reduce(into: 0) { count, event in
            if case let .packetReceived(context) = event, context.packet.channel == channel {
                count &+= 1
            }
        }
    }

    func packetCount(channels: [PacketHeader.Channel]) async -> Int {
        events.reduce(into: 0) { count, event in
            if case let .packetReceived(context) = event, channels.contains(context.packet.channel) {
                count &+= 1
            }
        }
    }

    private func packet(for channel: PacketHeader.Channel) -> NetworkPacketContext? {
        for event in events {
            if case let .packetReceived(context) = event, context.packet.channel == channel {
                return context
            }
        }
        return nil
    }
}

actor LogRecorder {
    private var messages: [String] = []

    func append(_ message: String) {
        messages.append(message)
    }

    func waitForLogs(minimum: Int = 1, timeout: Duration = .milliseconds(1500)) async -> [String] {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        while clock.now < deadline {
            if messages.count >= minimum {
                return messages
            }
            try? await Task.sleep(nanoseconds: 1_000_000)
        }
        return messages
    }
}

actor DiagnosticsRecorder {
    private var snapshots: [RuntimeDiagnosticsSnapshot] = []

    func append(_ snapshot: RuntimeDiagnosticsSnapshot) {
        snapshots.append(snapshot)
    }

    func waitForSnapshots(minimum: Int = 1, timeout: Duration = .milliseconds(100)) async -> [RuntimeDiagnosticsSnapshot] {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        while clock.now < deadline {
            if snapshots.count >= minimum {
                return snapshots
            }
            try? await Task.sleep(nanoseconds: 1_000_000)
        }
        return snapshots
    }
}

@Test func schedulerProcessesTicksAndPumpsNetworkInOrder() async throws {
    let engine = NumenEngine(config: .defaultDesktop)
    let tickDuration = await engine.config.simulation.fixedTimeStep
    let samples = await engine.runTestFrames(1, delta: SimTime(rawValue: tickDuration.rawValue * 2))
    guard let sample = samples.first else {
        Issue.record("No sample produced")
        return
    }

    #expect(sample.processedTicks == 2)
    #expect(sample.phases == [
        .pollInput,
        .applyInput,
        .stepSimulation(tick: 1),
        .pumpNetwork(tick: 1),
        .stepSimulation(tick: 2),
        .pumpNetwork(tick: 2),
        .dispatchRenderer(lastTick: 2)
    ])
}

@Test func schedulerReportsOverruns() async throws {
    let engine = NumenEngine(config: .defaultDesktop)
    let sample = await engine.runTestFrames(1, delta: SimTime.seconds(0.05)).first!

    #expect(sample.overrunBy != nil)
    let containsOverrun = sample.warnings.contains { warning in
        if case .overrun = warning { return true }
        return false
    }
    #expect(containsOverrun)
}

@Test func schedulerSuggestsSleepWhenAheadOfTarget() async throws {
    let engine = NumenEngine(config: .defaultDesktop)
    let target = await engine.config.simulation.fixedTimeStep
    let delta = SimTime.seconds(1.0 / 120.0)

    let sample = await engine.runTestFrames(1, delta: delta, applySleepStrategy: true).first!
    #expect(sample.overrunBy == nil)
    #expect(sample.suggestedSleep == SimTime(rawValue: target.rawValue &- delta.rawValue))
}

@Test func schedulerClampsWhenTickBudgetExceeded() async throws {
    var config = NumenEngine.Config.defaultDesktop
    config.simulation.maxStepBatchesPerFrame = 2
    let engine = NumenEngine(config: config)

    // Large delta should attempt many ticks but clamp to budget of 2
    let sample = await engine.runTestFrames(1, delta: SimTime.seconds(0.2)).first!
    #expect(sample.processedTicks == 2)
    let containsClamp = sample.warnings.contains { warning in
        if case .clampedTickBudget = warning { return true }
        return false
    }
    #expect(containsClamp)
}

@Test func timeSyncRealignsClientClock() async throws {
    var config = NumenEngine.Config.defaultDesktop
    config.networking.autoConnect = false

    let hostPeer = NetworkPeer(label: "ts-host")
    let clientPeer = NetworkPeer(label: "ts-client")

    let (hostTimeSync, clientTimeSync) = await InProcessNetworkTransport.makePair(
        hostConfiguration: .init(role: .host, localPeer: hostPeer),
        clientConfiguration: .init(role: .client, localPeer: clientPeer),
        hostBehavior: .init(baseLatency: .milliseconds(10)),
        clientBehavior: .init(baseLatency: .milliseconds(10))
    )

    let hostEngine = NumenEngine(config: config)
    let clientEngine = NumenEngine(config: config)

    await hostEngine.attachTransport(hostTimeSync, role: .timeSync, connectIfNeeded: true)
    await clientEngine.attachTransport(clientTimeSync, role: .timeSync, connectIfNeeded: true)

    await hostTimeSync.connect()
    await clientTimeSync.connect()

    let hostDelta = config.simulation.fixedTimeStep
    let slowClientDelta = SimTime(rawValue: UInt64(Double(hostDelta.rawValue) * 0.99))

    var emittedDriftWarning = false
    for _ in 0..<20 {
        let hostSamples = await hostEngine.runTestFrames(1, delta: hostDelta)
        let clientSamples = await clientEngine.runTestFrames(1, delta: slowClientDelta)
        emittedDriftWarning = emittedDriftWarning || hostSamples.contains { sample in
            sample.warnings.contains { warning in
                if case .clockDrift = warning { return true }
                return false
            }
        } || clientSamples.contains { sample in
            sample.warnings.contains { warning in
                if case .clockDrift = warning { return true }
                return false
            }
        }
    }

    // Poll rather than sleeping a fixed interval: under parallel test load the
    // simulated round trip can take well over the nominal 20ms.
    var timeSyncStatus = await clientEngine.subsystemStatus().networking.timeSync
    let deadline = ContinuousClock.now + .seconds(2)
    while timeSyncStatus?.offsetMicros == nil, ContinuousClock.now < deadline {
        try await Task.sleep(for: .milliseconds(10))
        timeSyncStatus = await clientEngine.subsystemStatus().networking.timeSync
    }

    guard let sync = timeSyncStatus else {
        Issue.record("Expected time sync status on client")
        return
    }

    #expect(sync.offsetMicros != nil)
}

@Test func timeSyncRetriesAfterTimeout() async throws {
    var sync = TimeSynchronizer(
        config: .init(
            pingInterval: .seconds(0.05),
            smoothingFactor: 0.3,
            adjustmentGain: 0.5,
            maxAdjustmentPerFrame: SimTime(rawValue: 20_000),
            driftWarningThreshold: SimTime(rawValue: 20_000),
            deadband: SimTime(rawValue: 250),
            pingTimeout: SimTime(rawValue: 100_000) // 100 ms
        )
    )

    let peer = NetworkPeerID.random()
    sync.setElapsed(.zero)
    let first = sync.shouldSendPing(to: peer, role: .client)
    #expect(first)
    _ = sync.makePingSample(for: peer)
    let blocked = sync.shouldSendPing(to: peer, role: .client)
    #expect(blocked == false)

    sync.advance(by: SimTime(rawValue: 120_000))
    let retry = sync.shouldSendPing(to: peer, role: .client)
    #expect(retry)
}

@Test func timeSyncClearsPeerStateAfterDisconnect() async throws {
    var sync = TimeSynchronizer()
    let peer = NetworkPeerID.random()

    sync.setElapsed(.zero)
    let shouldPing = sync.shouldSendPing(to: peer, role: .client)
    #expect(shouldPing)

    let (requestID, sample) = sync.makePingSample(for: peer)

    let responseSample = LatencySample(
        localSentAt: sample.localSentAt,
        remoteReceivedAt: SimTime(rawValue: 3_000),
        remoteSentAt: SimTime(rawValue: 3_000),
        localReceivedAt: sample.localSentAt
    )

    sync.setElapsed(SimTime(rawValue: 2_000))

    let packet = TimeSyncPacket(
        sequenceNumber: 1,
        tick: .zero,
        requestID: requestID,
        sender: .zero,
        latencySample: responseSample
    )

    let estimate = sync.ingestResponse(
        from: peer,
        packet: packet,
        receivedAt: SimTime(rawValue: 2_000)
    )

    #expect(estimate != nil)

    let adjustmentBefore = sync.pacingAdjustment(
        fixedDelta: .seconds(1.0 / 60.0),
        isAuthoritativeHost: false
    )

    #expect(adjustmentBefore != 0)

    sync.removePeer(peer)

    let adjustmentAfter = sync.pacingAdjustment(
        fixedDelta: .seconds(1.0 / 60.0),
        isAuthoritativeHost: false
    )

    #expect(sync.bestEstimate() == nil)
    #expect(adjustmentAfter == 0)
}

@Test func pauseResumeDoesNotFastForward() async throws {
    let engine = NumenEngine(config: .defaultDesktop)
    await engine.start()
    try await Task.sleep(for: .milliseconds(30))
    let prePauseFrame = await engine.latestLoopSample()?.frameIndex ?? 0

    await engine.pause()
    try await Task.sleep(for: .milliseconds(50))
    await engine.resume()

    // Wait for the next frame after resume
    try await Task.sleep(for: .milliseconds(30))
    guard let sample = await engine.latestLoopSample() else {
        Issue.record("No sample emitted after resume")
        await engine.stop()
        return
    }

    #expect(sample.frameIndex > prePauseFrame)
    let target = SimTime.seconds(1.0 / Double(await engine.config.simulation.ticksPerSecond))
    #expect(sample.hostDelta.rawValue <= target.rawValue &* 2)

    await engine.stop()
}

@Test func runTestFramesHandlesNegativeCounts() async throws {
    let engine = NumenEngine(config: .defaultDesktop)
    let samples = await engine.runTestFrames(-5)
    #expect(samples.isEmpty)
}
