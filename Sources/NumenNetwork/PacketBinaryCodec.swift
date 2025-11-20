import Foundation
import NumenCore

/// Binary codec dedicated to networking packets. The codec wraps each payload with a
/// deterministic envelope that includes magic bytes, schema versioning, byte order, and
/// a CRC32 checksum so transports can validate integrity before touching the payload.
public enum PacketBinaryCodec {
    public static let magic: UInt32 = 0x4E_50_4B_54 // 'NPKT'
    public static let currentVersion: UInt16 = 1

    public enum Error: Swift.Error, Equatable {
        case invalidMagic(expected: UInt32, actual: UInt32)
        case unsupportedVersion(UInt16)
        case unsupportedEndianness(UInt8)
        case unknownChannel(UInt8)
        case reservedBitsNonZero
        case payloadLengthOverflow(UInt64)
        case payloadLengthMismatch(expected: UInt32, actual: Int)
        case insufficientData(expected: Int, actual: Int)
        case checksumMismatch(expected: UInt32, actual: UInt32)
        case unexpectedChannel(expected: PacketHeader.Channel, actual: PacketHeader.Channel)
        case trailingBytes(count: Int)
    }

    public struct Header: Sendable, Equatable {
        public static let byteCount = 20

        public var magic: UInt32
        public var version: UInt16
        public var endianness: NumenCodec.Binary.Endianness
        public var channel: PacketHeader.Channel
        public var reservedFlags: UInt16
        public var reserved: UInt16
        public var payloadByteCount: UInt32
        public var payloadCRC32: UInt32

        public init(
            endianness: NumenCodec.Binary.Endianness,
            channel: PacketHeader.Channel,
            payloadByteCount: UInt32,
            payloadCRC32: UInt32,
            reservedFlags: UInt16 = 0,
            reserved: UInt16 = 0
        ) {
            self.magic = PacketBinaryCodec.magic
            self.version = PacketBinaryCodec.currentVersion
            self.endianness = endianness
            self.channel = channel
            self.reservedFlags = reservedFlags
            self.reserved = reserved
            self.payloadByteCount = payloadByteCount
            self.payloadCRC32 = payloadCRC32
        }

        init(from decoder: inout NumenCodec.BinaryDecoder) throws {
            let magic = try decoder.readUInt32()
            let version = try decoder.readUInt16()
            let endiannessRaw = try decoder.readUInt8()
            guard let endianness = NumenCodec.Binary.Endianness(rawValue: endiannessRaw) else {
                throw Error.unsupportedEndianness(endiannessRaw)
            }
            let channelRaw = try decoder.readUInt8()
            guard let channel = PacketHeader.Channel(rawValue: channelRaw) else {
                throw Error.unknownChannel(channelRaw)
            }
            let reservedFlags = try decoder.readUInt16()
            let reserved = try decoder.readUInt16()
            let payloadByteCount = try decoder.readUInt32()
            let payloadCRC32 = try decoder.readUInt32()

            self.magic = magic
            self.version = version
            self.endianness = endianness
            self.channel = channel
            self.reservedFlags = reservedFlags
            self.reserved = reserved
            self.payloadByteCount = payloadByteCount
            self.payloadCRC32 = payloadCRC32
        }

        func encode(to encoder: inout NumenCodec.BinaryEncoder) {
            encoder.write(magic)
            encoder.write(version)
            encoder.write(endianness.rawValue)
            encoder.write(channel.rawValue)
            encoder.write(reservedFlags)
            encoder.write(reserved)
            encoder.write(payloadByteCount)
            encoder.write(payloadCRC32)
        }

        func validate(expectedChannel: PacketHeader.Channel? = nil) throws {
            guard magic == PacketBinaryCodec.magic else {
                throw Error.invalidMagic(expected: PacketBinaryCodec.magic, actual: magic)
            }
            guard version == PacketBinaryCodec.currentVersion else {
                throw Error.unsupportedVersion(version)
            }
            if let expectedChannel, expectedChannel != channel {
                throw Error.unexpectedChannel(expected: expectedChannel, actual: channel)
            }
            guard reservedFlags == 0, reserved == 0 else {
                throw Error.reservedBitsNonZero
            }
        }
    }

    public enum Payload {
        case commands(CommandPacket)
        case snapshots(SnapshotPacket)
        case deltas(DeltaPacket)
        case timeSync(TimeSyncPacket)

        public var header: PacketHeader {
            switch self {
            case let .commands(packet):
                return packet.header
            case let .snapshots(packet):
                return packet.header
            case let .deltas(packet):
                return packet.header
            case let .timeSync(packet):
                return packet.header
            }
        }

        public var channel: PacketHeader.Channel {
            header.channel
        }
    }

    public static func encode(
        _ packet: CommandPacket,
        endianness: NumenCodec.Binary.Endianness = .little
    ) throws -> Data {
        try encodePacket(packet, expectedChannel: .commands, endianness: endianness)
    }

    public static func encode(
        _ packet: SnapshotPacket,
        endianness: NumenCodec.Binary.Endianness = .little
    ) throws -> Data {
        try encodePacket(packet, expectedChannel: .snapshots, endianness: endianness)
    }

    public static func encode(
        _ packet: DeltaPacket,
        endianness: NumenCodec.Binary.Endianness = .little
    ) throws -> Data {
        try encodePacket(packet, expectedChannel: .deltas, endianness: endianness)
    }

    public static func encode(
        _ packet: TimeSyncPacket,
        endianness: NumenCodec.Binary.Endianness = .little
    ) throws -> Data {
        try encodePacket(packet, expectedChannel: .timeSync, endianness: endianness)
    }

    public static func decode(_ data: Data) throws -> Payload {
        let (envelope, payload) = try parseEnvelope(from: data)
        var decoder = NumenCodec.BinaryDecoder(data: payload, endianness: envelope.endianness)
        let decodedPayload: Payload
        do {
            switch envelope.channel {
            case .commands:
                let packet = try CommandPacket(from: &decoder)
                decodedPayload = .commands(packet)
            case .snapshots:
                let packet = try SnapshotPacket(from: &decoder)
                decodedPayload = .snapshots(packet)
            case .deltas:
                let packet = try DeltaPacket(from: &decoder)
                decodedPayload = .deltas(packet)
            case .timeSync:
                let packet = try TimeSyncPacket(from: &decoder)
                decodedPayload = .timeSync(packet)
            }
        } catch let error as PacketValidationError {
            if case let .mismatchedChannel(expected, actual) = error {
                throw Error.unexpectedChannel(expected: expected, actual: actual)
            }
            throw error
        }

        guard decoder.isAtEnd else {
            throw Error.trailingBytes(count: decoder.remainingByteCount)
        }

        try envelope.validate(expectedChannel: decodedPayload.channel)
        try decodedPayload.header.validate(expectedChannel: envelope.channel)
        return decodedPayload
    }

    public static func decode(
        _ data: Data,
        as expectedChannel: PacketHeader.Channel
    ) throws -> Payload {
        let payload = try decode(data)
        guard payload.channel == expectedChannel else {
            throw Error.unexpectedChannel(expected: expectedChannel, actual: payload.channel)
        }
        return payload
    }

    public static func decodeCommandPacket(_ data: Data) throws -> CommandPacket {
        let payload = try decode(data)
        guard case let .commands(packet) = payload else {
            throw Error.unexpectedChannel(expected: .commands, actual: payload.channel)
        }
        return packet
    }

    public static func decodeSnapshotPacket(_ data: Data) throws -> SnapshotPacket {
        let payload = try decode(data)
        guard case let .snapshots(packet) = payload else {
            throw Error.unexpectedChannel(expected: .snapshots, actual: payload.channel)
        }
        return packet
    }

    public static func decodeDeltaPacket(_ data: Data) throws -> DeltaPacket {
        let payload = try decode(data)
        guard case let .deltas(packet) = payload else {
            throw Error.unexpectedChannel(expected: .deltas, actual: payload.channel)
        }
        return packet
    }

    public static func decodeTimeSyncPacket(_ data: Data) throws -> TimeSyncPacket {
        let payload = try decode(data)
        guard case let .timeSync(packet) = payload else {
            throw Error.unexpectedChannel(expected: .timeSync, actual: payload.channel)
        }
        return packet
    }

    public static func peekHeader(from data: Data) throws -> Header {
        guard data.count >= Header.byteCount else {
            throw Error.insufficientData(expected: Header.byteCount, actual: data.count)
        }
        let headerBytes = Data(data.prefix(Header.byteCount))
        var decoder = NumenCodec.BinaryDecoder(data: headerBytes, endianness: .little)
        let header = try Header(from: &decoder)
        try header.validate()
        return header
    }

    private static func encodePacket<P: PacketBinaryPayload>(
        _ packet: P,
        expectedChannel: PacketHeader.Channel,
        endianness: NumenCodec.Binary.Endianness
    ) throws -> Data {
        guard packet.header.channel == expectedChannel else {
            throw Error.unexpectedChannel(expected: expectedChannel, actual: packet.header.channel)
        }

        var payloadEncoder = NumenCodec.BinaryEncoder(endianness: endianness)
        try packet.encode(to: &payloadEncoder)
        let payload = payloadEncoder.data
        guard payload.count <= Int(UInt32.max) else {
            throw Error.payloadLengthOverflow(UInt64(payload.count))
        }

        let checksum = CRC32.checksum(of: payload)
        let header = Header(
            endianness: endianness,
            channel: expectedChannel,
            payloadByteCount: UInt32(payload.count),
            payloadCRC32: checksum
        )

        var headerEncoder = NumenCodec.BinaryEncoder(endianness: .little)
        header.encode(to: &headerEncoder)

        var buffer = Data(capacity: Header.byteCount + payload.count)
        buffer.append(headerEncoder.data)
        buffer.append(payload)
        return buffer
    }

    private static func parseEnvelope(from data: Data) throws -> (Header, Data) {
        guard data.count >= Header.byteCount else {
            throw Error.insufficientData(expected: Header.byteCount, actual: data.count)
        }

        let envelopeLength = Header.byteCount
        let headerBytes = Data(data.prefix(envelopeLength))
        var decoder = NumenCodec.BinaryDecoder(data: headerBytes, endianness: .little)
        let header = try Header(from: &decoder)
        try header.validate()

        guard let payloadLength = Int(exactly: header.payloadByteCount) else {
            throw Error.payloadLengthOverflow(UInt64(header.payloadByteCount))
        }
        let expectedTotal = envelopeLength + payloadLength
        guard data.count >= expectedTotal else {
            throw Error.payloadLengthMismatch(expected: header.payloadByteCount, actual: data.count - envelopeLength)
        }
        let payloadRange = envelopeLength..<(envelopeLength + payloadLength)
        let payload = data.subdata(in: payloadRange)

        let checksum = CRC32.checksum(of: payload)
        guard checksum == header.payloadCRC32 else {
            throw Error.checksumMismatch(expected: header.payloadCRC32, actual: checksum)
        }

        guard data.count == expectedTotal else {
            throw Error.trailingBytes(count: data.count - expectedTotal)
        }

        return (header, payload)
    }
}

private protocol PacketBinaryPayload: NumenBinaryCodable {
    var header: PacketHeader { get }
}

extension CommandPacket: PacketBinaryPayload {}
extension SnapshotPacket: PacketBinaryPayload {}
extension DeltaPacket: PacketBinaryPayload {}
extension TimeSyncPacket: PacketBinaryPayload {}

private enum CRC32 {
    private static let table: [UInt32] = {
        (0..<256).map { index -> UInt32 in
            var crc = UInt32(index)
            for _ in 0..<8 {
                if crc & 1 == 1 {
                    crc = (crc >> 1) ^ 0xEDB88320
                } else {
                    crc >>= 1
                }
            }
            return crc
        }
    }()

    static func checksum(of data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in data {
            let lookupIndex = Int((crc ^ UInt32(byte)) & 0xFF)
            crc = (crc >> 8) ^ table[lookupIndex]
        }
        return crc ^ 0xFFFF_FFFF
    }
}
