import Testing
import NumenCore
@testable import NumenRuntime
import NumenSimulation

@Suite("Server tick loop parity")
struct ServerTickLoopParityTests {
    @Test func dedicatedServerSharesSchedulerShapeWithHost() async {
        var serverConfig = EngineConfiguration.defaultDedicatedServer
        serverConfig.simulation.ticksPerSecond = 60
        serverConfig.prediction.isPredictionEnabled = false
        serverConfig.renderer.isRendererEnabled = false

        var hostConfig = serverConfig
        hostConfig.networking.authorityMode = .hostAuthority

        let server = NumenEngine(config: serverConfig)
        let host = NumenEngine(config: hostConfig)
        let delta = serverConfig.simulation.fixedTimeStep

        let serverSamples = await server.runTestFrames(3, delta: delta, applySleepStrategy: false)
        let hostSamples = await host.runTestFrames(3, delta: delta, applySleepStrategy: false)

        #expect(serverSamples.count == hostSamples.count)
        for (serverSample, hostSample) in zip(serverSamples, hostSamples) {
            #expect(serverSample.targetDelta == hostSample.targetDelta)
            #expect(serverSample.processedTicks == hostSample.processedTicks)
            #expect(serverSample.phases.map(phaseKey) == hostSample.phases.map(phaseKey))
        }
    }

    private func phaseKey(_ phase: RuntimeLoopSample.Phase) -> String {
        switch phase {
        case .pollInput: return "poll"
        case .applyInput: return "apply"
        case .stepSimulation(let tick): return "step-\(tick.rawValue)"
        case .pumpNetwork(let tick): return "pump-\(tick.rawValue)"
        case .dispatchRenderer(let tick):
            if let tick { return "render-\(tick.rawValue)" }
            return "render-none"
        }
    }
}
