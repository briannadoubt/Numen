@preconcurrency import Dispatch
import Foundation
import Logging
import NumenRuntime

#if os(Linux)
import Glibc
#else
import Darwin
#endif

struct ServerLifecycle {
    private let engine: NumenEngine
    private let logger: Logger

    init(engine: NumenEngine) {
        self.engine = engine
        self.logger = Logger(label: "NumenServer")
    }

    func run() async {
        logger.info("Starting NumenServer runtime…")
        await engine.start()
        logger.info("Runtime started; awaiting termination signal (Ctrl+C)")

        let signalStream = SignalListener(signals: [SIGINT, SIGTERM])
        for await signal in signalStream {
            logger.info("Received signal \(signal); shutting down")
            break
        }

        await engine.stop()
        logger.info("NumenServer stopped. Goodbye.")
    }
}

private final class SignalListener: AsyncSequence {
    typealias Element = Int32

    private let stream: AsyncStream<Int32>
    private var sources: [DispatchSourceSignal] = []

    init(signals: [Int32]) {
        var localSources: [DispatchSourceSignal] = []
        stream = AsyncStream { continuation in
            for signalValue in signals {
                signal(signalValue, SIG_IGN)
                let source = DispatchSource.makeSignalSource(signal: signalValue)
                source.setEventHandler {
                    continuation.yield(signalValue)
                }
                source.setCancelHandler {
                    signal(signalValue, SIG_DFL)
                }
                source.resume()
                localSources.append(source)
            }

            let sources = localSources
            continuation.onTermination = { @Sendable _ in
                sources.forEach { $0.cancel() }
            }
        }

        self.sources = localSources
    }

    func makeAsyncIterator() -> AsyncStream<Int32>.Iterator {
        stream.makeAsyncIterator()
    }
}
