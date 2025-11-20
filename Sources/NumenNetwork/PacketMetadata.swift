import NumenCore

/// Common validation errors shared across the networking packet definitions.
/// Keeping the enum consolidated avoids scattering ad-hoc `Error` types across
/// the packet structs and makes it easier for runtime layers to react to
/// failures (retry, drop connection, request resync, etc.).
public enum PacketValidationError: Error, Equatable {
    case unsupportedSchema(expected: UInt16, actual: UInt16)
    case invalidTick(Tick)
    case mismatchedChannel(expected: PacketHeader.Channel, actual: PacketHeader.Channel)
    case acknowledgementOutOfRange(sequence: UInt32, ack: UInt32)
    case reservedBitsNonZero
    case invalidPredictionWindow(authoritative: Tick, predicted: Tick)
    case invalidPredictionHorizon(UInt16)
    case rollbackExceedsHorizon(rollback: UInt16, horizon: UInt16)
    case inconsistentLatencySample
    case emptyPayload(String)
    case inconsistentPayload(String)
}

/// Header shared by all networking packets. The header intentionally keeps the
/// fields alignment-friendly (multiples of 16 bits) so Phase 4 can build binary
/// codecs without reworking the schema. The acknowledgement mask follows the
/// common "last-seen + bitmap" pattern popularized by modern transport layers
/// (QUIC, ENet, etc.).
@frozen
public struct PacketHeader: Sendable, Hashable, Codable {
    public static let currentSchemaVersion: UInt16 = 1

    public enum Channel: UInt8, Sendable, Codable, CaseIterable {
        case commands = 0x01
        case snapshots = 0x02
        case deltas = 0x03
        case timeSync = 0x04
    }

    public var schemaVersion: UInt16
    public var channel: Channel
    public var sequenceNumber: UInt32
    public var acknowledgedSequence: UInt32
    public var acknowledgementMask: UInt32
    public var tick: Tick
    public var reservedFlags: UInt16
    public var reserved: UInt16

    public init(
        schemaVersion: UInt16 = PacketHeader.currentSchemaVersion,
        channel: Channel,
        sequenceNumber: UInt32,
        acknowledgedSequence: UInt32 = 0,
        acknowledgementMask: UInt32 = 0,
        tick: Tick,
        reservedFlags: UInt16 = 0,
        reserved: UInt16 = 0
    ) {
        self.schemaVersion = schemaVersion
        self.channel = channel
        self.sequenceNumber = sequenceNumber
        self.acknowledgedSequence = acknowledgedSequence
        self.acknowledgementMask = acknowledgementMask
        self.tick = tick
        self.reservedFlags = reservedFlags
        self.reserved = reserved
    }

    /// Indicates whether the header matches the latest known schema version.
    public var usesCurrentSchema: Bool {
        schemaVersion == Self.currentSchemaVersion
    }

    /// Ensures the header adheres to the invariants expected by the rest of the
    /// networking stack. The helper returns `self` so callers can write
    /// `let header = try header.validate()` inline when piping packets around.
    @discardableResult
    public func validate(expectedChannel: Channel? = nil) throws -> PacketHeader {
        guard usesCurrentSchema else {
            throw PacketValidationError.unsupportedSchema(
                expected: Self.currentSchemaVersion,
                actual: schemaVersion
            )
        }

        if let expectedChannel, channel != expectedChannel {
            throw PacketValidationError.mismatchedChannel(
                expected: expectedChannel,
                actual: channel
            )
        }

        guard tick.isValid else {
            throw PacketValidationError.invalidTick(tick)
        }

        guard reservedFlags == 0, reserved == 0 else {
            throw PacketValidationError.reservedBitsNonZero
        }

        return self
    }
}

extension PacketHeader: NumenBinaryCodable {
    public func encode(to encoder: inout NumenCodec.BinaryEncoder) throws {
        encoder.write(schemaVersion)
        encoder.write(channel.rawValue)
        encoder.write(sequenceNumber)
        encoder.write(acknowledgedSequence)
        encoder.write(acknowledgementMask)
        try tick.encode(to: &encoder)
        encoder.write(reservedFlags)
        encoder.write(reserved)
    }

    public init(from decoder: inout NumenCodec.BinaryDecoder) throws {
        let schemaVersion = try decoder.readUInt16()
        let channelRaw = try decoder.readUInt8()
        guard let channel = Channel(rawValue: channelRaw) else {
            throw PacketValidationError.inconsistentPayload("unknown channel \(channelRaw)")
        }
        let sequenceNumber = try decoder.readUInt32()
        let acknowledgedSequence = try decoder.readUInt32()
        let acknowledgementMask = try decoder.readUInt32()
        let tick = try Tick(from: &decoder)
        let reservedFlags = try decoder.readUInt16()
        let reserved = try decoder.readUInt16()

        self.init(
            schemaVersion: schemaVersion,
            channel: channel,
            sequenceNumber: sequenceNumber,
            acknowledgedSequence: acknowledgedSequence,
            acknowledgementMask: acknowledgementMask,
            tick: tick,
            reservedFlags: reservedFlags,
            reserved: reserved
        )

        _ = try validate(expectedChannel: channel)
    }
}

/// Describes the ticks a peer is predicting locally versus the last known
/// authoritative tick that has been confirmed by the host. Command/delta
/// packets embed this metadata so the runtime knows whether speculative inputs
/// need to be replayed or rolled back.
@frozen
public struct PredictionWindow: Sendable, Hashable, Codable {
    public var lastAuthoritativeTick: Tick
    public var predictedTick: Tick
    public var predictionHorizon: UInt16
    public var rollbackAllowance: UInt16

    public init(
        lastAuthoritativeTick: Tick,
        predictedTick: Tick,
        predictionHorizon: UInt16,
        rollbackAllowance: UInt16 = 0
    ) {
        self.lastAuthoritativeTick = lastAuthoritativeTick
        self.predictedTick = predictedTick
        self.predictionHorizon = predictionHorizon
        self.rollbackAllowance = rollbackAllowance
    }

    /// Indicates how far into the future the sender is predicting.
    public var predictionLead: UInt64 {
        guard predictedTick >= lastAuthoritativeTick else { return 0 }
        return predictedTick.rawValue - lastAuthoritativeTick.rawValue
    }

    /// Returns `true` when the supplied tick falls inside the prediction window.
    public func contains(_ tick: Tick) -> Bool {
        guard tick >= lastAuthoritativeTick else { return false }
        let delta = tick.rawValue - lastAuthoritativeTick.rawValue
        return delta <= UInt64(predictionHorizon)
    }

    @discardableResult
    public func validate() throws -> PredictionWindow {
        guard lastAuthoritativeTick.isValid, predictedTick.isValid else {
            throw PacketValidationError.invalidPredictionWindow(
                authoritative: lastAuthoritativeTick,
                predicted: predictedTick
            )
        }

        guard predictedTick >= lastAuthoritativeTick else {
            throw PacketValidationError.invalidPredictionWindow(
                authoritative: lastAuthoritativeTick,
                predicted: predictedTick
            )
        }

        guard predictionHorizon > 0 else {
            throw PacketValidationError.invalidPredictionHorizon(predictionHorizon)
        }

        guard rollbackAllowance <= predictionHorizon else {
            throw PacketValidationError.rollbackExceedsHorizon(
                rollback: rollbackAllowance,
                horizon: predictionHorizon
            )
        }

        return self
    }
}

extension PredictionWindow: NumenBinaryCodable {
    public func encode(to encoder: inout NumenCodec.BinaryEncoder) throws {
        try lastAuthoritativeTick.encode(to: &encoder)
        try predictedTick.encode(to: &encoder)
        encoder.write(predictionHorizon)
        encoder.write(rollbackAllowance)
    }

    public init(from decoder: inout NumenCodec.BinaryDecoder) throws {
        let lastAuthoritativeTick = try Tick(from: &decoder)
        let predictedTick = try Tick(from: &decoder)
        let predictionHorizon = try decoder.readUInt16()
        let rollbackAllowance = try decoder.readUInt16()

        self.init(
            lastAuthoritativeTick: lastAuthoritativeTick,
            predictedTick: predictedTick,
            predictionHorizon: predictionHorizon,
            rollbackAllowance: rollbackAllowance
        )

        _ = try validate()
    }
}

/// Timestamp markers exchanged as part of the time-synchronization flow. The
/// fields mirror the canonical "send → receive → echo → receive" ping cycle so
/// round-trip/one-way latency and drift can be calculated without additional
/// bookkeeping.
@frozen
public struct LatencySample: Sendable, Hashable, Codable {
    public var localSentAt: SimTime
    public var remoteReceivedAt: SimTime
    public var remoteSentAt: SimTime
    public var localReceivedAt: SimTime

    public init(
        localSentAt: SimTime,
        remoteReceivedAt: SimTime,
        remoteSentAt: SimTime,
        localReceivedAt: SimTime
    ) {
        self.localSentAt = localSentAt
        self.remoteReceivedAt = remoteReceivedAt
        self.remoteSentAt = remoteSentAt
        self.localReceivedAt = localReceivedAt
    }

    /// Calculates a full round-trip latency measurement.
    public var roundTrip: SimTime {
        guard localReceivedAt >= localSentAt else { return .zero }
        return SimTime(rawValue: localReceivedAt.rawValue - localSentAt.rawValue)
    }

    /// Approximates a one-way latency figure by dividing the round-trip in half.
    public var estimatedOneWay: SimTime {
        SimTime(rawValue: roundTrip.rawValue / 2)
    }

    @discardableResult
    public func validate() throws -> LatencySample {
        guard localSentAt.isValid, localReceivedAt.isValid, remoteReceivedAt.isValid, remoteSentAt.isValid else {
            throw PacketValidationError.inconsistentLatencySample
        }

        guard localReceivedAt >= localSentAt else {
            throw PacketValidationError.inconsistentLatencySample
        }

        guard remoteSentAt >= remoteReceivedAt else {
            throw PacketValidationError.inconsistentLatencySample
        }

        return self
    }
}

extension LatencySample: NumenBinaryCodable {
    public func encode(to encoder: inout NumenCodec.BinaryEncoder) throws {
        try localSentAt.encode(to: &encoder)
        try remoteReceivedAt.encode(to: &encoder)
        try remoteSentAt.encode(to: &encoder)
        try localReceivedAt.encode(to: &encoder)
    }

    public init(from decoder: inout NumenCodec.BinaryDecoder) throws {
        let localSentAt = try SimTime(from: &decoder)
        let remoteReceivedAt = try SimTime(from: &decoder)
        let remoteSentAt = try SimTime(from: &decoder)
        let localReceivedAt = try SimTime(from: &decoder)

        self.init(
            localSentAt: localSentAt,
            remoteReceivedAt: remoteReceivedAt,
            remoteSentAt: remoteSentAt,
            localReceivedAt: localReceivedAt
        )

        _ = try validate()
    }
}
