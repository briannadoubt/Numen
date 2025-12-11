import AxisCore
import Foundation
import Testing
@testable import NumenCore

@Test func coreBootstraps() async throws {
    #expect(Bool(true))
}

@Test func entityAndPlayerIdentifiersAdvanceDeterministically() async throws {
    let baseEntity: EntityID = .zero
    let nextEntity = baseEntity.next()
    #expect(nextEntity.rawValue == 1)
    #expect(EntityID.invalid.isValid == false)

    let player: PlayerID = 41
    let advancedPlayer = player.advanced(by: 1)
    #expect(advancedPlayer.rawValue == 42)
    #expect(PlayerID.invalid.isValid == false)

    var entitySet = Set<EntityID>()
    entitySet.insert(nextEntity)
    #expect(entitySet.contains(nextEntity))
}

@Test func ticksAdvanceAndCompareMonotonically() async throws {
    let tick: Tick = 5
    let later = tick.advanced(by: 10)
    #expect(later.rawValue == 15)
    #expect(later > tick)
    #expect(Tick.invalid.isValid == false)
}

@Test func simTimeCoversConversions() async throws {
    let onePointFive = SimTime.seconds(1.5)
    #expect(onePointFive.rawValue == 1_500_000)
    #expect(onePointFive.seconds == 1.5)

    let advanced = onePointFive.advanced(bySeconds: 0.5)
    #expect(advanced.rawValue == 2_000_000)
}

@Test func identifiersRoundTripThroughCodable() async throws {
    let encoder = JSONEncoder()
    let decoder = JSONDecoder()

    let entity = EntityID(rawValue: 99)
    let encodedEntity = try encoder.encode(entity)
    #expect(String(decoding: encodedEntity, as: UTF8.self) == "99")
    #expect(try decoder.decode(EntityID.self, from: encodedEntity) == entity)

    let player = PlayerID(rawValue: 7)
    let encodedPlayer = try encoder.encode(player)
    #expect(String(decoding: encodedPlayer, as: UTF8.self) == "7")
    #expect(try decoder.decode(PlayerID.self, from: encodedPlayer) == player)

    let tick = Tick(rawValue: 144)
    let encodedTick = try encoder.encode(tick)
    #expect(String(decoding: encodedTick, as: UTF8.self) == "144")
    #expect(try decoder.decode(Tick.self, from: encodedTick) == tick)

    let simTime = SimTime.seconds(2.25)
    let encodedSimTime = try encoder.encode(simTime)
    #expect(String(decoding: encodedSimTime, as: UTF8.self) == "2250000")
    #expect(try decoder.decode(SimTime.self, from: encodedSimTime) == simTime)
}

@Test func playerCommandCodableRoundTrip() async throws {
    let uuid = UUID(uuidString: "D1D1C4B8-6778-4EC9-87E4-D47AA381C564")!
    let metadata = PlayerCommand.AxisMetadata(
        playerUUID: uuid,
        sourceDevice: "keyboard",
        sourceElement: KeyboardKey.w.identifier,
        rawValue: 1,
        originalTimestamp: 42.0
    )

    let command = PlayerCommand(
        schemaVersion: 1,
        playerID: PlayerID(rawValue: 7),
        tick: Tick(rawValue: 33),
        issuedAt: SimTime.seconds(2.25),
        movement: .init(x: 0.25, y: 1).clampedMagnitude(),
        look: .init(x: -0.5, y: 0.35),
        actions: [.primaryFire, .jump],
        metadata: metadata
    )

    let encoder = JSONEncoder()
    let decoder = JSONDecoder()

    let data = try encoder.encode(command)
    let decoded = try decoder.decode(PlayerCommand.self, from: data)
    #expect(decoded == command)
}

@Test func playerCommandClientTickJSONRoundTrip() async throws {
    let command = PlayerCommand(
        schemaVersion: 2,
        playerID: PlayerID(rawValue: 5),
        tick: Tick(rawValue: 100),
        clientTick: Tick(rawValue: 95),
        issuedAt: SimTime.seconds(1.5),
        movement: .init(x: 1, y: 0),
        actions: [.primaryFire]
    )

    #expect(command.hasKnownClientTick)
    #expect(command.clientTick.rawValue == 95)

    // JSON round-trip
    let encoder = JSONEncoder()
    let decoder = JSONDecoder()
    let data = try encoder.encode(command)
    let decoded = try decoder.decode(PlayerCommand.self, from: data)
    #expect(decoded == command)
    #expect(decoded.clientTick.rawValue == 95)
}

@Test func axisEventTranslationProducesMovementAndActions() async throws {
    let movementEvent = InputEvent.controllerAxis(.leftStickY, value: 0.75, timestamp: 10)
    let movementCommand = PlayerCommand.fromAxisEvent(
        movementEvent,
        playerID: PlayerID(rawValue: 3),
        tick: Tick(rawValue: 120),
        issuedAt: SimTime.seconds(1.5)
    )

    #expect(movementCommand.movement.y == 0.75)
    #expect(movementCommand.look.isZero)
    #expect(movementCommand.metadata.sourceElement == ControllerAxis.leftStickY.identifier)

    let buttonEvent = InputEvent.controllerButton(.south, pressed: true, timestamp: 12)
    let actionCommand = PlayerCommand.fromAxisEvent(
        buttonEvent,
        playerID: PlayerID(rawValue: 3),
        tick: Tick(rawValue: 121),
        issuedAt: SimTime.seconds(1.6)
    )

    #expect(actionCommand.actions.contains(.primaryFire))
    #expect(actionCommand.metadata.sourceElement == ControllerButton.south.identifier)
}

@Test func playerCommandValidationRequiresKnownPlayer() async throws {
    let payload = PlayerCommandPayload(playerID: UUID(), inputEvent: .keyboard(.space, pressed: true))
    let command = payload.canonicalCommand(
        playerID: PlayerID(rawValue: 11),
        tick: Tick(rawValue: 5),
        issuedAt: SimTime.seconds(0.5)
    )

    let knownPlayers: Set<PlayerID> = [PlayerID(rawValue: 11), PlayerID(rawValue: 12)]
    try command.validate(knownPlayers: knownPlayers)

    do {
        let others: Set<PlayerID> = [PlayerID(rawValue: 99)]
        _ = try command.validate(knownPlayers: others)
        Issue.record("Validation should fail when the player does not exist")
    } catch let error as PlayerCommand.ValidationError {
        #expect(error == .unknownPlayer(PlayerID(rawValue: 11)))
    }
}

@Test func playerCommandPayloadPreservesAxisMetadata() async throws {
    let uuid = UUID()
    let payload = PlayerCommandPayload(
        playerID: uuid,
        inputEvent: .mouseButton(.left, pressed: true, timestamp: 8.0)
    )

    let command = PlayerCommand.fromAxisPayload(
        payload,
        playerID: PlayerID(rawValue: 5),
        tick: Tick(rawValue: 20),
        issuedAt: SimTime.seconds(0.25)
    )

    #expect(command.metadata.playerUUID == uuid)
    #expect(command.actions.contains(.primaryFire))
    #expect(command.metadata.sourceDevice == InputDevice.mouse.identifier)
}
