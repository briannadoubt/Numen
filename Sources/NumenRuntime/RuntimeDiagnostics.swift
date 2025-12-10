import Foundation
import Logging
import NumenCore
import NumenNetwork
import NumenSimulation

public enum RuntimeLogCategory: String, Sendable {
    case lifecycle
    case simulation
    case network
    case renderer
    case diagnostics
    case session
}

public struct RuntimeDiagnosticsSnapshot: Sendable, Equatable {
    public var loopSample: RuntimeLoopSample
    public var status: NumenEngine.SubsystemStatus
    public var lastTick: Tick?
    public var timestamp: Date

    public init(
        loopSample: RuntimeLoopSample,
        status: NumenEngine.SubsystemStatus,
        lastTick: Tick?,
        timestamp: Date = Date()
    ) {
        self.loopSample = loopSample
        self.status = status
        self.lastTick = lastTick
        self.timestamp = timestamp
    }
}

public protocol RuntimeDiagnosticsDelegate: AnyObject, Sendable {
    func runtimeDidEmitDiagnostics(_ snapshot: RuntimeDiagnosticsSnapshot)
}

public struct DiagnosticsCallbacks: Sendable {
    public typealias DiagnosticsHandler = @Sendable (RuntimeDiagnosticsSnapshot) -> Void

    public var onSnapshot: DiagnosticsHandler?

    public init(onSnapshot: DiagnosticsHandler? = nil) {
        self.onSnapshot = onSnapshot
    }

    public init(delegate: any RuntimeDiagnosticsDelegate) {
        let box = RuntimeDiagnosticsDelegateBox(delegate: delegate)
        self.onSnapshot = { [box] snapshot in
            box.delegate.runtimeDidEmitDiagnostics(snapshot)
        }
    }

    var hasHandlers: Bool {
        onSnapshot != nil
    }
}

final class RuntimeDiagnosticsDelegateBox: @unchecked Sendable {
    let delegate: any RuntimeDiagnosticsDelegate

    init(delegate: any RuntimeDiagnosticsDelegate) {
        self.delegate = delegate
    }
}

struct RuntimeLogger {
    private var logger: Logger?

    init(configuration: DebugConfiguration, label: String = "NumenRuntime") {
        guard let logLevel = Logger.Level(verbosity: configuration.logVerbosity) else { return }
        var logger = Logger(label: label)
        logger.logLevel = logLevel
        self.logger = logger
    }

    func log(
        _ category: RuntimeLogCategory,
        level: Logger.Level,
        _ message: @autoclosure () -> String,
        tick: Tick? = nil,
        metadata: Logger.Metadata = [:]
    ) {
        guard let logger else { return }
        var enriched = metadata
        enriched["category"] = .string(category.rawValue)
        if let tick {
            enriched["tick"] = .string("\(tick.rawValue)")
        }
        logger.log(level: level, "\(message())", metadata: enriched)
    }

    func session(_ message: @autoclosure () -> String, metadata: Logger.Metadata = [:]) {
        log(.session, level: .info, message(), metadata: metadata)
    }
}

private extension Logger.Level {
    init?(verbosity: DebugConfiguration.Verbosity) {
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

extension SimTime {
    var logDescription: String {
        "\(rawValue)µs"
    }
}
