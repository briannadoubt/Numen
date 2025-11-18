import Foundation
import NumenCore
import NumenNetwork
import NumenSimulation

/// `NumenEngine` coordinates the runtime loop. For now it primarily captures configuration data so
/// scaffolding tools and early adopters can spin up deterministic test harnesses.
public actor NumenEngine {
    public enum State: Sendable {
        case idle
        case running
        case stopped
    }

    public typealias Config = EngineConfiguration

    public let config: Config
    public private(set) var state: State = .idle

    public init(config: Config = .defaultDesktop) {
        self.config = config
    }

    /// Updates local bookkeeping to reflect that the runtime loop started. Subsequent work will wire
    /// in the simulation/networking loops but the configuration plumbing is in place now.
    public func start() {
        state = .running
    }

    /// Pauses all runtime work. Rendering/network transports are still configured via `config`.
    public func stop() {
        state = .stopped
    }

    /// Handy summary for debugging overlays and integration tests.
    public func descriptor() -> RuntimeDescriptor {
        RuntimeDescriptor(
            authorityMode: config.networking.authorityMode,
            rendererEnabled: config.renderer.isRendererEnabled,
            tickRate: config.simulation.ticksPerSecond,
            predictionEnabled: config.prediction.isPredictionEnabled,
            networkEndpoints: NetworkConfiguration.EndpointRole.allCases.compactMap { role in
                guard let endpoint = config.networking.endpoint(for: role) else { return nil }
                return "\(role.rawValue): \(endpoint.addressDescription)"
            }
        )
    }

    public struct RuntimeDescriptor: Sendable, Equatable {
        public var authorityMode: EngineAuthorityMode
        public var rendererEnabled: Bool
        public var tickRate: UInt16
        public var predictionEnabled: Bool
        public var networkEndpoints: [String]
    }
}

// MARK: - Default presets

public extension EngineConfiguration {
    /// Desktop default (macOS/iPad simulator) tuned for host-authority development sessions.
    static let defaultDesktop: EngineConfiguration = {
        var networking = NetworkConfiguration(
            authorityMode: .hostAuthority,
            autoConnect: false,
            supportsPeerToPeerFallback: true
        )
        networking.setEndpoint(
            NetworkEndpoint(host: "127.0.0.1", port: 9_000, transport: .udp),
            for: .commands
        )
        networking.setEndpoint(
            NetworkEndpoint(host: "127.0.0.1", port: 9_001, transport: .udp),
            for: .snapshots
        )
        networking.setEndpoint(
            NetworkEndpoint(host: "127.0.0.1", port: 9_002, transport: .udp),
            for: .timeSync
        )

        return EngineConfiguration(
            simulation: SimulationConfiguration(ticksPerSecond: 60, interpolationDelayTicks: 2),
            prediction: PredictionConfiguration(isPredictionEnabled: true, allowsStateReconciliation: true),
            networking: networking,
            renderer: RealityKitHookConfiguration(
                isRendererEnabled: true,
                automaticallyCreatesDefaultScene: true,
                interpolationDelayTicks: 2,
                callbackDispatch: .mainActor
            ),
            debug: DebugConfiguration(
                logVerbosity: .debug,
                enableDeterminismChecks: true,
                enableNetworkTracing: false,
                enableRuntimeMetrics: true
            )
        )
    }()

    /// Mobile/tablet default tuned for local single-player diagnostics.
    static let defaultDevice: EngineConfiguration = {
        EngineConfiguration(
            simulation: SimulationConfiguration(ticksPerSecond: 60, interpolationDelayTicks: 1),
            prediction: PredictionConfiguration(isPredictionEnabled: true, allowsStateReconciliation: false),
            networking: NetworkConfiguration(authorityMode: .singlePlayer, autoConnect: false),
            renderer: RealityKitHookConfiguration(
                isRendererEnabled: true,
                automaticallyCreatesDefaultScene: true,
                interpolationDelayTicks: 1,
                callbackDispatch: .mainActor
            ),
            debug: DebugConfiguration(
                logVerbosity: .info,
                enableDeterminismChecks: true,
                enableNetworkTracing: false,
                enableRuntimeMetrics: false
            )
        )
    }()

    /// Dedicated server default disables rendering and prediction while enabling more verbose logging.
    static let defaultDedicatedServer: EngineConfiguration = {
        var networking = NetworkConfiguration(
            authorityMode: .dedicatedServer,
            autoConnect: true,
            supportsPeerToPeerFallback: false,
            dedicatedServer: DedicatedServerOptions(
                regionHint: "iad",
                advertisesLobby: false,
                metricsEndpoint: URL(string: "https://metrics.numen.local/server")
            )
        )
        networking.setEndpoint(
            NetworkEndpoint(host: "0.0.0.0", port: 9_700, transport: .udp),
            for: .commands
        )
        networking.setEndpoint(
            NetworkEndpoint(host: "0.0.0.0", port: 9_701, transport: .udp),
            for: .snapshots
        )
        networking.setEndpoint(
            NetworkEndpoint(host: "0.0.0.0", port: 9_702, transport: .udp),
            for: .timeSync
        )
        networking.setEndpoint(
            NetworkEndpoint(host: "matchmaker.numen.local", port: 9_750, transport: .tcp, usesTLS: true, path: "/discover"),
            for: .discovery
        )

        return EngineConfiguration(
            simulation: SimulationConfiguration(ticksPerSecond: 30, interpolationDelayTicks: 0, maxStepBatchesPerFrame: 4, jitterBufferTicks: 6),
            prediction: PredictionConfiguration(isPredictionEnabled: false, allowsStateReconciliation: false, maxPredictionTicks: 0, reconciliationLookbackTicks: 0),
            networking: networking,
            renderer: RealityKitHookConfiguration(isRendererEnabled: false, automaticallyCreatesDefaultScene: false, interpolationDelayTicks: 0, callbackDispatch: .detached),
            debug: DebugConfiguration(
                logVerbosity: .info,
                enableDeterminismChecks: true,
                enableNetworkTracing: true,
                enableRuntimeMetrics: true
            )
        )
    }()
}
