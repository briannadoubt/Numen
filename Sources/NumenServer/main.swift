import Dispatch
import Foundation
import Logging
import NumenCore
import NumenNetwork
import NumenRuntime
import NumenSimulation

private struct StandardError: TextOutputStream {
    static var stream = StandardError()
    func write(_ string: String) {
        fputs(string, stderr)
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

        let lifecycle = ServerLifecycle(engine: NumenEngine(config: configuration))
        await lifecycle.run()
        return 0
    } catch {
        print("numen-server error: \(error.localizedDescription)", to: &StandardError.stream)
        print(ServerCLI.usage(), to: &StandardError.stream)
        return 1
    }
}

Task {
    let code = await runServer(arguments: Array(CommandLine.arguments.dropFirst()))
    exit(code)
}

dispatchMain()
