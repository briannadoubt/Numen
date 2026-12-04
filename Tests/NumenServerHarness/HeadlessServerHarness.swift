import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif
import NumenCore
import NumenRuntime
import NumenSimulation
@testable import NumenServer

/// Minimal headless runner that spins up the dedicated-server runtime, feeds scripted inputs,
/// and captures renderer/delta output for determinism checks. Everything stays in-process; no
/// graphics or network transports are required.
struct HeadlessServerHarness {
    struct Metrics: Sendable, Equatable {
        var averageTickMicros: Double
        var maxTickMicros: UInt64
        var residentMemoryBytes: UInt64
    }

    struct Result: Sendable {
        var frames: [RendererFrame]
        var diagnostics: [RuntimeDiagnosticsSnapshot]
        var loopSamples: [RuntimeLoopSample]
        var metrics: Metrics
    }

    struct CommandScript: Sendable {
        var description: String
        var fixedTimeStep: SimTime
        var ticksToSimulate: Int
        var playerUUID: UUID
        var commandsByTick: [Tick: [PlayerCommandPayload]]
        var worldBuilder: @Sendable (PlayerID) -> WorldState

        static func baseline() -> CommandScript {
            let playerUUID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
            let fixedStep = SimTime.seconds(0.020)
            let commands: [Tick: [PlayerCommandPayload]] = [
                0: [PlayerCommandPayload.button(playerID: playerUUID, key: .w, pressed: true)],
                1: [PlayerCommandPayload.button(playerID: playerUUID, key: .w, pressed: true)],
                2: [PlayerCommandPayload.button(playerID: playerUUID, key: .d, pressed: true)],
                3: [PlayerCommandPayload.button(playerID: playerUUID, key: .d, pressed: true)],
            ]

            return CommandScript(
                description: "baseline-forward-then-right",
                fixedTimeStep: fixedStep,
                ticksToSimulate: 10,
                playerUUID: playerUUID,
                commandsByTick: commands,
                worldBuilder: { playerID in
                    var world = WorldState(
                        parameters: WorldState.Parameters(
                            fixedTimeStep: fixedStep,
                            randomSeed: 0xC0FFEE
                        ),
                        collisionSpace: .empty
                    )
                    let entity = EntityState(
                        id: EntityID(rawValue: 1),
                        transform: SimTransform(
                            position: SimVec3(x: 0, y: 0, z: 0),
                            rotation: .zero,
                            scale: .one
                        ),
                        kinematics: .stationary,
                        attributes: .init(),
                        flags: [.isAuthoritative, .isPlayerControlled, .isVisible, .isDynamic],
                        controllingPlayer: playerID,
                        collision: .unitCube
                    )
                    world.upsert(entity: WorldState.Entity(state: entity))
                    return world
                }
            )
        }

        func loadOverrideTicks() -> Int {
            guard let override = ProcessInfo.processInfo.environment["NUMEN_HARNESS_TICKS"],
                  let parsed = Int(override),
                  parsed > 0 else { return ticksToSimulate }
            return parsed
        }

        func traceURL() -> URL? {
            guard let path = ProcessInfo.processInfo.environment["NUMEN_HARNESS_TRACE_PATH"], !path.isEmpty else {
                return nil
            }
            return URL(fileURLWithPath: path)
        }
    }

    private var script: CommandScript
    private var traceOutput: URL?

    init(script: CommandScript, traceOutput: URL? = nil) {
        self.script = script
        self.traceOutput = traceOutput ?? script.traceURL()
    }

    static func run(script: CommandScript, traceOutput: URL? = nil) async throws -> Result {
        let harness = HeadlessServerHarness(script: script, traceOutput: traceOutput)
        return try await harness.execute()
    }

    private func makeConfig() -> EngineConfiguration {
        var config = EngineConfiguration.defaultDedicatedServer
        // Keep the renderer callbacks enabled for snapshot/delta capture without attaching visuals.
        config.renderer.isRendererEnabled = true
        config.renderer.callbackDispatch = .detached
        config.renderer.automaticallyCreatesDefaultScene = false
        config.debug.logVerbosity = .warning
        config.debug.enableRuntimeMetrics = true
        config.debug.enableNetworkTracing = true
        return config
    }

    private func makeEngine(recorders: RecorderBundle) -> NumenEngine {
        var hooks = NumenEngine.Hooks()
        hooks.renderer = RendererCallbacks(onFrame: { frame in
            Task { await recorders.frames.append(frame) }
        })
        hooks.diagnostics = DiagnosticsCallbacks(onSnapshot: { snapshot in
            Task { await recorders.diagnostics.append(snapshot) }
        })

        let engine = NumenEngine(config: makeConfig(), hooks: hooks)
        return engine
    }

    private func enqueueCommands(for tick: Tick, engine: NumenEngine) async {
        guard let payloads = script.commandsByTick[tick] else { return }
        await engine.enqueueInputs(payloads)
    }

    private func primeWorld(_ engine: NumenEngine, playerID: PlayerID) async {
        await engine.updateWorldForTesting { world in
            world = script.worldBuilder(playerID)
        }
    }

    private func preparePlayerID(for engine: NumenEngine) async -> PlayerID {
        // Resolve the first player by submitting a no-op payload so the runtime allocates ID 0.
        let noop = PlayerCommandPayload.button(playerID: script.playerUUID, key: .space, pressed: false)
        await engine.enqueueInput(noop)
        _ = await engine.runTestFrames(1, delta: script.fixedTimeStep)
        guard let latest = await engine.latestLoopSample() else { return .zero }
        // The first enqueued command maps to PlayerID.zero; retain that mapping for the world.
        _ = latest
        return .zero
    }

    private func collectResidentMemoryBytes() -> UInt64 {
        #if canImport(Darwin)
        var info = mach_task_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: info) / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { infoPtr -> kern_return_t in
            infoPtr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), intPtr, &count)
            }
        }
        if result == KERN_SUCCESS {
            return UInt64(info.resident_size)
        }
        #elseif canImport(Glibc)
        var usage = rusage()
        if getrusage(__rusage_who_t(RUSAGE_SELF.rawValue), &usage) == 0 {
            return UInt64(usage.ru_maxrss) * 1024 // kilobytes -> bytes
        }
        #endif
        return 0
    }

    private func execute() async throws -> Result {
        let recorders = RecorderBundle()
        let engine = makeEngine(recorders: recorders)

        // Establish deterministic player mapping, then seed the world with that ID.
        let resolvedPlayerID = await preparePlayerID(for: engine)
        await primeWorld(engine, playerID: resolvedPlayerID)

        var loopSamples: [RuntimeLoopSample] = []
        let framesToRun = script.loadOverrideTicks()

        for rawTick in 0..<framesToRun {
            let tick = Tick(rawValue: UInt64(rawTick))
            await enqueueCommands(for: tick, engine: engine)
            let samples = await engine.runTestFrames(1, delta: script.fixedTimeStep)
            loopSamples.append(contentsOf: samples)
        }

        // Renderer and diagnostics callbacks are delivered on detached tasks, so wait
        // until both recorders stop growing before collecting results. A single
        // Task.yield() was not enough on loaded CI runners.
        await recorders.frames.waitUntilStable()
        await recorders.diagnostics.waitUntilStable()

        // Detached delivery does not preserve order; sort frames by tick.
        let frames = await recorders.frames.values()
            .sorted { $0.snapshot.tick.rawValue < $1.snapshot.tick.rawValue }
        let diagnostics = await recorders.diagnostics.values()
        let metrics = Metrics(
            averageTickMicros: averageTickDuration(loopSamples),
            maxTickMicros: maxTickDuration(loopSamples),
            residentMemoryBytes: collectResidentMemoryBytes()
        )

        let result = Result(
            frames: frames,
            diagnostics: diagnostics,
            loopSamples: loopSamples,
            metrics: metrics
        )

        if let traceOutput {
            try persistTrace(result, to: traceOutput)
        }

        return result
    }

    private func averageTickDuration(_ samples: [RuntimeLoopSample]) -> Double {
        guard !samples.isEmpty else { return 0 }
        let total = samples.reduce(0) { $0 + Double($1.hostDelta.rawValue) }
        return total / Double(samples.count)
    }

    private func maxTickDuration(_ samples: [RuntimeLoopSample]) -> UInt64 {
        samples.map { $0.hostDelta.rawValue }.max() ?? 0
    }

    private func persistTrace(_ result: Result, to url: URL) throws {
        let export = HarnessTrace(from: result)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(export)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url)
    }
}

// MARK: - Trace Export

private struct HarnessTrace: Codable {
    struct Frame: Codable {
        var tick: UInt64
        var hasDelta: Bool
        var reason: String
        var snapshotEntityCount: Int
    }

    struct Diagnostics: Codable {
        var tick: UInt64?
        var lagMicros: UInt64
        var connections: [Connection]
        var memoryBytes: UInt64

        struct Connection: Codable {
            var peer: String?
            var role: String
            var queuedCommands: Int
            var lastSnapshotTick: UInt64?
            var latencyP95Millis: Double?
        }
    }

    struct LoopSample: Codable {
        var frameIndex: UInt64
        var hostDeltaMicros: UInt64
        var targetDeltaMicros: UInt64
        var processedTicks: Int
        var warnings: [String]
    }

    var frames: [Frame]
    var diagnostics: [Diagnostics]
    var loopSamples: [LoopSample]

    init(from result: HeadlessServerHarness.Result) {
        self.frames = result.frames.map { frame in
            Frame(
                tick: frame.tick.rawValue,
                hasDelta: frame.delta != nil,
                reason: String(describing: frame.reason),
                snapshotEntityCount: frame.snapshot.entities.count
            )
        }

        self.diagnostics = result.diagnostics.map { snapshot in
            let connections = snapshot.status.networking.connections.map { connection in
                Diagnostics.Connection(
                    peer: connection.remotePeer?.label,
                    role: connection.role.rawValue,
                    queuedCommands: connection.queuedCommands,
                    lastSnapshotTick: connection.lastSnapshotTick?.rawValue,
                    latencyP95Millis: connection.diagnostics?.latencyP95Millis
                )
            }

            return Diagnostics(
                tick: snapshot.lastTick?.rawValue,
                lagMicros: snapshot.loopSample.lagAfterFrame.rawValue,
                connections: connections,
                memoryBytes: result.metrics.residentMemoryBytes
            )
        }

        self.loopSamples = result.loopSamples.map { sample in
            LoopSample(
                frameIndex: sample.frameIndex,
                hostDeltaMicros: sample.hostDelta.rawValue,
                targetDeltaMicros: sample.targetDelta.rawValue,
                processedTicks: sample.processedTicks,
                warnings: sample.warnings.map(String.init(describing:))
            )
        }
    }
}

// MARK: - Recorders

private actor Recorder<Element: Sendable> {
    private var storage: [Element] = []

    func append(_ element: Element) {
        storage.append(element)
    }

    func values() -> [Element] {
        storage
    }

    /// Polls until no new elements arrive for `quietPeriod`, or `timeout` elapses.
    func waitUntilStable(
        quietPeriod: Duration = .milliseconds(50),
        timeout: Duration = .seconds(2)
    ) async {
        let deadline = ContinuousClock.now + timeout
        var lastCount = storage.count
        var lastChange = ContinuousClock.now
        while ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(5))
            if storage.count != lastCount {
                lastCount = storage.count
                lastChange = ContinuousClock.now
            } else if ContinuousClock.now - lastChange >= quietPeriod {
                return
            }
        }
    }
}

private struct RecorderBundle {
    let frames = Recorder<RendererFrame>()
    let diagnostics = Recorder<RuntimeDiagnosticsSnapshot>()
}
