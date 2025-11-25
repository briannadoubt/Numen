import Foundation
import Testing
import NumenCore
@testable import NumenRuntime
@testable import NumenSimulation
@testable import NumenServer

@Suite("Headless server harness")
struct HeadlessHarnessTests {
    @Test func deterministicSnapshotsAndDeltasRemainStable() async throws {
        let script = HeadlessServerHarness.CommandScript.baseline()

        let first = try await HeadlessServerHarness.run(script: script)
        let second = try await HeadlessServerHarness.run(script: script)

        #expect(first.frames.count == second.frames.count)
        for (lhs, rhs) in zip(first.frames, second.frames) {
            #expect(lhs.snapshot == rhs.snapshot)
            #expect(lhs.delta == rhs.delta)
        }

        #expect(first.metrics.averageTickMicros > 0)
    }

    @Test func harnessReportsMetricsAndWritesTrace() async throws {
        let script = HeadlessServerHarness.CommandScript.baseline()
        let traceURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("numen-harness")
            .appendingPathComponent("trace-\(UUID().uuidString).json")

        let result = try await HeadlessServerHarness.run(script: script, traceOutput: traceURL)

        #expect(result.metrics.maxTickMicros > 0)
        #expect(result.metrics.residentMemoryBytes > 0)
        #expect(FileManager.default.fileExists(atPath: traceURL.path))

        let data = try Data(contentsOf: traceURL)
        #expect(!data.isEmpty)
    }
}
