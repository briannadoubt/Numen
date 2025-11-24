import Dispatch
import Foundation
import Logging
import NumenCore
import NumenNetwork
import NumenRuntime
import NumenSimulation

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

        let lifecycle = ServerLifecycle(engine: NumenEngine(config: configuration))
        await lifecycle.run()
        return 0
    } catch {
        fputs("numen-server error: \(error.localizedDescription)\n", stderr)
        fputs(ServerCLI.usage() + "\n", stderr)
        return 1
    }
}

Task {
    let code = await runServer(arguments: Array(CommandLine.arguments.dropFirst()))
    exit(code)
}

dispatchMain()
