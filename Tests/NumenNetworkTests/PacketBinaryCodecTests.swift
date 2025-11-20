import Foundation
import NumenCore
import Testing
@testable import NumenNetwork

@Test func packetBinaryCodecRoundTripsPackets() throws {
    let commandTick = Tick(rawValue: 180)
    let commandPacket = makeCommandPacket(tick: commandTick)
    let commandData = try PacketBinaryCodec.encode(commandPacket)
    let decodedCommand = try PacketBinaryCodec.decodeCommandPacket(commandData)
    assertEqual(commandPacket, decodedCommand)

    let snapshotTick = Tick(rawValue: 240)
    let snapshotPacket = makeSnapshotPacket(tick: snapshotTick)
    let snapshotData = try PacketBinaryCodec.encode(snapshotPacket)
    let decodedSnapshot = try PacketBinaryCodec.decodeSnapshotPacket(snapshotData)
    assertEqual(snapshotPacket, decodedSnapshot)

    let deltaPacket = makeDeltaPacket(tick: Tick(rawValue: 320), baseline: Tick(rawValue: 300))
    let deltaData = try PacketBinaryCodec.encode(deltaPacket)
    let decodedDelta = try PacketBinaryCodec.decodeDeltaPacket(deltaData)
    assertEqual(deltaPacket, decodedDelta)

    let timeSyncPacket = makeTimeSyncPacket(tick: Tick(rawValue: 400))
    let timeSyncData = try PacketBinaryCodec.encode(timeSyncPacket)
    let decodedTimeSync = try PacketBinaryCodec.decodeTimeSyncPacket(timeSyncData)
    assertEqual(timeSyncPacket, decodedTimeSync)

    switch try PacketBinaryCodec.decode(commandData) {
    case .commands:
        break
    default:
        Issue.record("Expected commands payload from round-trip decode")
    }
}

@Test func packetBinaryCodecRejectsChecksumMismatch() throws {
    let packet = makeCommandPacket(tick: Tick(rawValue: 512))
    let encoded = try PacketBinaryCodec.encode(packet)
    let originalHeader = try PacketBinaryCodec.peekHeader(from: encoded)

    var corrupted = encoded
    let crcStart = PacketBinaryCodec.Header.byteCount - 4
    let crcRange = crcStart..<PacketBinaryCodec.Header.byteCount
    corrupted.replaceSubrange(crcRange, with: Data(repeating: 0, count: 4))

    do {
        _ = try PacketBinaryCodec.decode(corrupted)
        Issue.record("Expected checksum mismatch to throw")
    } catch let error as PacketBinaryCodec.Error {
        #expect(error == .checksumMismatch(expected: 0, actual: originalHeader.payloadCRC32))
    }
}

@Test func packetBinaryCodecRejectsUnsupportedVersion() throws {
    let packet = makeSnapshotPacket(tick: Tick(rawValue: 600))
    var data = try PacketBinaryCodec.encode(packet)
    let versionRange = 4..<6
    data.replaceSubrange(versionRange, with: Data([0x02, 0x00]))

    do {
        _ = try PacketBinaryCodec.decode(data)
        Issue.record("Expected unsupported version error")
    } catch let error as PacketBinaryCodec.Error {
        #expect(error == .unsupportedVersion(2))
    }
}

@Test func packetBinaryCodecDetectsChannelTampering() throws {
    let packet = makeCommandPacket(tick: Tick(rawValue: 720))
    var data = try PacketBinaryCodec.encode(packet)
    let channelOffset = 7
    data[channelOffset] = PacketHeader.Channel.snapshots.rawValue

    do {
        _ = try PacketBinaryCodec.decode(data)
        Issue.record("Expected channel mismatch error")
    } catch let error as PacketBinaryCodec.Error {
        #expect(error == .unexpectedChannel(expected: .snapshots, actual: .commands))
    }
}

@Test func packetBinaryCodecPeekHeaderMatchesChannel() throws {
    let packet = makeDeltaPacket(tick: Tick(rawValue: 810), baseline: Tick(rawValue: 808))
    let data = try PacketBinaryCodec.encode(packet)
    let header = try PacketBinaryCodec.peekHeader(from: data)
    #expect(header.channel == .deltas)
    #expect(header.payloadByteCount == UInt32(data.count - PacketBinaryCodec.Header.byteCount))
}

@Test func packetBinaryEncodingMeetsSixtyHertzBudget() throws {
    let tickStart: UInt64 = 900
    var packets: [CommandPacket] = []
    let iterations = 128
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

    #expect(encodeError == nil)
    let averageSeconds = duration.seconds / Double(iterations)
    if encodeError == nil {
        let avgMicroseconds = averageSeconds * 1_000_000
        print(String(format: "PacketBinaryCodec avg encode: %.3f µs", avgMicroseconds))
    }
    let frameBudgetSeconds = 1.0 / 60.0
    #expect(averageSeconds <= frameBudgetSeconds, "Encoding must stay within the 60 Hz frame budget per packet")
}

private func assertEqual(_ lhs: CommandPacket, _ rhs: CommandPacket) {
    #expect(lhs.header == rhs.header)
    #expect(lhs.sender == rhs.sender)
    #expect(lhs.commands == rhs.commands)
    #expect(lhs.predictionWindow == rhs.predictionWindow)
    #expect(lhs.reserved == rhs.reserved)
}

private func assertEqual(_ lhs: SnapshotPacket, _ rhs: SnapshotPacket) {
    #expect(lhs.header == rhs.header)
    #expect(lhs.snapshot == rhs.snapshot)
    #expect(lhs.authoritativePeer == rhs.authoritativePeer)
    #expect(lhs.acknowledgedCommandTick == rhs.acknowledgedCommandTick)
    #expect(lhs.reserved == rhs.reserved)
}

private func assertEqual(_ lhs: DeltaPacket, _ rhs: DeltaPacket) {
    #expect(lhs.header == rhs.header)
    #expect(lhs.baselineTick == rhs.baselineTick)
    #expect(lhs.delta == rhs.delta)
    #expect(lhs.predictionWindow == rhs.predictionWindow)
    #expect(lhs.reserved == rhs.reserved)
}

private func assertEqual(_ lhs: TimeSyncPacket, _ rhs: TimeSyncPacket) {
    #expect(lhs.header == rhs.header)
    #expect(lhs.requestID == rhs.requestID)
    #expect(lhs.sender == rhs.sender)
    #expect(lhs.latencySample == rhs.latencySample)
    #expect(lhs.reserved == rhs.reserved)
}

private extension Duration {
    var seconds: Double {
        let components = self.components
        let attosecondsPerSecond: Double = 1_000_000_000_000_000_000
        return Double(components.seconds) + Double(components.attoseconds) / attosecondsPerSecond
    }
}
