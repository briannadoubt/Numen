import Foundation

/// Describes a deterministic replay capture written by the runtime. The format
/// is newline-delimited JSON (NDJSON) where the first line is
/// `ReplayCaptureMetadata` followed by one `ReplayEvent` per line. This keeps
/// the on-disk representation portable and streamable for long sessions.
public struct ReplayCapture: Sendable, Equatable {
    public var metadata: ReplayCaptureMetadata
    public var events: [ReplayEvent]

    public init(metadata: ReplayCaptureMetadata, events: [ReplayEvent]) {
        self.metadata = metadata
        self.events = events
    }

    /// Returns metadata patched with any footer events (duration, notes).
    public var resolvedMetadata: ReplayCaptureMetadata {
        var merged = metadata
        guard let footer = events.compactMap({ event -> ReplaySessionFooter? in
            if case let .sessionEnd(footer) = event { return footer }
            return nil
        }).last else { return merged }

        merged.durationTicks = footer.lastTick.rawValue
        merged.totalEvents = footer.eventCount
        merged.notes.merge(footer.notes) { _, rhs in rhs }
        return merged
    }
}

/// Stable header written as the first line of a replay file.
public struct ReplayCaptureMetadata: Sendable, Codable, Equatable {
    public var id: UUID
    public var createdAt: Date
    public var schemaVersion: UInt8
    public var engineConfiguration: EngineConfiguration
    public var randomSeed: UInt64
    public var notes: [String: String]
    public var durationTicks: Tick.RawValue?
    public var totalEvents: Int?

    public init(
        id: UUID = UUID(),
        createdAt: Date = Date(),
        schemaVersion: UInt8 = 1,
        engineConfiguration: EngineConfiguration,
        randomSeed: UInt64 = 0,
        notes: [String: String] = [:],
        durationTicks: Tick.RawValue? = nil,
        totalEvents: Int? = nil
    ) {
        self.id = id
        self.createdAt = createdAt
        self.schemaVersion = schemaVersion
        self.engineConfiguration = engineConfiguration
        self.randomSeed = randomSeed
        self.notes = notes
        self.durationTicks = durationTicks
        self.totalEvents = totalEvents
    }
}

/// Canonical event envelope stored in a replay file.
public enum ReplayEvent: Sendable, Equatable {
    case command(ReplayCommandRecord)
    case snapshot(ReplaySnapshotRecord)
    case sessionEnd(ReplaySessionFooter)
}

/// Captures a normalized player command at a specific tick.
public struct ReplayCommandRecord: Sendable, Codable, Equatable {
    public var tick: Tick
    public var command: PlayerCommand

    public init(tick: Tick, command: PlayerCommand) {
        self.tick = tick
        self.command = command
    }
}

/// Captures a snapshot emission along with the trigger reason.
public struct ReplaySnapshotRecord: Sendable, Codable, Equatable {
    public var tick: Tick
    public var timestamp: SimTime
    public var reason: String
    public var snapshot: WorldSnapshot

    public init(tick: Tick, timestamp: SimTime, reason: String, snapshot: WorldSnapshot) {
        self.tick = tick
        self.timestamp = timestamp
        self.reason = reason
        self.snapshot = snapshot
    }
}

/// Footer record appended at the end of a capture so statistics can be read
/// without rewriting the header.
public struct ReplaySessionFooter: Sendable, Codable, Equatable {
    public var lastTick: Tick
    public var eventCount: Int
    public var notes: [String: String]

    public init(lastTick: Tick, eventCount: Int, notes: [String: String] = [:]) {
        self.lastTick = lastTick
        self.eventCount = eventCount
        self.notes = notes
    }
}

// MARK: - Codable support

extension ReplayEvent: Codable {
    private enum CodingKeys: String, CodingKey {
        case type
        case command
        case snapshot
        case footer
    }

    private enum EventType: String, Codable {
        case command
        case snapshot
        case sessionEnd
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case let .command(record):
            try container.encode(EventType.command, forKey: .type)
            try container.encode(record, forKey: .command)
        case let .snapshot(record):
            try container.encode(EventType.snapshot, forKey: .type)
            try container.encode(record, forKey: .snapshot)
        case let .sessionEnd(footer):
            try container.encode(EventType.sessionEnd, forKey: .type)
            try container.encode(footer, forKey: .footer)
        }
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let type = try container.decode(EventType.self, forKey: .type)
        switch type {
        case .command:
            let record = try container.decode(ReplayCommandRecord.self, forKey: .command)
            self = .command(record)
        case .snapshot:
            let record = try container.decode(ReplaySnapshotRecord.self, forKey: .snapshot)
            self = .snapshot(record)
        case .sessionEnd:
            let footer = try container.decode(ReplaySessionFooter.self, forKey: .footer)
            self = .sessionEnd(footer)
        }
    }
}

// MARK: - Codec helpers

public enum ReplayCaptureCodecError: LocalizedError {
    case missingHeader
    case malformedLine(String)

    public var errorDescription: String? {
        switch self {
        case .missingHeader:
            return "Replay file missing header metadata"
        case .malformedLine(let line):
            return "Replay file contains malformed line: \(line)"
        }
    }
}

public enum ReplayCaptureCodec {
    public static let fileExtension = "ndjson"

    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }()

    private static let decoder: JSONDecoder = JSONDecoder()

    /// Encodes a metadata header as NDJSON (with trailing newline).
    public static func encodeHeader(_ metadata: ReplayCaptureMetadata) throws -> Data {
        var data = try encoder.encode(metadata)
        data.append(0x0a) // newline
        return data
    }

    /// Encodes a single event as NDJSON (with trailing newline).
    public static func encodeEvent(_ event: ReplayEvent) throws -> Data {
        var data = try encoder.encode(event)
        data.append(0x0a)
        return data
    }

    /// Writes a full capture (header + events) to disk.
    public static func write(_ capture: ReplayCapture, to url: URL) throws {
        var buffer = Data()
        buffer.append(try encodeHeader(capture.metadata))
        for event in capture.events {
            buffer.append(try encodeEvent(event))
        }
        try buffer.write(to: url, options: .atomic)
    }

    /// Loads a capture from disk.
    public static func load(from url: URL) throws -> ReplayCapture {
        let data = try Data(contentsOf: url)
        return try decodeLines(from: data)
    }

    /// Decodes an in-memory NDJSON buffer into a capture.
    public static func decodeLines(from data: Data) throws -> ReplayCapture {
        guard let rawString = String(data: data, encoding: .utf8) else {
            throw ReplayCaptureCodecError.malformedLine("<non-utf8 data>")
        }
        let lines = rawString.split(separator: "\n", omittingEmptySubsequences: true)
        guard let headerLine = lines.first else { throw ReplayCaptureCodecError.missingHeader }

        let headerData = Data(headerLine.utf8)
        let metadata = try decoder.decode(ReplayCaptureMetadata.self, from: headerData)

        var events: [ReplayEvent] = []
        events.reserveCapacity(max(0, lines.count - 1))
        for line in lines.dropFirst() {
            let eventData = Data(line.utf8)
            do {
                let event = try decoder.decode(ReplayEvent.self, from: eventData)
                events.append(event)
            } catch {
                throw ReplayCaptureCodecError.malformedLine(String(line))
            }
        }

        return ReplayCapture(metadata: metadata, events: events)
    }
}
