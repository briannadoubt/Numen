import Foundation
import NumenCore
import Testing
@testable import NumenRuntime

@Test func presetsExposeSensibleDefaults() async throws {
    let singlePlayer = NumenEngine.Configuration.singlePlayer.build()
    #expect(singlePlayer.networking.authorityMode == .singlePlayer)
    #expect(singlePlayer.renderer.isRendererEnabled)
    #expect(singlePlayer.prediction.isPredictionEnabled == false)

    let host = NumenEngine.Configuration.host.build()
    #expect(host.networking.authorityMode == .hostAuthority)
    #expect(host.networking.endpoint(for: .commands) != nil)
    #expect(host.renderer.callbackDispatch == .mainActor)

    let client = NumenEngine.Configuration.client.build()
    #expect(client.networking.autoConnect)
    #expect(client.prediction.isPredictionEnabled)

    let dedicated = NumenEngine.Configuration.dedicatedServer.build()
    #expect(dedicated.networking.authorityMode == .dedicatedServer)
    #expect(dedicated.renderer.isRendererEnabled == false)
}

@Test func fluentOverridesApplyAndMarkCustom() async throws {
    let overridden = NumenEngine.Configuration.host
        .tickRate(120, interpolationDelayTicks: 3)
        .transport(.commands, endpoint: NetworkEndpoint(host: "10.0.0.12", port: 9_999, transport: .tcp, usesTLS: true))
        .rendererEnabled(false, callbackDispatch: .detached)
        .diagnosticsVerbosity(.trace)
        .replay { replay in
            replay.isRecordingEnabled = true
            replay.autoReplayMostRecent = true
            replay.storageURL = URL(fileURLWithPath: "/tmp/numen/replays")
        }
        .build()

    #expect(overridden.simulation.ticksPerSecond == 120)
    #expect(overridden.simulation.interpolationDelayTicks == 3)
    #expect(overridden.networking.endpoint(for: .commands)?.transport == .tcp)
    #expect(overridden.networking.endpoint(for: .commands)?.usesTLS == true)
    #expect(overridden.renderer.isRendererEnabled == false)
    #expect(overridden.renderer.callbackDispatch == .detached)
    #expect(overridden.debug.logVerbosity == .trace)
    #expect(overridden.replay.isRecordingEnabled)
    #expect(overridden.replay.autoReplayMostRecent)
    #expect(overridden.replay.storageURL?.path == "/tmp/numen/replays")
}

@Test func configurationRoundTripsThroughDisk() async throws {
    let directory = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
    let fileURL = directory.appendingPathComponent("numen-config-\(UUID().uuidString).json")
    let builder = NumenEngine.Configuration.singlePlayer.replay { replay in
        replay.isPlaybackEnabled = true
        replay.autoReplayMostRecent = true
    }

    try builder.write(to: fileURL)
    let loaded = try NumenEngine.Configuration(contentsOf: fileURL)

    #expect(loaded.engineConfiguration == builder.engineConfiguration)
}

@Test func legacyConfigurationBridgesToFluentAPI() async throws {
    var legacy = EngineConfiguration.defaultDesktop
    legacy.networking.autoConnect = true
    let fluent = legacy.asFluentConfiguration
    #expect(fluent.preset == .custom)
    #expect(fluent.engineConfiguration.networking.autoConnect)
}
