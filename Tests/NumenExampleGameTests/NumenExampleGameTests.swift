import Foundation
import Testing
@testable import NumenExampleGame

@Test func exampleGameBootstrapsAndRuns() async throws {
    let bootstrap = ExampleGameBootstrap(mode: .singlePlayer)
    let engine = bootstrap.makeEngine()
    defer { Task { await engine.stop() } }

    await bootstrap.seedWorld(engine)
    await engine.start()
    _ = await engine.runTestFrames(3)

    let status = await engine.subsystemStatus()
    #expect(status.simulation.currentTick.rawValue > 0)
}
