import Dispatch
import Foundation
import Logging
import NumenCore
import NumenNetwork
import NumenNetworkVapor
import NumenRuntime
import NumenSimulation

private struct StandardError: TextOutputStream {
    func write(_ string: String) {
        if let data = string.data(using: .utf8) {
            try? FileHandle.standardError.write(contentsOf: data)
        }
    }
}

private func runServer(arguments: [String]) async -> Int32 {
    do {
        let cliOptions = try ServerCLI.parse(arguments: arguments)
        if cliOptions.helpRequested {
            print(ServerCLI.usage())
            return 0
        }

        let resolver = ServerConfigurationResolver()
        let configuration = try resolver.resolve(using: cliOptions)
        LoggingBootstrapper.bootstrap(verbosity: cliOptions.logVerbosity ?? configuration.debug.logVerbosity)

        var hooks = NumenEngine.Hooks()
        let metricsReporter: ServerMetricsReporter?
        if configuration.debug.enableRuntimeMetrics {
            let reporter = ServerMetricsReporter(intervalSeconds: 5, logger: Logger(label: "NumenServer.TickLoop"))
            metricsReporter = reporter
            hooks.diagnostics = DiagnosticsCallbacks { snapshot in
                Task { await reporter.record(snapshot) }
            }
        } else {
            metricsReporter = nil
        }

        _ = metricsReporter // keep alive for the process lifetime

        let engine = NumenEngine(config: configuration, hooks: hooks)

        // Create and attach network transports based on CLI options
        let transportFactory = TransportFactory()
        let transports = await transportFactory.createAndAttachTransports(
            for: cliOptions,
            configuration: configuration,
            engine: engine
        )

        // Keep transports alive for the lifetime of the server
        _ = transports

        let lifecycle = ServerLifecycle(engine: engine)
        await lifecycle.run()
        return 0
    } catch {
        var stderrStream = StandardError()
        print("numen-server error: \(error.localizedDescription)", to: &stderrStream)
        print(ServerCLI.usage(), to: &stderrStream)
        return 1
    }
}

Task {
    let code = await runServer(arguments: Array(CommandLine.arguments.dropFirst()))
    exit(code)
}

dispatchMain()
