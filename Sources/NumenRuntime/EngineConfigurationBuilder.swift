import Foundation
import NumenCore

public extension NumenEngine {
    /// Fluent, codable builder that layers presets and targeted overrides on top of the
    /// lower-level `EngineConfiguration` value type. Usage:
    ///
    /// ```swift
    /// let configuration = NumenEngine.Configuration.host
    ///     .tickRate(120)
    ///     .transport(.commands, endpoint: .init(host: "10.0.0.12", port: 9_000))
    ///     .rendererEnabled(true, callbackDispatch: .mainActor)
    ///     .diagnosticsVerbosity(.debug)
    ///     .replay { $0.isRecordingEnabled = true }
    ///
    /// let engine = NumenEngine(configuration: configuration)
    /// ```
    struct Configuration: Sendable, Codable, Equatable {
        public enum Preset: String, Codable, Sendable {
            case singlePlayer
            case host
            case client
            case dedicatedServer
            case custom
        }

        public private(set) var preset: Preset
        private var storage: EngineConfiguration

        /// Exposes the underlying value-type configuration for direct inspection or persistence.
        public var engineConfiguration: EngineConfiguration { storage }

        public init(preset: Preset = .singlePlayer) {
            self.preset = preset
            self.storage = Configuration.makePreset(preset)
        }

        public init(legacy: EngineConfiguration) {
            self.preset = .custom
            self.storage = legacy
        }

        private init(preset: Preset, storage: EngineConfiguration) {
            self.preset = preset
            self.storage = storage
        }

        public static var singlePlayer: Configuration { Configuration(preset: .singlePlayer) }
        public static var host: Configuration { Configuration(preset: .host) }
        public static var client: Configuration { Configuration(preset: .client) }
        public static var dedicatedServer: Configuration { Configuration(preset: .dedicatedServer) }
        public static func custom(_ base: EngineConfiguration = EngineConfiguration.defaultDesktop) -> Self {
            Configuration(preset: .custom, storage: base)
        }

        @discardableResult
        public func tickRate(_ ticksPerSecond: UInt16, interpolationDelayTicks: UInt16? = nil) -> Self {
            modifying { configuration in
                configuration.simulation.ticksPerSecond = ticksPerSecond
                if let interpolationDelayTicks {
                    configuration.simulation.interpolationDelayTicks = interpolationDelayTicks
                }
            }
        }

        @discardableResult
        public func authority(_ mode: EngineAuthorityMode) -> Self {
            modifying { $0.networking.authorityMode = mode }
        }

        @discardableResult
        public func transport(_ role: NetworkConfiguration.EndpointRole, endpoint: NetworkEndpoint) -> Self {
            modifying { $0.networking.setEndpoint(endpoint, for: role) }
        }

        @discardableResult
        public func rendererEnabled(_ isEnabled: Bool, callbackDispatch: RealityKitHookConfiguration.CallbackDispatch? = nil) -> Self {
            modifying { configuration in
                configuration.renderer.isRendererEnabled = isEnabled
                if let callbackDispatch { configuration.renderer.callbackDispatch = callbackDispatch }
            }
        }

        @discardableResult
        public func diagnosticsVerbosity(_ verbosity: DebugConfiguration.Verbosity) -> Self {
            modifying { $0.debug.logVerbosity = verbosity }
        }

        @discardableResult
        public func replay(_ mutate: (inout ReplayConfiguration) -> Void) -> Self {
            modifying { mutate(&$0.replay) }
        }

        @discardableResult
        public func networking(_ mutate: (inout NetworkConfiguration) -> Void) -> Self {
            modifying { mutate(&$0.networking) }
        }

        @discardableResult
        public func renderer(_ mutate: (inout RealityKitHookConfiguration) -> Void) -> Self {
            modifying { mutate(&$0.renderer) }
        }

        @discardableResult
        public func prediction(_ mutate: (inout PredictionConfiguration) -> Void) -> Self {
            modifying { mutate(&$0.prediction) }
        }

        @discardableResult
        public func debug(_ mutate: (inout DebugConfiguration) -> Void) -> Self {
            modifying { mutate(&$0.debug) }
        }

        /// Returns a frozen `EngineConfiguration` for consumption by the runtime.
        public func build() -> EngineConfiguration {
            storage
        }

        /// Persist the configuration to disk using stable, pretty-printed JSON.
        public func write(to url: URL) throws {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(self).write(to: url)
        }

        /// Loads a previously persisted configuration from disk.
        public init(contentsOf url: URL) throws {
            let data = try Data(contentsOf: url)
            self = try JSONDecoder().decode(Configuration.self, from: data)
        }
    }

    /// Convenience initializer so callers can pass the fluent configuration builder directly.
    init(configuration: Configuration, hooks: Hooks = Hooks()) {
        self.init(config: configuration.build(), hooks: hooks)
    }
}

public extension EngineConfiguration {
    /// Bridges legacy Phase 1 configuration structs into the fluent builder.
    var asFluentConfiguration: NumenEngine.Configuration {
        NumenEngine.Configuration(legacy: self)
    }
}

private extension NumenEngine.Configuration {
    static func makePreset(_ preset: Preset) -> EngineConfiguration {
        switch preset {
        case .singlePlayer:
            return .singlePlayer
        case .host:
            return .defaultDesktop
        case .client:
            var config = EngineConfiguration.defaultDesktop
            config.networking.autoConnect = true
            config.networking.supportsPeerToPeerFallback = true
            config.prediction.isPredictionEnabled = true
            config.prediction.allowsStateReconciliation = true
            config.renderer.isRendererEnabled = true
            return config
        case .dedicatedServer:
            return .defaultDedicatedServer
        case .custom:
            return EngineConfiguration.defaultDesktop
        }
    }

    func modifying(_ update: (inout EngineConfiguration) -> Void) -> Self {
        var copy = self
        update(&copy.storage)
        copy.preset = .custom
        return copy
    }
}
