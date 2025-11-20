import Foundation
import NumenCore
import Testing
import XCTest
@testable import NumenNetwork

@Test func packetBinaryCodecRoundTripsRecordedPackets() throws {
    let fixtures = try PacketRoundTripFixtures.recordedBaseline()

    let commandData = try PacketBinaryCodec.encode(fixtures.commandPacket)
    let decodedCommand = try PacketBinaryCodec.decodeCommandPacket(commandData)
    assertEqual(fixtures.commandPacket, decodedCommand)

    let snapshotData = try PacketBinaryCodec.encode(fixtures.snapshotPacket)
    let decodedSnapshot = try PacketBinaryCodec.decodeSnapshotPacket(snapshotData)
    assertEqual(fixtures.snapshotPacket, decodedSnapshot)

    let deltaData = try PacketBinaryCodec.encode(fixtures.deltaPacket)
    let decodedDelta = try PacketBinaryCodec.decodeDeltaPacket(deltaData)
    assertEqual(fixtures.deltaPacket, decodedDelta)

    let timeSyncData = try PacketBinaryCodec.encode(fixtures.timeSyncPacket)
    let decodedTimeSync = try PacketBinaryCodec.decodeTimeSyncPacket(timeSyncData)
    assertEqual(fixtures.timeSyncPacket, decodedTimeSync)

    let payload = try PacketBinaryCodec.decode(commandData)
    switch payload {
    case let .commands(packet):
        assertEqual(fixtures.commandPacket, packet)
    default:
        XCTFail("Expected commands payload during round-trip decode")
    }
}

@Test func packetBinaryCodecDecodesGoldenFixtures() throws {
    let fixtures = try PacketRoundTripFixtures.recordedBaseline()
    let expectations: [(PacketGoldenFiles.Fixture, PacketPayloadExpectation)] = [
        (.commandsBaseline, .commands(fixtures.commandPacket)),
        (.snapshotBaseline, .snapshot(fixtures.snapshotPacket)),
        (.deltaFromBaseline, .delta(fixtures.deltaPacket)),
        (.timeSyncBaseline, .timeSync(fixtures.timeSyncPacket))
    ]

    for (resource, expectation) in expectations {
        let data = try PacketGoldenFiles.data(for: resource)
        let payload = try PacketBinaryCodec.decode(data)
        expectation.assertMatches(payload)
    }
}

@Test func deltaPacketAppliesCleanlyToBaselineSnapshot() throws {
    let fixtures = try PacketRoundTripFixtures.recordedBaseline()
    var replay = fixtures.baselineSnapshot
    replay.apply(fixtures.deltaPacket.delta)
    XCTAssertEqual(replay, fixtures.deltaSnapshot)
}

@Test func packetBinaryCodecRejectsChecksumMismatch() throws {
    let fixtures = try PacketRoundTripFixtures.recordedBaseline()
    let encoded = try PacketBinaryCodec.encode(fixtures.commandPacket)
    let originalHeader = try PacketBinaryCodec.peekHeader(from: encoded)

    var corrupted = encoded
    let crcStart = PacketBinaryCodec.Header.byteCount - 4
    let crcRange = crcStart..<PacketBinaryCodec.Header.byteCount
    corrupted.replaceSubrange(crcRange, with: Data(repeating: 0, count: 4))

    XCTAssertThrowsError(try PacketBinaryCodec.decode(corrupted)) { error in
        guard case let PacketBinaryCodec.Error.checksumMismatch(expected, actual) = error else {
            return XCTFail("Unexpected error: \(error)")
        }
        XCTAssertEqual(expected, 0)
        XCTAssertEqual(actual, originalHeader.payloadCRC32)
    }
}

@Test func packetBinaryCodecRejectsLegacyVersions() throws {
    var data = try PacketGoldenFiles.data(for: .snapshotBaseline)
    let legacyBytes: [UInt8] = [0x00, 0x00]
    let versionRange = 4..<6
    data.replaceSubrange(versionRange, with: legacyBytes)

    XCTAssertThrowsError(try PacketBinaryCodec.decode(data)) { error in
        guard case let PacketBinaryCodec.Error.unsupportedVersion(version) = error else {
            return XCTFail("Unexpected error: \(error)")
        }
        XCTAssertEqual(version, 0)
    }
}

@Test func packetBinaryCodecRejectsFutureVersions() throws {
    var data = try PacketGoldenFiles.data(for: .snapshotBaseline)
    let futureBytes: [UInt8] = [0x02, 0x00]
    let versionRange = 4..<6
    data.replaceSubrange(versionRange, with: futureBytes)

    XCTAssertThrowsError(try PacketBinaryCodec.decode(data)) { error in
        guard case let PacketBinaryCodec.Error.unsupportedVersion(version) = error else {
            return XCTFail("Unexpected error: \(error)")
        }
        XCTAssertEqual(version, 2)
    }
}

@Test func packetBinaryCodecDetectsChannelTampering() throws {
    var data = try PacketGoldenFiles.data(for: .commandsBaseline)
    let channelOffset = 7
    data[channelOffset] = PacketHeader.Channel.snapshots.rawValue

    XCTAssertThrowsError(try PacketBinaryCodec.decode(data)) { error in
        guard case let PacketBinaryCodec.Error.unexpectedChannel(expected, actual) = error else {
            return XCTFail("Unexpected error: \(error)")
        }
        XCTAssertEqual(expected, .snapshots)
        XCTAssertEqual(actual, .commands)
    }
}

@Test func packetBinaryCodecRejectsPayloadLengthMismatch() throws {
    let data = try PacketGoldenFiles.data(for: .commandsBaseline)
    let header = try PacketBinaryCodec.peekHeader(from: data)
    var truncated = data
    truncated.removeLast()

    XCTAssertThrowsError(try PacketBinaryCodec.decode(truncated)) { error in
        guard case let PacketBinaryCodec.Error.payloadLengthMismatch(expected, actual) = error else {
            return XCTFail("Unexpected error: \(error)")
        }
        XCTAssertEqual(expected, header.payloadByteCount)
        XCTAssertEqual(Int(actual), truncated.count - PacketBinaryCodec.Header.byteCount)
    }
}

@Test func packetBinaryCodecRejectsTrailingBytes() throws {
    let data = try PacketGoldenFiles.data(for: .commandsBaseline)
    var mutated = data
    mutated.append(contentsOf: [0xFF, 0xFF])

    XCTAssertThrowsError(try PacketBinaryCodec.decode(mutated)) { error in
        guard case let PacketBinaryCodec.Error.trailingBytes(count) = error else {
            return XCTFail("Unexpected error: \(error)")
        }
        XCTAssertEqual(count, 2)
    }
}

@Test func packetBinaryCodecPeekHeaderMatchesChannel() throws {
    let data = try PacketGoldenFiles.data(for: .deltaFromBaseline)
    let header = try PacketBinaryCodec.peekHeader(from: data)
    XCTAssertEqual(header.channel, .deltas)
    XCTAssertEqual(header.payloadByteCount, UInt32(data.count - PacketBinaryCodec.Header.byteCount))
}

@Test func packetBinaryEncodingMeetsSixtyHertzBudget() throws {
    let tickStart: UInt64 = 900
    let iterations = 128
    var packets: [CommandPacket] = []
    packets.reserveCapacity(iterations)
    for index in 0..<iterations {
        let tick = Tick(rawValue: tickStart + UInt64(index))
        packets.append(makeCommandPacket(tick: tick, sequenceNumber: UInt32(index + 1)))
    }

    let clock = ContinuousClock()
    var encodeError: Error?
    let duration = clock.measure {
        for packet in packets {
            do {
                _ = try PacketBinaryCodec.encode(packet)
            } catch {
                encodeError = error
                break
            }
        }
    }

    XCTAssertNil(encodeError)
    let averageSeconds = duration.seconds / Double(iterations)
    let frameBudgetSeconds = 1.0 / 60.0
    XCTAssertLessThanOrEqual(averageSeconds, frameBudgetSeconds, "Encoding must stay within the 60 Hz frame budget per packet")
}

@Test func packetBinaryCodecEmitGoldenFixtures() throws {
    guard ProcessInfo.processInfo.environment["NUMEN_GENERATE_PACKET_FIXTURES"] == "1" else {
        return
    }

    let fixtures = try PacketRoundTripFixtures.recordedBaseline()
    let entries: [(PacketGoldenFiles.Fixture, Data)] = [
        (.commandsBaseline, try PacketBinaryCodec.encode(fixtures.commandPacket)),
        (.snapshotBaseline, try PacketBinaryCodec.encode(fixtures.snapshotPacket)),
        (.deltaFromBaseline, try PacketBinaryCodec.encode(fixtures.deltaPacket)),
        (.timeSyncBaseline, try PacketBinaryCodec.encode(fixtures.timeSyncPacket))
    ]

    for (fixture, data) in entries {
        let base64 = data.base64EncodedString()
        print("fixture:\(fixture.rawValue):\(base64)")
    }
}

private func assertEqual(_ lhs: CommandPacket, _ rhs: CommandPacket, file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertEqual(lhs.header, rhs.header, file: file, line: line)
    XCTAssertEqual(lhs.sender, rhs.sender, file: file, line: line)
    XCTAssertEqual(lhs.commands, rhs.commands, file: file, line: line)
    XCTAssertEqual(lhs.predictionWindow, rhs.predictionWindow, file: file, line: line)
    XCTAssertEqual(lhs.reserved, rhs.reserved, file: file, line: line)
}

private func assertEqual(_ lhs: SnapshotPacket, _ rhs: SnapshotPacket, file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertEqual(lhs.header, rhs.header, file: file, line: line)
    XCTAssertEqual(lhs.snapshot, rhs.snapshot, file: file, line: line)
    XCTAssertEqual(lhs.authoritativePeer, rhs.authoritativePeer, file: file, line: line)
    XCTAssertEqual(lhs.acknowledgedCommandTick, rhs.acknowledgedCommandTick, file: file, line: line)
    XCTAssertEqual(lhs.reserved, rhs.reserved, file: file, line: line)
}

private func assertEqual(_ lhs: DeltaPacket, _ rhs: DeltaPacket, file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertEqual(lhs.header, rhs.header, file: file, line: line)
    XCTAssertEqual(lhs.baselineTick, rhs.baselineTick, file: file, line: line)
    XCTAssertEqual(lhs.delta, rhs.delta, file: file, line: line)
    XCTAssertEqual(lhs.predictionWindow, rhs.predictionWindow, file: file, line: line)
    XCTAssertEqual(lhs.reserved, rhs.reserved, file: file, line: line)
}

private func assertEqual(_ lhs: TimeSyncPacket, _ rhs: TimeSyncPacket, file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertEqual(lhs.header, rhs.header, file: file, line: line)
    XCTAssertEqual(lhs.requestID, rhs.requestID, file: file, line: line)
    XCTAssertEqual(lhs.sender, rhs.sender, file: file, line: line)
    XCTAssertEqual(lhs.latencySample, rhs.latencySample, file: file, line: line)
    XCTAssertEqual(lhs.reserved, rhs.reserved, file: file, line: line)
}

private enum PacketGoldenFiles {
    enum Fixture: String {
        case commandsBaseline = "commands-baseline"
        case snapshotBaseline = "snapshot-baseline"
        case deltaFromBaseline = "delta-from-baseline"
        case timeSyncBaseline = "timesync-baseline"
    }

    static func data(for fixture: Fixture) throws -> Data {
        if let url = resourceURL(
            name: fixture.rawValue,
            extension: "npkt",
            subdirectory: "GoldenPackets"
        ) {
            return try Data(contentsOf: url)
        }

        if let url = resourceURL(
            name: "GoldenPackets/\(fixture.rawValue)",
            extension: "npkt",
            subdirectory: nil
        ) {
            return try Data(contentsOf: url)
        }

        if let url = resourceURL(
            name: fixture.rawValue,
            extension: "npkt",
            subdirectory: nil
        ) {
            return try Data(contentsOf: url)
        }

        let repoRoot = try RepositoryLocator.locateRoot()
        let fallback = repoRoot
            .appendingPathComponent("Tests/NumenNetworkTests/Resources/GoldenPackets")
            .appendingPathComponent("\(fixture.rawValue).npkt")
        guard FileManager.default.fileExists(atPath: fallback.path) else {
            throw PacketGoldenError.missingResource(fixture.rawValue)
        }
        return try Data(contentsOf: fallback)
    }

    private static func resourceURL(
        name: String,
        extension fileExtension: String,
        subdirectory: String?
    ) -> URL? {
        Bundle.module.url(
            forResource: name,
            withExtension: fileExtension,
            subdirectory: subdirectory
        )
    }
}

private enum PacketGoldenError: Error {
    case missingResource(String)
}

private enum PacketPayloadExpectation {
    case commands(CommandPacket)
    case snapshot(SnapshotPacket)
    case delta(DeltaPacket)
    case timeSync(TimeSyncPacket)

    func assertMatches(_ payload: PacketBinaryCodec.Payload, file: StaticString = #filePath, line: UInt = #line) {
        switch (self, payload) {
        case let (.commands(expected), .commands(decoded)):
            assertEqual(expected, decoded, file: file, line: line)
        case let (.snapshot(expected), .snapshots(decoded)):
            assertEqual(expected, decoded, file: file, line: line)
        case let (.delta(expected), .deltas(decoded)):
            assertEqual(expected, decoded, file: file, line: line)
        case let (.timeSync(expected), .timeSync(decoded)):
            assertEqual(expected, decoded, file: file, line: line)
        default:
            XCTFail("Payload/channel mismatch", file: file, line: line)
        }
    }
}

private extension Duration {
    var seconds: Double {
        let components = self.components
        let attosecondsPerSecond: Double = 1_000_000_000_000_000_000
        return Double(components.seconds) + Double(components.attoseconds) / attosecondsPerSecond
    }
}
