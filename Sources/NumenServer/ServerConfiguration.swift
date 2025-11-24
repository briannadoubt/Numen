import Foundation
import Logging
import NumenCore
import NumenNetwork
import NumenRuntime
import NumenSimulation

struct ServerConfigurationResolver {
    func resolve(using options: ServerCLIOptions) throws -> EngineConfiguration {
        var configuration = try loadConfiguration(from: options.configurationFile)

        if let tickRate = options.tickRate {
            configuration.simulation.ticksPerSecond = tickRate
        }

        if let commands = options.commandsEndpoint {
            configuration.networking.setEndpoint(commands, for: .commands)
        }

        if let snapshots = options.snapshotsEndpoint {
            configuration.networking.setEndpoint(snapshots, for: .snapshots)
        }

        if let timeSync = options.timeSyncEndpoint {
            configuration.networking.setEndpoint(timeSync, for: .timeSync)
        }

        if let verbosity = options.logVerbosity {
            configuration.debug.logVerbosity = verbosity
        }

        // Dedicated server runs headless.
        configuration.renderer.isRendererEnabled = false
        configuration.prediction.isPredictionEnabled = false

        return configuration
    }

    private func loadConfiguration(from url: URL?) throws -> EngineConfiguration {
        guard let url else { return .defaultDedicatedServer }
        let data = try Data(contentsOf: url)
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .useDefaultKeys
        return try decoder.decode(EngineConfiguration.self, from: data)
    }
}

struct LoggingBootstrapper {
    static func bootstrap(verbosity: DebugConfiguration.Verbosity?) {
        if verbosity == .silent {
            LoggingSystem.bootstrap { _ in SwiftLogNoOpLogHandler() }
            return
        }

        LoggingSystem.bootstrap { label in
            var handler = StreamLogHandler.standardOutput(label: label)
            if let level = Logger.Level(verbosity: verbosity) {
                handler.logLevel = level
            }
            return handler
        }
    }
}

private extension Logger.Level {
    init?(verbosity: DebugConfiguration.Verbosity?) {
        guard let verbosity else { return nil }
        switch verbosity {
        case .silent:
            return nil
        case .error:
            self = .error
        case .warning:
            self = .warning
        case .info:
            self = .info
        case .debug:
            self = .debug
        case .trace:
            self = .trace
        }
    }
}
