import Foundation
import Testing
@testable import NumenCore

@Test func simulationConfigurationReportsFixedTimeStep() async throws {
    let config = SimulationConfiguration(
        ticksPerSecond: 120,
        interpolationDelayTicks: 1,
        maxStepBatchesPerFrame: 3,
        jitterBufferTicks: 2
    )

    #expect(config.fixedTimeStep.rawValue == 8_333)
}

@Test func networkConfigurationCodableRoundTrip() async throws {
    var network = NetworkConfiguration(
        authorityMode: .dedicatedServer,
        autoConnect: false,
        supportsPeerToPeerFallback: false,
        dedicatedServer: DedicatedServerOptions(
            regionHint: "iad",
            advertisesLobby: true,
            metricsEndpoint: URL(string: "https://metrics.example.com")!,
            autoSuspendAfterSecondsIdle: 600
        )
    )

    network.setEndpoint(
        NetworkEndpoint(host: "example.com", port: 9_100, transport: .tcp, usesTLS: true, path: "/commands"),
        for: .commands
    )
    network.setEndpoint(
        NetworkEndpoint(host: "example.com", port: 9_101, transport: .udp, usesTLS: false, path: "/snapshots"),
        for: .snapshots
    )
    network.setEndpoint(
        NetworkEndpoint(host: "time.example.com", port: 9_102, transport: .udp, usesTLS: false),
        for: .timeSync
    )
    network.setEndpoint(
        NetworkEndpoint(host: "discover.example.com", port: 9_103, transport: .webSocket, usesTLS: true, path: "/discover"),
        for: .discovery
    )

    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    let data = try encoder.encode(network)
    let decoded = try JSONDecoder().decode(NetworkConfiguration.self, from: data)
    #expect(decoded == network)
}

@Test func aggregateEngineConfigurationProvidesDefaults() async throws {
    let config = EngineConfiguration()
    #expect(config.simulation.ticksPerSecond == 60)
    #expect(config.prediction.isPredictionEnabled)
    #expect(config.renderer.isRendererEnabled)
    #expect(config.debug.logVerbosity == .info)
}

@Test func networkConfigurationDecodesOlderPayloadsWithoutSnapshotBroadcast() async throws {
    let legacyJSON = """
    {
        "authorityMode": "hostAuthority",
        "commandEndpoint": {"host":"127.0.0.1","port":9000,"transport":"udp","usesTLS":false},
        "snapshotEndpoint": {"host":"127.0.0.1","port":9001,"transport":"udp","usesTLS":false},
        "timeSyncEndpoint": null,
        "discoveryEndpoint": null,
        "autoConnect": true,
        "supportsPeerToPeerFallback": true,
        "dedicatedServer": null
    }
    """.data(using: .utf8)!

    let decoded = try JSONDecoder().decode(NetworkConfiguration.self, from: legacyJSON)
    #expect(decoded.snapshotBroadcast.maxBytesPerTick == .max)
}
