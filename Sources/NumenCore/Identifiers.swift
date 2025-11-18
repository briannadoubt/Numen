/// Identifies a single entity inside the authoritative simulation state.
/// These IDs originate from NumenCore and flow through Simulation → Network → Runtime,
/// keeping the entity graph stable per project/ARCHITECTURE.md §3.1.
@frozen
public struct EntityID: Sendable, Hashable, Codable, ExpressibleByIntegerLiteral, Comparable {
    public typealias RawValue = UInt64
    public typealias IntegerLiteralType = RawValue

    public let rawValue: RawValue

    public init(rawValue: RawValue) {
        self.rawValue = rawValue
    }

    public init(integerLiteral value: RawValue) {
        self.init(rawValue: value)
    }

    public static let zero = EntityID(rawValue: 0)
    public static let invalid = EntityID(rawValue: .max)

    public var isValid: Bool { rawValue != Self.invalid.rawValue }

    public func advanced(by amount: RawValue = 1) -> EntityID {
        EntityID(rawValue: rawValue &+ amount)
    }

    public func next() -> EntityID { advanced() }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        self.init(rawValue: try container.decode(RawValue.self))
    }

    public static func < (lhs: EntityID, rhs: EntityID) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

/// Identifies a human or AI-controlled player. The small raw representation keeps
/// payloads compact while still supporting thousands of concurrent participants.
@frozen
public struct PlayerID: Sendable, Hashable, Codable, ExpressibleByIntegerLiteral, Comparable {
    public typealias RawValue = UInt32
    public typealias IntegerLiteralType = RawValue

    public let rawValue: RawValue

    public init(rawValue: RawValue) {
        self.rawValue = rawValue
    }

    public init(integerLiteral value: RawValue) {
        self.init(rawValue: value)
    }

    public static let zero = PlayerID(rawValue: 0)
    public static let invalid = PlayerID(rawValue: .max)

    public var isValid: Bool { rawValue != Self.invalid.rawValue }

    public func advanced(by amount: RawValue = 1) -> PlayerID {
        PlayerID(rawValue: rawValue &+ amount)
    }

    public func next() -> PlayerID { advanced() }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        self.init(rawValue: try container.decode(RawValue.self))
    }

    public static func < (lhs: PlayerID, rhs: PlayerID) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

/// Monotonically increasing counter describing the simulation step currently executing.
/// Ticks are integral to deterministic networking and runtime scheduling per the Phase 1 roadmap.
@frozen
public struct Tick: Sendable, Hashable, Codable, ExpressibleByIntegerLiteral, Comparable {
    public typealias RawValue = UInt64
    public typealias IntegerLiteralType = RawValue

    public let rawValue: RawValue

    public init(rawValue: RawValue) {
        self.rawValue = rawValue
    }

    public init(integerLiteral value: RawValue) {
        self.init(rawValue: value)
    }

    public static let zero = Tick(rawValue: 0)
    public static let invalid = Tick(rawValue: .max)

    public var isValid: Bool { rawValue != Self.invalid.rawValue }

    public func advanced(by amount: RawValue = 1) -> Tick {
        Tick(rawValue: rawValue &+ amount)
    }

    public func next() -> Tick { advanced() }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        self.init(rawValue: try container.decode(RawValue.self))
    }

    public static func < (lhs: Tick, rhs: Tick) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

/// Represents simulation time in microseconds since the beginning of the current match/session.
/// This keeps runtime, networking, and rendering layers aligned on a single deterministic clock.
@frozen
public struct SimTime: Sendable, Hashable, Codable, ExpressibleByIntegerLiteral, Comparable {
    public typealias RawValue = UInt64
    public typealias IntegerLiteralType = RawValue

    public let rawValue: RawValue

    public init(rawValue: RawValue) {
        self.rawValue = rawValue
    }

    public init(integerLiteral value: RawValue) {
        self.init(rawValue: value)
    }

    public static let zero = SimTime(rawValue: 0)
    public static let invalid = SimTime(rawValue: .max)
    public static let microsecondsPerSecond: RawValue = 1_000_000

    public var isValid: Bool { rawValue != Self.invalid.rawValue }

    public var seconds: Double {
        Double(rawValue) / Double(Self.microsecondsPerSecond)
    }

    public static func seconds(_ value: Double) -> SimTime {
        precondition(value >= 0, "SimTime cannot be negative")
        let microseconds = RawValue((value * Double(Self.microsecondsPerSecond)).rounded())
        return SimTime(rawValue: microseconds)
    }

    public func advanced(by amount: RawValue) -> SimTime {
        SimTime(rawValue: rawValue &+ amount)
    }

    public func advanced(by delta: SimTime) -> SimTime {
        advanced(by: delta.rawValue)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        self.init(rawValue: try container.decode(RawValue.self))
    }

public func advanced(bySeconds seconds: Double) -> SimTime {
        advanced(by: SimTime.seconds(seconds))
    }

    public static func < (lhs: SimTime, rhs: SimTime) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

extension EntityID: NumenBinaryCodable {
    public func encode(to encoder: inout NumenCodec.BinaryEncoder) throws {
        encoder.write(rawValue)
    }

    public init(from decoder: inout NumenCodec.BinaryDecoder) throws {
        self.init(rawValue: try decoder.readUInt64())
    }
}

extension PlayerID: NumenBinaryCodable {
    public func encode(to encoder: inout NumenCodec.BinaryEncoder) throws {
        encoder.write(rawValue)
    }

    public init(from decoder: inout NumenCodec.BinaryDecoder) throws {
        self.init(rawValue: try decoder.readUInt32())
    }
}

extension Tick: NumenBinaryCodable {
    public func encode(to encoder: inout NumenCodec.BinaryEncoder) throws {
        encoder.write(rawValue)
    }

    public init(from decoder: inout NumenCodec.BinaryDecoder) throws {
        self.init(rawValue: try decoder.readUInt64())
    }
}

extension SimTime: NumenBinaryCodable {
    public func encode(to encoder: inout NumenCodec.BinaryEncoder) throws {
        encoder.write(rawValue)
    }

    public init(from decoder: inout NumenCodec.BinaryDecoder) throws {
        self.init(rawValue: try decoder.readUInt64())
    }
}
