import Foundation
import NumenCore

struct ServerCLIOptions: Sendable {
    var configurationFile: URL?
    var tickRate: UInt16?
    var commandsEndpoint: NetworkEndpoint?
    var snapshotsEndpoint: NetworkEndpoint?
    var timeSyncEndpoint: NetworkEndpoint?
    var logVerbosity: DebugConfiguration.Verbosity?
    var helpRequested: Bool = false
}

enum ServerCLIError: LocalizedError, Sendable {
    case missingValue(flag: String)
    case unknownFlag(String)
    case invalidTickRate(String)
    case invalidEndpoint(String)
    case invalidLogLevel(String)

    var errorDescription: String? {
        switch self {
        case .missingValue(let flag):
            return "Missing value for \(flag)"
        case .unknownFlag(let flag):
            return "Unknown flag: \(flag)"
        case .invalidTickRate(let raw):
            return "Tick rate must be a positive integer (got: \(raw))"
        case .invalidEndpoint(let raw):
            return "Endpoint must include host and port (got: \(raw))"
        case .invalidLogLevel(let raw):
            return "Log level must be one of trace|debug|info|warning|error|silent (got: \(raw))"
        }
    }
}

struct ServerCLI {
    static func parse(arguments: [String]) throws -> ServerCLIOptions {
        var options = ServerCLIOptions()
        var iterator = arguments.makeIterator()

        while let arg = iterator.next() {
            switch arg {
            case "--help", "-h":
                options.helpRequested = true
            case "--config":
                guard let path = iterator.next() else { throw ServerCLIError.missingValue(flag: arg) }
                options.configurationFile = URL(fileURLWithPath: path)
            case "--tick-rate":
                guard let raw = iterator.next() else { throw ServerCLIError.missingValue(flag: arg) }
                guard let value = UInt16(raw), value > 0 else { throw ServerCLIError.invalidTickRate(raw) }
                options.tickRate = value
            case "--commands":
                guard let raw = iterator.next() else { throw ServerCLIError.missingValue(flag: arg) }
                options.commandsEndpoint = try parseEndpoint(raw)
            case "--snapshots":
                guard let raw = iterator.next() else { throw ServerCLIError.missingValue(flag: arg) }
                options.snapshotsEndpoint = try parseEndpoint(raw)
            case "--time-sync":
                guard let raw = iterator.next() else { throw ServerCLIError.missingValue(flag: arg) }
                options.timeSyncEndpoint = try parseEndpoint(raw)
            case "--log-level":
                guard let raw = iterator.next() else { throw ServerCLIError.missingValue(flag: arg) }
                guard let level = DebugConfiguration.Verbosity(from: raw) else {
                    throw ServerCLIError.invalidLogLevel(raw)
                }
                options.logVerbosity = level
            default:
                if arg.hasPrefix("--") {
                    throw ServerCLIError.unknownFlag(arg)
                }
            }
        }

        return options
    }

    static func usage() -> String {
        """
        NumenServer — dedicated headless runtime

        Usage: numen-server [--config <path>] [--tick-rate <hz>] [--commands <endpoint>] [--snapshots <endpoint>] [--time-sync <endpoint>] [--log-level <level>]

        Flags:
          --config <path>       JSON file containing an EngineConfiguration
          --tick-rate <hz>      Override SimulationConfiguration.ticksPerSecond
          --commands <endpoint> Network endpoint for command ingestion
          --snapshots <endpoint> Network endpoint for snapshot broadcasts
          --time-sync <endpoint> Endpoint for time synchronization
          --log-level <level>   trace, debug, info, warning, error, or silent
          -h, --help            Show this help text

        Endpoint format examples:
          udp://0.0.0.0:9700
          tcp://example.com:443
          ws://matchmaker.example.com:9000/discover
          127.0.0.1:9000 (defaults to udp)
        """
    }
}

private func parseEndpoint(_ raw: String) throws -> NetworkEndpoint {
    if let url = URL(string: raw), let scheme = url.scheme {
        guard let host = url.host, let port = url.port, port > 0, port <= Int(UInt16.max) else {
            throw ServerCLIError.invalidEndpoint(raw)
        }

        let normalizedScheme = scheme.lowercased()
        let transport = NetworkEndpoint.Transport(fromScheme: normalizedScheme)
        let usesTLS = normalizedScheme == "wss" || normalizedScheme == "https" || normalizedScheme == "tls"
        let path = url.path.isEmpty ? nil : url.path
        return NetworkEndpoint(host: host, port: UInt16(port), transport: transport, usesTLS: usesTLS, path: path)
    }

    // Fallback for host:port
    let parts = raw.split(separator: ":")
    guard parts.count == 2, let portValue = UInt16(parts[1]), portValue > 0 else {
        throw ServerCLIError.invalidEndpoint(raw)
    }
    return NetworkEndpoint(host: String(parts[0]), port: portValue, transport: .udp)
}

private extension NetworkEndpoint.Transport {
    init(fromScheme scheme: String) {
        switch scheme.lowercased() {
        case "tcp", "tls", "https", "http":
            self = .tcp
        case "ws", "wss":
            self = .webSocket
        case "loopback":
            self = .localLoopback
        default:
            self = .udp
        }
    }
}

private extension DebugConfiguration.Verbosity {
    init?(from raw: String) {
        switch raw.lowercased() {
        case "silent": self = .silent
        case "error": self = .error
        case "warning", "warn": self = .warning
        case "info": self = .info
        case "debug": self = .debug
        case "trace": self = .trace
        default: return nil
        }
    }
}
