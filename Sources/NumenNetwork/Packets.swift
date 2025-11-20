import NumenCore

/// Packet carrying a batch of player commands for a single simulation tick. Hosts
/// expect the same sender to group all commands destined for that tick so they
/// can apply the payload deterministically before advancing the simulation.
@frozen
public struct CommandPacket: Sendable, Codable {
    public var header: PacketHeader
    public var sender: PlayerID
    public var commands: [PlayerCommand]
    public var predictionWindow: PredictionWindow
    public var reserved: UInt32

    public init(
        tick: Tick,
        sequenceNumber: UInt32,
        sender: PlayerID,
        commands: [PlayerCommand],
        predictionWindow: PredictionWindow,
        acknowledgedSequence: UInt32 = 0,
        acknowledgementMask: UInt32 = 0,
        reserved: UInt32 = 0
    ) {
        self.header = PacketHeader(
            channel: .commands,
            sequenceNumber: sequenceNumber,
            acknowledgedSequence: acknowledgedSequence,
            acknowledgementMask: acknowledgementMask,
            tick: tick
        )
        self.sender = sender
        self.commands = commands
        self.predictionWindow = predictionWindow
        self.reserved = reserved
    }

    @discardableResult
    public func validate(knownPlayers: Set<PlayerID> = []) throws -> CommandPacket {
        try header.validate(expectedChannel: .commands)
        try predictionWindow.validate()

        guard sender.isValid else {
            throw PacketValidationError.inconsistentPayload("sender must be valid")
        }

        guard reserved == 0 else {
            throw PacketValidationError.reservedBitsNonZero
        }

        guard !commands.isEmpty else {
            throw PacketValidationError.emptyPayload("commands")
        }

        for command in commands {
            guard command.tick == header.tick else {
                throw PacketValidationError.inconsistentPayload(
                    "command tick \(command.tick.rawValue) does not match header tick \(header.tick.rawValue)"
                )
            }

            guard command.playerID == sender else {
                throw PacketValidationError.inconsistentPayload(
                    "command player \(command.playerID.rawValue) differs from sender \(sender.rawValue)"
                )
            }

            if !knownPlayers.isEmpty {
                do {
                    _ = try command.validate(knownPlayers: knownPlayers)
                } catch {
                    throw PacketValidationError.inconsistentPayload("command validation failed: \(error)")
                }
            }
        }

        return self
    }
}

/// Packet wrapping a full `WorldSnapshot`. Hosts emit these packets when
/// clients need to (re)synchronize — e.g., initial connection, major correction,
/// or at configurable keyframes to prevent drift.
@frozen
public struct SnapshotPacket: Sendable, Codable {
    public var header: PacketHeader
    public var snapshot: WorldSnapshot
    public var authoritativePeer: PlayerID
    public var acknowledgedCommandTick: Tick
    public var reserved: UInt32

    public init(
        snapshot: WorldSnapshot,
        sequenceNumber: UInt32,
        authoritativePeer: PlayerID,
        acknowledgedCommandTick: Tick,
        acknowledgedSequence: UInt32 = 0,
        acknowledgementMask: UInt32 = 0,
        reserved: UInt32 = 0
    ) {
        self.header = PacketHeader(
            channel: .snapshots,
            sequenceNumber: sequenceNumber,
            acknowledgedSequence: acknowledgedSequence,
            acknowledgementMask: acknowledgementMask,
            tick: snapshot.tick
        )
        self.snapshot = snapshot
        self.authoritativePeer = authoritativePeer
        self.acknowledgedCommandTick = acknowledgedCommandTick
        self.reserved = reserved
    }

    @discardableResult
    public func validate() throws -> SnapshotPacket {
        try header.validate(expectedChannel: .snapshots)

        guard authoritativePeer.isValid else {
            throw PacketValidationError.inconsistentPayload("authoritative peer must be valid")
        }

        guard reserved == 0 else {
            throw PacketValidationError.reservedBitsNonZero
        }

        guard snapshot.tick == header.tick else {
            throw PacketValidationError.inconsistentPayload(
                "snapshot tick \(snapshot.tick.rawValue) does not match header tick \(header.tick.rawValue)"
            )
        }

        guard acknowledgedCommandTick <= snapshot.tick else {
            throw PacketValidationError.inconsistentPayload(
                "acknowledged command tick \(acknowledgedCommandTick.rawValue) exceeds snapshot tick \(snapshot.tick.rawValue)"
            )
        }

        return self
    }
}

/// Packet containing a compressed delta relative to a previously confirmed tick.
/// Clients prefer deltas for bandwidth efficiency once they have digested the
/// latest authoritative snapshot.
@frozen
public struct DeltaPacket: Sendable, Codable {
    public var header: PacketHeader
    public var baselineTick: Tick
    public var delta: DeltaUpdate
    public var predictionWindow: PredictionWindow?
    public var reserved: UInt32

    public init(
        delta: DeltaUpdate,
        baselineTick: Tick,
        sequenceNumber: UInt32,
        acknowledgedSequence: UInt32 = 0,
        acknowledgementMask: UInt32 = 0,
        predictionWindow: PredictionWindow? = nil,
        reserved: UInt32 = 0
    ) {
        self.header = PacketHeader(
            channel: .deltas,
            sequenceNumber: sequenceNumber,
            acknowledgedSequence: acknowledgedSequence,
            acknowledgementMask: acknowledgementMask,
            tick: delta.tick
        )
        self.baselineTick = baselineTick
        self.delta = delta
        self.predictionWindow = predictionWindow
        self.reserved = reserved
    }

    @discardableResult
    public func validate() throws -> DeltaPacket {
        try header.validate(expectedChannel: .deltas)
        guard baselineTick.isValid, baselineTick < header.tick else {
            throw PacketValidationError.inconsistentPayload(
                "baseline tick \(baselineTick.rawValue) must be less than delta tick \(header.tick.rawValue)"
            )
        }

        guard reserved == 0 else {
            throw PacketValidationError.reservedBitsNonZero
        }

        guard !delta.entityChanges.isEmpty else {
            throw PacketValidationError.emptyPayload("delta entity changes")
        }

        if let predictionWindow {
            try predictionWindow.validate()
        }

        guard delta.tick == header.tick else {
            throw PacketValidationError.inconsistentPayload(
                "delta tick \(delta.tick.rawValue) does not match header tick \(header.tick.rawValue)"
            )
        }

        return self
    }
}

/// Packet exchanged during the clock synchronization loop. Both peers stamp the
/// `LatencySample` with their local clocks so drift and jitter can be estimated
/// without blocking the rest of the transport stream.
@frozen
public struct TimeSyncPacket: Sendable, Codable {
    public var header: PacketHeader
    public var requestID: UInt32
    public var sender: PlayerID
    public var latencySample: LatencySample
    public var reserved: UInt32

    public init(
        sequenceNumber: UInt32,
        tick: Tick,
        requestID: UInt32,
        sender: PlayerID,
        latencySample: LatencySample,
        acknowledgedSequence: UInt32 = 0,
        acknowledgementMask: UInt32 = 0,
        reserved: UInt32 = 0
    ) {
        self.header = PacketHeader(
            channel: .timeSync,
            sequenceNumber: sequenceNumber,
            acknowledgedSequence: acknowledgedSequence,
            acknowledgementMask: acknowledgementMask,
            tick: tick
        )
        self.requestID = requestID
        self.sender = sender
        self.latencySample = latencySample
        self.reserved = reserved
    }

    @discardableResult
    public func validate() throws -> TimeSyncPacket {
        try header.validate(expectedChannel: .timeSync)

        guard sender.isValid else {
            throw PacketValidationError.inconsistentPayload("sender must be valid")
        }

        guard reserved == 0 else {
            throw PacketValidationError.reservedBitsNonZero
        }

        guard requestID != 0 else {
            throw PacketValidationError.inconsistentPayload("request identifier must be non-zero")
        }

        try latencySample.validate()
        return self
    }
}

// MARK: - Binary Encoding

extension CommandPacket: NumenBinaryCodable {
    public func encode(to encoder: inout NumenCodec.BinaryEncoder) throws {
        try header.encode(to: &encoder)
        try sender.encode(to: &encoder)
        guard commands.count <= Int(UInt16.max) else {
            throw NumenCodec.Binary.Error.lengthOverflow(commands.count)
        }
        encoder.write(UInt16(commands.count))
        for command in commands {
            try command.encode(to: &encoder)
        }
        try predictionWindow.encode(to: &encoder)
        encoder.write(reserved)
    }

    public init(from decoder: inout NumenCodec.BinaryDecoder) throws {
        let header = try PacketHeader(from: &decoder)
        try header.validate(expectedChannel: .commands)
        let sender = try PlayerID(from: &decoder)
        let count = Int(try decoder.readUInt16())
        var commands: [PlayerCommand] = []
        commands.reserveCapacity(count)
        for _ in 0..<count {
            commands.append(try PlayerCommand(from: &decoder))
        }
        let predictionWindow = try PredictionWindow(from: &decoder)
        let reserved = try decoder.readUInt32()

        self.init(
            tick: header.tick,
            sequenceNumber: header.sequenceNumber,
            sender: sender,
            commands: commands,
            predictionWindow: predictionWindow,
            acknowledgedSequence: header.acknowledgedSequence,
            acknowledgementMask: header.acknowledgementMask,
            reserved: reserved
        )
        self.header = header
    }
}

extension SnapshotPacket: NumenBinaryCodable {
    public func encode(to encoder: inout NumenCodec.BinaryEncoder) throws {
        try header.encode(to: &encoder)
        try snapshot.encode(to: &encoder)
        try authoritativePeer.encode(to: &encoder)
        try acknowledgedCommandTick.encode(to: &encoder)
        encoder.write(reserved)
    }

    public init(from decoder: inout NumenCodec.BinaryDecoder) throws {
        let header = try PacketHeader(from: &decoder)
        try header.validate(expectedChannel: .snapshots)
        let snapshot = try WorldSnapshot(from: &decoder)
        let authoritativePeer = try PlayerID(from: &decoder)
        let acknowledgedCommandTick = try Tick(from: &decoder)
        let reserved = try decoder.readUInt32()

        self.init(
            snapshot: snapshot,
            sequenceNumber: header.sequenceNumber,
            authoritativePeer: authoritativePeer,
            acknowledgedCommandTick: acknowledgedCommandTick,
            acknowledgedSequence: header.acknowledgedSequence,
            acknowledgementMask: header.acknowledgementMask,
            reserved: reserved
        )
        self.header = header
    }
}

extension DeltaPacket: NumenBinaryCodable {
    public func encode(to encoder: inout NumenCodec.BinaryEncoder) throws {
        try header.encode(to: &encoder)
        try baselineTick.encode(to: &encoder)
        try delta.encode(to: &encoder)
        encoder.write(predictionWindow != nil)
        if let window = predictionWindow {
            try window.encode(to: &encoder)
        }
        encoder.write(reserved)
    }

    public init(from decoder: inout NumenCodec.BinaryDecoder) throws {
        let header = try PacketHeader(from: &decoder)
        try header.validate(expectedChannel: .deltas)
        let baselineTick = try Tick(from: &decoder)
        let delta = try DeltaUpdate(from: &decoder)
        let hasPredictionWindow = try decoder.readBool()
        let predictionWindow = hasPredictionWindow ? try PredictionWindow(from: &decoder) : nil
        let reserved = try decoder.readUInt32()

        self.init(
            delta: delta,
            baselineTick: baselineTick,
            sequenceNumber: header.sequenceNumber,
            acknowledgedSequence: header.acknowledgedSequence,
            acknowledgementMask: header.acknowledgementMask,
            predictionWindow: predictionWindow,
            reserved: reserved
        )
        self.header = header
    }
}

extension TimeSyncPacket: NumenBinaryCodable {
    public func encode(to encoder: inout NumenCodec.BinaryEncoder) throws {
        try header.encode(to: &encoder)
        encoder.write(requestID)
        try sender.encode(to: &encoder)
        try latencySample.encode(to: &encoder)
        encoder.write(reserved)
    }

    public init(from decoder: inout NumenCodec.BinaryDecoder) throws {
        let header = try PacketHeader(from: &decoder)
        try header.validate(expectedChannel: .timeSync)
        let requestID = try decoder.readUInt32()
        let sender = try PlayerID(from: &decoder)
        let latencySample = try LatencySample(from: &decoder)
        let reserved = try decoder.readUInt32()

        self.init(
            sequenceNumber: header.sequenceNumber,
            tick: header.tick,
            requestID: requestID,
            sender: sender,
            latencySample: latencySample,
            acknowledgedSequence: header.acknowledgedSequence,
            acknowledgementMask: header.acknowledgementMask,
            reserved: reserved
        )
        self.header = header
    }
}
