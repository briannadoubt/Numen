import Foundation
import Logging
import NumenRuntime

/// Aggregates runtime loop diagnostics and emits headless-friendly log summaries on a fixed cadence.
actor ServerMetricsReporter {
    private let interval: TimeInterval
    private let logger: Logger
    private var lastLog: Date?
    private var window: [RuntimeLoopSample] = []

    init(intervalSeconds: TimeInterval = 5, logger: Logger) {
        self.interval = intervalSeconds
        self.logger = logger
    }

    func record(_ snapshot: RuntimeDiagnosticsSnapshot) {
        window.append(snapshot.loopSample)
        let now = snapshot.timestamp
        guard let last = lastLog else {
            lastLog = now
            return
        }
        guard now.timeIntervalSince(last) >= interval else { return }

        logWindow(status: snapshot.status)
        window.removeAll(keepingCapacity: true)
        lastLog = now
    }

    private func logWindow(status: NumenEngine.SubsystemStatus) {
        guard let first = window.first else { return }
        let targetMicros = Double(first.targetDelta.rawValue)
        let hostMicros = window.map { Double($0.hostDelta.rawValue) }
        let avgHostMicros = hostMicros.reduce(0, +) / Double(max(1, hostMicros.count))
        let processedAvg = Double(window.reduce(0) { $0 + $1.processedTicks }) / Double(max(1, window.count))
        let overruns = window.filter { $0.overrunBy != nil }.count
        let maxLagMicros = window.map { Double($0.lagAfterFrame.rawValue) }.max() ?? 0

        let metadata: Logger.Metadata = [
            "target_us": .string(String(format: "%.0f", targetMicros)),
            "avg_host_us": .string(String(format: "%.1f", avgHostMicros)),
            "avg_ticks": .string(String(format: "%.2f", processedAvg)),
            "overruns": .string("\(overruns)"),
            "max_lag_us": .string(String(format: "%.0f", maxLagMicros)),
            "connections": .string("\(status.networking.connections.count)"),
            "tick_rate": .string("\(status.simulation.tickRate)")
        ]

        logger.info("tick loop window", metadata: metadata)
    }
}
