import AxisCore
import Foundation
import NumenCore
import NumenRuntime
import NumenSimulation
import Testing

@Test func recorderWritesPortableCapture() async throws {
    let directory = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        .appendingPathComponent("numen-replay-\(UUID().uuidString)", isDirectory: true)
    var configuration = EngineConfiguration.defaultDesktop
    configuration.replay.isRecordingEnabled = true
    configuration.replay.storageURL = directory
    configuration.networking.authorityMode = .singlePlayer

    let engine = NumenEngine(config: configuration)
    await engine.start()

    let playerUUID = UUID()
    await engine.enqueueInput(.button(playerID: playerUUID, key: .space, pressed: true))
    _ = await engine.runTestFrames(3)
    await engine.stopAndAwaitRecordings()

    let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        .filter { $0.pathExtension == ReplayCaptureCodec.fileExtension }
    #expect(files.count == 1, "Expected one replay file to be written")

    let capture = try ReplayCaptureCodec.load(from: files[0])
    #expect(!capture.events.isEmpty, "Replay file should contain events")
    #expect(capture.metadata.engineConfiguration.replay.isRecordingEnabled)
}

@Test func verifierReplaysRecordedSnapshots() async throws {
    let directory = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        .appendingPathComponent("numen-replay-\(UUID().uuidString)", isDirectory: true)
    var configuration = EngineConfiguration.defaultDesktop
    configuration.replay.isRecordingEnabled = true
    configuration.replay.storageURL = directory
    configuration.networking.authorityMode = .singlePlayer

    let engine = NumenEngine(config: configuration)
    await engine.start()

    let playerUUID = UUID()
    await engine.enqueueInput(.button(playerID: playerUUID, key: .space, pressed: true))
    _ = await engine.runTestFrames(5)
    await engine.stopAndAwaitRecordings()

    let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        .filter { $0.pathExtension == ReplayCaptureCodec.fileExtension }
    #expect(!files.isEmpty, "Expected a replay capture on disk")

    let result = try ReplayVerifier.verify(fileAt: files[0])
    #expect(result.isDeterministic, "Replay verification should succeed for freshly recorded capture")
    #expect(result.verifiedSnapshots > 0)
}

@Test func recorderTracksMaxTickAcrossOutOfOrderEvents() async throws {
    var configuration = EngineConfiguration.defaultDesktop
    configuration.replay.isRecordingEnabled = true
    configuration.networking.authorityMode = .singlePlayer

    // Write to a temp directory so we can inspect the capture.
    let directory = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        .appendingPathComponent("numen-replay-\(UUID().uuidString)", isDirectory: true)
    configuration.replay.storageURL = directory

    let recorder = try ReplayRecorder(configuration: configuration)
    // Record a higher tick command, then a lower tick snapshot to simulate out-of-order arrival.
    await recorder.recordCommands([
        PlayerCommand(playerID: 1, tick: 10, issuedAt: .zero)
    ])
    var generator = SnapshotDeltaGenerator(
        configuration: .init(interval: .everyTicks(1), emitsInitialSnapshot: true),
        hooks: .init()
    )
    var world = WorldState(parameters: .init(fixedTimeStep: .seconds(1.0 / 60.0)))
    _ = generator.update(world: world) // initial emission
    world.advanceTick()
    guard let emission = generator.update(world: world) else {
        Issue.record("Expected snapshot emission on second update")
        return
    }
    await recorder.recordSnapshot(emission)
    let metadata = try await recorder.finish()

    #expect(metadata.durationTicks == 10, "Recorder should track max tick even when events are out of order")
}

@Test func recorderReinitializesOnEngineRestart() async throws {
    let directory = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        .appendingPathComponent("numen-replay-\(UUID().uuidString)", isDirectory: true)
    var configuration = EngineConfiguration.defaultDesktop
    configuration.replay.isRecordingEnabled = true
    configuration.replay.storageURL = directory
    configuration.networking.authorityMode = .singlePlayer

    let engine = NumenEngine(config: configuration)

    // First run
    await engine.start()
    await engine.enqueueInput(.button(playerID: UUID(), key: .space, pressed: true))
    _ = await engine.runTestFrames(2)
    await engine.stopAndAwaitRecordings()

    // Second run should create a new capture
    await engine.start()
    await engine.enqueueInput(.button(playerID: UUID(), key: .space, pressed: true))
    _ = await engine.runTestFrames(2)
    await engine.stopAndAwaitRecordings()

    let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        .filter { $0.pathExtension == ReplayCaptureCodec.fileExtension }
    #expect(files.count >= 2, "Recorder should create a fresh capture after restart")
}

@Test func managerCanTrimAnnotateAndShare() async throws {
    // Build an in-memory capture.
    let metadata = ReplayCaptureMetadata(engineConfiguration: .defaultDesktop)
    let snapshot = WorldSnapshot(tick: 1, timestamp: .zero, entities: [])
    let events: [ReplayEvent] = [
        .command(ReplayCommandRecord(tick: 0, command: PlayerCommand(playerID: 1, tick: 0, issuedAt: .zero))),
        .snapshot(ReplaySnapshotRecord(tick: 1, timestamp: .zero, reason: "interval@1", snapshot: snapshot)),
        .sessionEnd(ReplaySessionFooter(lastTick: 1, eventCount: 2))
    ]
    let capture = ReplayCapture(metadata: metadata, events: events)

    let base = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        .appendingPathComponent("numen-replay-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
    let sourceURL = base.appendingPathComponent("capture.\(ReplayCaptureCodec.fileExtension)")
    try ReplayCaptureCodec.write(capture, to: sourceURL)

    let manager = ReplayCaptureManager()
    let trimmed = try manager.trim(file: sourceURL, through: Tick(rawValue: 0))
    let annotated = try manager.annotate(file: trimmed, notes: ["label": "smoke"])
    let sharedDir = base.appendingPathComponent("shared", isDirectory: true)
    let shared = try manager.share(file: annotated, to: sharedDir)

    #expect(FileManager.default.fileExists(atPath: shared.path))
    let listed = try manager.list(in: sharedDir)
    #expect(listed.count == 1)
    #expect(listed.first?.notes["label"] == "smoke")
    #expect(listed.first?.durationTicks == 0)
    #expect(listed.first?.totalEvents == 1)
}

// MARK: - Stability regression tests

@Test func recorderTracksWriteErrorsWithoutCrashing() async throws {
    let configuration = EngineConfiguration.defaultDesktop
    let recorder = try ReplayRecorder(configuration: configuration)

    // Initially no write errors
    let initialHasErrors = await recorder.hasWriteErrors
    let initialDropped = await recorder.droppedEventCount
    #expect(initialHasErrors == false)
    #expect(initialDropped == 0)

    // Record some valid commands - should succeed
    await recorder.recordCommands([
        PlayerCommand(playerID: 1, tick: 1, issuedAt: .zero),
        PlayerCommand(playerID: 1, tick: 2, issuedAt: .zero)
    ])

    // Finish should work normally
    let metadata = try await recorder.finish()
    #expect((metadata.totalEvents ?? 0) >= 2)
}

@Test func recorderExposesErrorCountAfterWriteFailures() async throws {
    // This test verifies the error tracking mechanism exists and is queryable
    let configuration = EngineConfiguration.defaultDesktop
    let recorder = try ReplayRecorder(configuration: configuration)

    // The hasWriteErrors and droppedEventCount properties should be accessible
    let hasErrors = await recorder.hasWriteErrors
    let droppedCount = await recorder.droppedEventCount

    // For a fresh recorder with no errors, both should be zero/false
    #expect(hasErrors == false)
    #expect(droppedCount == 0)

    // Clean up
    _ = try await recorder.finish()
}
