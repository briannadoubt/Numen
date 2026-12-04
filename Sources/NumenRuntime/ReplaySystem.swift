import Foundation
import NumenCore
import NumenSimulation

/// Stream-oriented recorder that writes replay events to disk with minimal
/// allocations. When disabled, all methods become no-ops to keep the runtime
/// hot path lean.
public actor ReplayRecorder {
    public enum RecorderState: Sendable {
        case idle
        case active(URL)
        case finished(URL)
    }

    private let storageURL: URL
    private let handle: FileHandle
    private var metadata: ReplayCaptureMetadata
    private var eventCount: Int = 0
    private var maxTick: Tick = .zero
    private var state: RecorderState = .idle
    private var closed = false
    private var writeErrorCount: Int = 0

    public init(configuration: EngineConfiguration, storageURL: URL? = nil, randomSeed: UInt64 = 0) throws {
        let directory = storageURL ?? Self.defaultStorageDirectory()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let identifier = UUID()
        let file = directory.appendingPathComponent("replay-\(identifier.uuidString).\(ReplayCaptureCodec.fileExtension)")
        _ = FileManager.default.createFile(atPath: file.path, contents: nil)

        self.storageURL = file
        self.metadata = ReplayCaptureMetadata(
            id: identifier,
            engineConfiguration: configuration,
            randomSeed: randomSeed
        )
        self.handle = try FileHandle(forWritingTo: file)

        try handle.write(ReplayCaptureCodec.encodeHeader(metadata))
        state = .active(file)
    }

    deinit {
        try? handle.close()
    }

    public func currentState() -> RecorderState { state }

    public func recordCommands(_ commands: [PlayerCommand]) {
        guard !commands.isEmpty else { return }
        for command in commands {
            append(.command(ReplayCommandRecord(tick: command.tick, command: command)))
        }
    }

    public func recordSnapshot(_ emission: SnapshotDeltaGenerator.SnapshotEmission) {
        let record = ReplaySnapshotRecord(
            tick: emission.snapshot.tick,
            timestamp: emission.snapshot.timestamp,
            reason: emission.reason.label,
            snapshot: emission.snapshot
        )
        append(.snapshot(record))
    }

    /// Finalizes the capture and writes a footer. Subsequent calls are ignored.
    @discardableResult
    public func finish(notes: [String: String] = [:]) throws -> ReplayCaptureMetadata {
        guard !closed else { return metadata }
        let totalEvents = eventCount
        metadata.durationTicks = maxTick.rawValue
        metadata.totalEvents = totalEvents
        metadata.notes.merge(notes) { _, rhs in rhs }

        let footer = ReplaySessionFooter(
            lastTick: maxTick,
            eventCount: totalEvents,
            notes: metadata.notes
        )
        // Write footer without counting it as part of the recorded event total.
        guard !closed else { return metadata }
        let footerEvent = ReplayEvent.sessionEnd(footer)
        do {
            try handle.write(ReplayCaptureCodec.encodeEvent(footerEvent))
        } catch {
            // swallow to keep runtime path resilient
        }
        try handle.synchronize()
        try handle.close()
        state = .finished(storageURL)
        closed = true
        return metadata
    }

    // MARK: - Private

    private func append(_ event: ReplayEvent) {
        guard !closed else { return }
        do {
            try handle.write(ReplayCaptureCodec.encodeEvent(event))
            eventCount &+= 1
            if let tick = event.associatedTick {
                if tick > maxTick {
                    maxTick = tick
                }
            }
        } catch {
            // Track error count so metadata can indicate incomplete recording.
            // Don't crash - game stability is more important than replay integrity.
            writeErrorCount &+= 1
        }
    }

    /// Returns true if any write errors occurred during recording.
    public var hasWriteErrors: Bool { writeErrorCount > 0 }

    /// Number of events that failed to write.
    public var droppedEventCount: Int { writeErrorCount }

    private static func defaultStorageDirectory() -> URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        return base.appendingPathComponent("numen-replays", isDirectory: true)
    }
}

private extension ReplayEvent {
    var associatedTick: Tick? {
        switch self {
        case .command(let record):
            return record.tick
        case .snapshot(let record):
            return record.tick
        case .sessionEnd(let footer):
            return footer.lastTick
        }
    }
}

private extension SnapshotDeltaGenerator.TriggerReason {
    var label: String {
        switch self {
        case .bootstrapping: return "bootstrapping"
        case .forced: return "forced"
        case let .interval(ticks): return "interval@\(ticks)"
        case let .manual(label?): return label
        case .manual: return "manual"
        }
    }
}

// MARK: - Verification

/// Replays a capture against the deterministic simulation pipeline and reports
/// any mismatches against recorded snapshots.
public struct ReplayVerifier: Sendable {
    public struct Result: Sendable, Equatable {
        public var isDeterministic: Bool { mismatches.isEmpty }
        public var mismatches: [Mismatch]
        public var verifiedSnapshots: Int
        public var verifiedCommands: Int
        public var lastTick: Tick
    }

    public struct Mismatch: Sendable, Equatable {
        public var tick: Tick
        public var description: String
    }

    public static func verify(fileAt url: URL, configurationOverride: EngineConfiguration? = nil) throws -> Result {
        let capture = try ReplayCaptureCodec.load(from: url)
        return verify(capture: capture, configurationOverride: configurationOverride)
    }

    public static func verify(capture: ReplayCapture, configurationOverride: EngineConfiguration? = nil) -> Result {
        let resolved = capture.resolvedMetadata
        let configuration = configurationOverride ?? resolved.engineConfiguration
        var world = WorldState(
            parameters: WorldState.Parameters(
                fixedTimeStep: configuration.simulation.fixedTimeStep,
                randomSeed: resolved.randomSeed,
                maxEntityCount: WorldState.Parameters().maxEntityCount,
                snapshotVersion: WorldState.Parameters().snapshotVersion,
                input: configuration.simulation.ticksPerSecond > 0 ? WorldState.Parameters().input : .standard
            )
        )

        var movementSystem = MovementSystem()
        var commandsByTick: [Tick: [PlayerCommand]] = [:]
        var snapshotRecords: [ReplaySnapshotRecord] = []
        var totalCommands = 0

        for event in capture.events {
            switch event {
            case .command(let record):
                totalCommands &+= 1
                commandsByTick[record.tick, default: []].append(record.command)
            case .snapshot(let record):
                snapshotRecords.append(record)
            case .sessionEnd:
                continue
            }
        }

        snapshotRecords.sort { $0.tick.rawValue < $1.tick.rawValue }
        var mismatches: [Mismatch] = []

        for record in snapshotRecords {
            stepWorld(&world, to: record.tick, commandsByTick: &commandsByTick, movementSystem: &movementSystem)
            let current = world.makeSnapshot()
            if current != record.snapshot {
                let description = "Snapshot mismatch at tick \(record.tick.rawValue)"
                mismatches.append(Mismatch(tick: record.tick, description: description))
            }
        }

        return Result(
            mismatches: mismatches,
            verifiedSnapshots: snapshotRecords.count,
            verifiedCommands: totalCommands,
            lastTick: snapshotRecords.last?.tick ?? .zero
        )
    }

    private static func stepWorld(
        _ world: inout WorldState,
        to targetTick: Tick,
        commandsByTick: inout [Tick: [PlayerCommand]],
        movementSystem: inout MovementSystem
    ) {
        while world.tick < targetTick {
            if let commands = commandsByTick.removeValue(forKey: world.tick) {
                InputApplication.apply(commands, to: &world)
            }
            movementSystem.step(world: &world)
            world.advanceTick()
        }
    }
}

// MARK: - File management utilities

/// Lightweight helper for CLI and tooling to inspect or mutate replay captures.
public struct ReplayCaptureManager {
    private let fileManager: FileManager

    public init(fileManager: FileManager = .default) {
        self.fileManager = fileManager
    }

    public func list(in directory: URL) throws -> [ReplayCaptureMetadata] {
        let contents = try fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        var metadata: [ReplayCaptureMetadata] = []
        for url in contents where url.pathExtension == ReplayCaptureCodec.fileExtension {
            if let capture = try? ReplayCaptureCodec.load(from: url) {
                metadata.append(capture.resolvedMetadata)
            }
        }
        return metadata.sorted { $0.createdAt < $1.createdAt }
    }

    @discardableResult
    public func trim(file url: URL, through tick: Tick) throws -> URL {
        let capture = try ReplayCaptureCodec.load(from: url)
        let filteredEvents = capture.events.filter { event in
            guard let eventTick = event.associatedTick else { return true }
            return eventTick <= tick
        }

        let (regeneratedEvents, regeneratedMetadata) = ReplayCaptureManager.regeneratedFooter(
            baseMetadata: capture.resolvedMetadata,
            events: filteredEvents
        )

        let trimmed = ReplayCapture(metadata: regeneratedMetadata, events: regeneratedEvents)
        let output = url.deletingPathExtension().appendingPathExtension("trimmed.\(ReplayCaptureCodec.fileExtension)")
        try ReplayCaptureCodec.write(trimmed, to: output)
        return output
    }

    @discardableResult
    public func annotate(file url: URL, notes: [String: String]) throws -> URL {
        let capture = try ReplayCaptureCodec.load(from: url)
        var updatedMetadata = capture.resolvedMetadata
        updatedMetadata.notes.merge(notes) { _, rhs in rhs }

        let (regeneratedEvents, regeneratedMetadata) = ReplayCaptureManager.regeneratedFooter(
            baseMetadata: updatedMetadata,
            events: capture.events
        )

        let annotated = ReplayCapture(metadata: regeneratedMetadata, events: regeneratedEvents)
        let output = url.deletingPathExtension().appendingPathExtension("annotated.\(ReplayCaptureCodec.fileExtension)")
        try ReplayCaptureCodec.write(annotated, to: output)
        return output
    }

    @discardableResult
    public func share(file url: URL, to directory: URL) throws -> URL {
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        let destination = directory.appendingPathComponent(url.lastPathComponent)
        if fileManager.fileExists(atPath: destination.path) {
            try fileManager.removeItem(at: destination)
        }
        try fileManager.copyItem(at: url, to: destination)
        return destination
    }

    // Regenerates a footer so duration/event counts/notes stay in sync after mutations.
    static func regeneratedFooter(
        baseMetadata: ReplayCaptureMetadata,
        events originalEvents: [ReplayEvent]
    ) -> ([ReplayEvent], ReplayCaptureMetadata) {
        var events = originalEvents.filter { event in
            if case .sessionEnd = event { return false }
            return true
        }

        var metadata = baseMetadata
        var maxTick: Tick = .zero
        var totalEvents = 0
        for event in events {
            totalEvents &+= 1
            if let tick = event.associatedTick, tick > maxTick {
                maxTick = tick
            }
        }

        metadata.durationTicks = maxTick.rawValue
        metadata.totalEvents = totalEvents

        let footer = ReplayEvent.sessionEnd(
            ReplaySessionFooter(
                lastTick: maxTick,
                eventCount: totalEvents,
                notes: metadata.notes
            )
        )
        events.append(footer)
        return (events, metadata)
    }
}
