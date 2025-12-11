import AxisCore
import Foundation
import Testing
@testable import NumenCore

private extension Data {
    var hexString: String {
        map { String(format: "%02X", $0) }.joined()
    }
}

private func samplePlayerCommand() -> PlayerCommand {
    PlayerCommand(
        schemaVersion: 1,
        playerID: PlayerID(rawValue: 7),
        tick: Tick(rawValue: 33),
        issuedAt: SimTime(rawValue: 2_500_000),
        movement: .init(x: 0.5, y: -0.25),
        look: .init(x: -0.5, y: 0.35),
        actions: [.primaryFire, .jump],
        metadata: .init(
            playerUUID: UUID(uuidString: "26FB995E-FC77-48E5-8FEF-592CF1A6D382"),
            sourceDevice: "keyboard",
            sourceElement: KeyboardKey.w.identifier,
            rawValue: 0.75,
            originalTimestamp: 42.5
        )
    )
}

private func sampleSnapshot() -> WorldSnapshot {
    WorldSnapshot(
        tick: Tick(rawValue: 120),
        timestamp: SimTime(rawValue: 4_000_000),
        version: 1,
        entities: [
            .init(
                entity: EntityID(rawValue: 5),
                components: [
                    .init(identifier: "transform", payload: .init(bytes: [1, 2, 3, 4])),
                    .init(identifier: "health", payload: .init(bytes: [200]))
                ]
            ),
            .init(
                entity: EntityID(rawValue: 9),
                components: [
                    .init(identifier: "inventory", payload: .init(bytes: [9, 8, 7]))
                ]
            )
        ]
    )
}

@Test func jsonDumpProducesDebugFriendlyOutput() async throws {
    let json = try NumenCodec.JSON.dump(samplePlayerCommand())
    #expect(json.contains("\n  \"actions\" : 5"))
    #expect(json.contains("\"sourceDevice\" : \"keyboard\""))
    #expect(json.hasSuffix("\n}"))
}

@Test func playerCommandBinaryEncodingIsDeterministic() async throws {
    let command = samplePlayerCommand()
    let encoded = try NumenCodec.Binary.encode(command, kind: .playerCommand)
    let hex = encoded.hexString
    let expectedHex = "4E4D554E01000002000000005A00000001070000002100000000000000A0252600000000000000003F000080BE000000BF3333B33E05000126FB995EFC7748E58FEF592CF1A6D38208006B6579626F61726406006B65795F3236000000000000E83F0000000000404540"
    #expect(hex == expectedHex)

    let decoded: PlayerCommand = try NumenCodec.Binary.decode(encoded, as: .playerCommand)
    #expect(decoded == command)
}

@Test func worldSnapshotBinaryEncodingIsDeterministic() async throws {
    let snapshot = sampleSnapshot()
    let encoded = try NumenCodec.Binary.encode(snapshot, kind: .worldSnapshot)
    let hex = encoded.hexString
    let expectedHex = "4E4D554E01000003000000005E000000780000000000000000093D000000000001000000020000000500000000000000020006006865616C746801000000C809007472616E73666F726D0400000001020304090000000000000001000900696E76656E746F727903000000090807"
    #expect(hex == expectedHex)

    let decoded: WorldSnapshot = try NumenCodec.Binary.decode(encoded, as: .worldSnapshot)
    #expect(decoded == snapshot)
}

@Test func decodeRejectsPayloadKindMismatches() async throws {
    let data = try NumenCodec.Binary.encode(samplePlayerCommand(), kind: .playerCommand)

    do {
        let _: WorldSnapshot = try NumenCodec.Binary.decode(data, as: .worldSnapshot)
        Issue.record("Decoding should have failed due to header mismatch")
    } catch let error as NumenCodec.Binary.Error {
        #expect(error == .mismatchedPayloadKind(expected: .worldSnapshot, actual: .playerCommand))
    }
}

@Test func playerCommandSchemaV2IncludesClientTick() async throws {
    let command = PlayerCommand(
        schemaVersion: 2,
        playerID: PlayerID(rawValue: 7),
        tick: Tick(rawValue: 100),
        clientTick: Tick(rawValue: 95),  // Client was viewing tick 95 (5 tick delay)
        issuedAt: SimTime(rawValue: 1_666_667),
        movement: .init(x: 1, y: 0),
        look: .zero,
        actions: [.primaryFire],
        metadata: .placeholder
    )

    let encoded = try NumenCodec.Binary.encode(command, kind: .playerCommand)
    let decoded: PlayerCommand = try NumenCodec.Binary.decode(encoded, as: .playerCommand)

    #expect(decoded.schemaVersion == 2)
    #expect(decoded.tick.rawValue == 100)
    #expect(decoded.clientTick.rawValue == 95)
    #expect(decoded.hasKnownClientTick)
    #expect(decoded == command)
}

@Test func playerCommandSchemaV1DecodesWithZeroClientTick() async throws {
    // Schema V1 commands have unknown client tick
    let v1Command = samplePlayerCommand()
    #expect(v1Command.schemaVersion == 1)

    let encoded = try NumenCodec.Binary.encode(v1Command, kind: .playerCommand)
    let decoded: PlayerCommand = try NumenCodec.Binary.decode(encoded, as: .playerCommand)

    #expect(decoded.clientTick == .zero)
    #expect(!decoded.hasKnownClientTick)
}
