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
