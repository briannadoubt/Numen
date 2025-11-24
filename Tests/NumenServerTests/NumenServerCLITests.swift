import Foundation
import Testing
@testable import NumenServer
import NumenCore
import NumenRuntime

@Test func cliParsesOverrides() async throws {
    let options = try ServerCLI.parse(arguments: [
        "--tick-rate", "30",
        "--log-level", "debug",
        "--commands", "udp://0.0.0.0:9700",
        "--snapshots", "tcp://game.example.com:9701",
        "--time-sync", "10.0.0.5:9702"
    ])

    #expect(options.tickRate == UInt16(30))
    #expect(options.logVerbosity == .debug)
    #expect(options.commandsEndpoint?.port == UInt16(9_700))
    #expect(options.snapshotsEndpoint?.transport == .tcp)
    #expect(options.timeSyncEndpoint?.host == "10.0.0.5")
}

@Test func resolverLoadsConfigFileAndAppliesOverrides() async throws {
    var configuration = EngineConfiguration.defaultDedicatedServer
    configuration.simulation.ticksPerSecond = 20
    configuration.networking.setEndpoint(
        NetworkEndpoint(host: "1.2.3.4", port: 1234, transport: .udp),
        for: .commands
    )
    configuration.debug.logVerbosity = .warning

    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    let data = try encoder.encode(configuration)

    let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json")
    try data.write(to: fileURL)
    defer { try? FileManager.default.removeItem(at: fileURL) }

    var options = try ServerCLI.parse(arguments: ["--config", fileURL.path])
    options.tickRate = UInt16(45)
    options.logVerbosity = .error

    let resolver = ServerConfigurationResolver()
    let resolved = try resolver.resolve(using: options)

    #expect(resolved.simulation.ticksPerSecond == UInt16(45))
    #expect(resolved.debug.logVerbosity == .error)
    #expect(resolved.networking.commandEndpoint?.host == "1.2.3.4")
}
