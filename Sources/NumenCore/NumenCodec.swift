import Foundation

/// Shared namespace for serialization helpers that engine layers can adopt without redefining
/// encoder/decoder plumbing in each module. The namespace exposes JSON utilities for human-friendly
/// dumps plus a deterministic binary stub that carries enough metadata for future networking packets.
public enum NumenCodec {}

/// Protocol adopted by types that wish to participate in the binary stub encoding. The protocol keeps
/// implementations honest about deterministic field ordering while letting future modules share the
/// same encoder/decoder infrastructure.
public protocol NumenBinaryCodable: Sendable {
    func encode(to encoder: inout NumenCodec.BinaryEncoder) throws
    init(from decoder: inout NumenCodec.BinaryDecoder) throws
}

public extension NumenCodec {
    /// Convenience entry points for generating JSON payloads that are easy to diff in tooling and
    /// diagnostics consoles. The helpers favor pretty-printed, sorted-key output by default so
    /// determinism holds across Apple + Linux environments.
    enum JSON {
        public enum Error: Swift.Error {
            case invalidUTF8Encoding
        }

        /// Returns a configured encoder. Pretty-printing + sorted keys mimic the output expected by
        /// CLI tools that dump snapshots or player commands for debugging.
        public static func encoder(prettyPrinted: Bool = true) -> Foundation.JSONEncoder {
            let encoder = Foundation.JSONEncoder()
            var formatting: Foundation.JSONEncoder.OutputFormatting = [.sortedKeys]
            if prettyPrinted {
                formatting.insert(.prettyPrinted)
            }
            formatting.insert(.withoutEscapingSlashes)
            encoder.outputFormatting = formatting
            return encoder
        }

        /// Mirrors `encoder(prettyPrinted:)` but defaults that would match CLI/diagnostic reads.
        public static func decoder() -> Foundation.JSONDecoder {
            Foundation.JSONDecoder()
        }

        /// Produces a textual dump that can be piped directly into logs or the backlog working notes.
        public static func dump<T: Encodable>(_ value: T, prettyPrinted: Bool = true) throws -> String {
            let data = try encoder(prettyPrinted: prettyPrinted).encode(value)
            guard let string = String(data: data, encoding: .utf8) else {
                throw Error.invalidUTF8Encoding
            }
            return string
        }
    }
}

public extension NumenCodec {
    /// Deterministic binary stub encoder. The helpers intentionally expose header metadata (byte order,
    /// versioning, reserved bits) so Phase 3 can layer richer packet types without touching the core.
    enum Binary {
        public static let magic: UInt32 = 0x4E_55_4D_4E // 'NUMN'
        public static let currentVersion: UInt16 = 1
        public static let headerLength: Int = 16

        public enum Endianness: UInt8, Sendable {
            case little = 0
            case big = 1
        }

        public enum PayloadKind: UInt16, Sendable {
            case entityID = 0x0100
            case playerID = 0x0101
            case tick = 0x0102
            case simTime = 0x0103
            case playerCommand = 0x0200
            case worldSnapshot = 0x0300
            case deltaUpdate = 0x0301
        }

        public enum Error: Swift.Error, Equatable {
            case invalidMagic(expected: UInt32, actual: UInt32)
            case unsupportedVersion(UInt16)
            case unsupportedEndianness(UInt8)
            case unknownPayloadKind(UInt16)
            case mismatchedPayloadKind(expected: PayloadKind, actual: PayloadKind)
            case reservedBitsNonZero
            case insufficientData
            case payloadLengthMismatch(expected: UInt32, actual: Int)
            case lengthOverflow(Int)
            case invalidUTF8Payload
            case invalidDiscriminator(UInt8)
        }

        /// Header placed in front of every binary payload. The reserved bits remain zero today but are
        /// documented up front so later phases can extend the metadata without breaking compatibility.
        public struct Header: Sendable, Equatable {
            public static let byteCount = Binary.headerLength

            public var magic: UInt32
            public var version: UInt16
            public var payloadKind: PayloadKind
            public var endianness: Endianness
            public var reservedFlags: UInt8
            public var reserved: UInt16
            public var payloadByteCount: UInt32

            public init(
                version: UInt16 = Binary.currentVersion,
                payloadKind: PayloadKind,
                endianness: Endianness = .little,
                reservedFlags: UInt8 = 0,
                reserved: UInt16 = 0,
                payloadByteCount: UInt32
            ) {
                self.magic = Binary.magic
                self.version = version
                self.payloadKind = payloadKind
                self.endianness = endianness
                self.reservedFlags = reservedFlags
                self.reserved = reserved
                self.payloadByteCount = payloadByteCount
            }

            init(from decoder: inout NumenCodec.BinaryDecoder) throws {
                let magic = try decoder.readUInt32()
                guard magic == Binary.magic else {
                    throw Error.invalidMagic(expected: Binary.magic, actual: magic)
                }
                let version = try decoder.readUInt16()
                let payloadRaw = try decoder.readUInt16()
                guard let payloadKind = PayloadKind(rawValue: payloadRaw) else {
                    throw Error.unknownPayloadKind(payloadRaw)
                }
                let endianRaw = try decoder.readUInt8()
                guard let endianness = Endianness(rawValue: endianRaw) else {
                    throw Error.unsupportedEndianness(endianRaw)
                }
                let reservedFlags = try decoder.readUInt8()
                let reserved = try decoder.readUInt16()
                let payloadByteCount = try decoder.readUInt32()

                self.magic = magic
                self.version = version
                self.payloadKind = payloadKind
                self.endianness = endianness
                self.reservedFlags = reservedFlags
                self.reserved = reserved
                self.payloadByteCount = payloadByteCount
            }

            func validate(expectedKind: PayloadKind? = nil) throws {
                guard version == Binary.currentVersion else {
                    throw Error.unsupportedVersion(version)
                }
                if let expectedKind, expectedKind != payloadKind {
                    throw Error.mismatchedPayloadKind(expected: expectedKind, actual: payloadKind)
                }
                guard reservedFlags == 0, reserved == 0 else {
                    throw Error.reservedBitsNonZero
                }
            }

            func encode(to encoder: inout NumenCodec.BinaryEncoder) {
                encoder.write(magic)
                encoder.write(version)
                encoder.write(payloadKind.rawValue)
                encoder.write(endianness.rawValue)
                encoder.write(reservedFlags)
                encoder.write(reserved)
                encoder.write(payloadByteCount)
            }
        }

        /// Appends primitive values to a contiguous buffer using the configured byte order.
        public struct Encoder: Sendable {
            public private(set) var data = Data()
            public let endianness: Endianness

            public init(endianness: Endianness) {
                self.endianness = endianness
            }

            public mutating func write(_ value: UInt8) {
                data.append(value)
            }

            public mutating func write(_ value: UInt16) {
                var raw = endianness == .little ? value.littleEndian : value.bigEndian
                withUnsafeBytes(of: &raw) { data.append(contentsOf: $0) }
            }

            public mutating func write(_ value: UInt32) {
                var raw = endianness == .little ? value.littleEndian : value.bigEndian
                withUnsafeBytes(of: &raw) { data.append(contentsOf: $0) }
            }

            public mutating func write(_ value: UInt64) {
                var raw = endianness == .little ? value.littleEndian : value.bigEndian
                withUnsafeBytes(of: &raw) { data.append(contentsOf: $0) }
            }

            public mutating func write(_ value: Bool) {
                write(value ? UInt8(1) : UInt8(0))
            }

            public mutating func write(_ value: Float) {
                write(value.bitPattern)
            }

            public mutating func write(_ value: Double) {
                write(value.bitPattern)
            }

            public mutating func write(bytes: some Sequence<UInt8>) {
                data.append(contentsOf: bytes)
            }

            public mutating func write(lengthPrefixedData data: Data) throws {
                guard data.count <= Int(UInt32.max) else {
                    throw Error.lengthOverflow(data.count)
                }
                write(UInt32(data.count))
                self.data.append(data)
            }

            public mutating func write(shortLengthPrefixedData data: Data) throws {
                guard data.count <= Int(UInt16.max) else {
                    throw Error.lengthOverflow(data.count)
                }
                write(UInt16(data.count))
                self.data.append(data)
            }

            public mutating func write(string: String) throws {
                guard let utf8 = string.data(using: .utf8) else {
                    throw Error.invalidUTF8Payload
                }
                try write(shortLengthPrefixedData: utf8)
            }

            public mutating func write(uuid: UUID) {
                var uuid = uuid.uuid
                withUnsafeBytes(of: &uuid) { data.append(contentsOf: $0) }
            }
        }

        /// Reads primitive values from a contiguous buffer honoring the byte order provided by the
        /// payload header.
        public struct Decoder: Sendable {
            private let storage: Data
            private var offset: Int = 0
            public let endianness: Endianness

            public init(data: Data, endianness: Endianness) {
                self.storage = data
                self.endianness = endianness
            }

            public var remainingByteCount: Int { storage.count - offset }

            mutating func require(_ byteCount: Int) throws -> Data {
                guard offset + byteCount <= storage.count else {
                    throw Error.insufficientData
                }
                let range = offset..<(offset + byteCount)
                offset += byteCount
                return storage.subdata(in: range)
            }

            public mutating func readUInt8() throws -> UInt8 {
                let bytes = try require(1)
                return bytes[bytes.startIndex]
            }

            public mutating func readUInt16() throws -> UInt16 {
                let bytes = try require(2)
                return bytes.withUnsafeBytes { buffer in
                    let raw = buffer.load(as: UInt16.self)
                    return endianness == .little ? UInt16(littleEndian: raw) : UInt16(bigEndian: raw)
                }
            }

            public mutating func readUInt32() throws -> UInt32 {
                let bytes = try require(4)
                return bytes.withUnsafeBytes { buffer in
                    let raw = buffer.load(as: UInt32.self)
                    return endianness == .little ? UInt32(littleEndian: raw) : UInt32(bigEndian: raw)
                }
            }

            public mutating func readUInt64() throws -> UInt64 {
                let bytes = try require(8)
                return bytes.withUnsafeBytes { buffer in
                    let raw = buffer.load(as: UInt64.self)
                    return endianness == .little ? UInt64(littleEndian: raw) : UInt64(bigEndian: raw)
                }
            }

            public mutating func readBool() throws -> Bool {
                try readUInt8() != 0
            }

            public mutating func readFloat() throws -> Float {
                Float(bitPattern: try readUInt32())
            }

            public mutating func readDouble() throws -> Double {
                Double(bitPattern: try readUInt64())
            }

            public mutating func readLengthPrefixedData() throws -> Data {
                let length = Int(try readUInt32())
                return try require(length)
            }

            public mutating func readShortLengthPrefixedData() throws -> Data {
                let length = Int(try readUInt16())
                return try require(length)
            }

            public mutating func readString() throws -> String {
                let bytes = try readShortLengthPrefixedData()
                guard let string = String(data: bytes, encoding: .utf8) else {
                    throw Error.invalidUTF8Payload
                }
                return string
            }

            public mutating func readUUID() throws -> UUID {
                let bytes = try require(16)
                return bytes.withUnsafeBytes { buffer -> UUID in
                    let raw = buffer.bindMemory(to: UInt8.self)
                    return UUID(uuid: (
                        raw[0], raw[1], raw[2], raw[3],
                        raw[4], raw[5], raw[6], raw[7],
                        raw[8], raw[9], raw[10], raw[11],
                        raw[12], raw[13], raw[14], raw[15]
                    ))
                }
            }

            public var isAtEnd: Bool { offset >= storage.count }
        }

        /// Encodes the payload + header into a contiguous buffer.
        public static func encode<Payload: NumenBinaryCodable>(
            _ payload: Payload,
            kind: PayloadKind,
            version: UInt16 = Binary.currentVersion,
            endianness: Endianness = .little
        ) throws -> Data {
            var bodyEncoder = Encoder(endianness: endianness)
            try payload.encode(to: &bodyEncoder)
            let body = bodyEncoder.data
            guard body.count <= Int(UInt32.max) else {
                throw Error.lengthOverflow(body.count)
            }
            let header = Header(
                version: version,
                payloadKind: kind,
                endianness: endianness,
                payloadByteCount: UInt32(body.count)
            )

            var packet = Data(capacity: Header.byteCount + body.count)
            var headerEncoder = Encoder(endianness: .little)
            header.encode(to: &headerEncoder)
            packet.append(headerEncoder.data)
            packet.append(body)
            return packet
        }

        /// Decodes the payload and validates the header metadata. Use this when only the value is needed.
        public static func decode<Payload: NumenBinaryCodable>(
            _ data: Data,
            as expectedKind: PayloadKind
        ) throws -> Payload {
            try decodeWithHeader(data, as: expectedKind).payload
        }

        /// Decodes the payload while also returning the parsed header for diagnostics.
        public static func decodeWithHeader<Payload: NumenBinaryCodable>(
            _ data: Data,
            as expectedKind: PayloadKind
        ) throws -> (header: Header, payload: Payload) {
            guard data.count >= Header.byteCount else {
                throw Error.insufficientData
            }
            let headerBytes = Data(data.prefix(Header.byteCount))
            var headerDecoder = Decoder(data: headerBytes, endianness: .little)
            let header = try Header(from: &headerDecoder)
            try header.validate(expectedKind: expectedKind)

            let bodyLength = Int(header.payloadByteCount)
            guard data.count - Header.byteCount >= bodyLength else {
                throw Error.payloadLengthMismatch(expected: header.payloadByteCount, actual: data.count - Header.byteCount)
            }

            let bodyRange = Header.byteCount..<(Header.byteCount + bodyLength)
            let body = data.subdata(in: bodyRange)
            var bodyDecoder = Decoder(data: body, endianness: header.endianness)
            let payload = try Payload(from: &bodyDecoder)
            guard bodyDecoder.isAtEnd else {
                throw Error.payloadLengthMismatch(expected: header.payloadByteCount, actual: body.count - bodyDecoder.remainingByteCount)
            }

            return (header, payload)
        }

        /// Parses the header without touching the payload—useful for routing decisions in streaming code.
        public static func peekHeader(from data: Data) throws -> Header {
            guard data.count >= Header.byteCount else {
                throw Error.insufficientData
            }
            let headerBytes = Data(data.prefix(Header.byteCount))
            var decoder = Decoder(data: headerBytes, endianness: .little)
            let header = try Header(from: &decoder)
            try header.validate()
            return header
        }
    }
}

public extension NumenCodec {
    typealias BinaryEncoder = Binary.Encoder
    typealias BinaryDecoder = Binary.Decoder
}
