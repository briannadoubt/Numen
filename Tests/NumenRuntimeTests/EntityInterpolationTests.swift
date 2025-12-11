import Foundation
import Testing
@testable import NumenRuntime
@testable import NumenSimulation
import NumenCore

// MARK: - Single Entity Interpolation

@Suite("Entity Interpolation - Single Entity")
struct SingleEntityInterpolationTests {
    @Test("Interpolates position at alpha 0.5")
    func interpolatesPositionAtHalf() {
        let from = makeSnapshot(tick: 1, timestamp: 1000, entities: [
            makeEntity(id: 1, x: 0, y: 0, z: 0)
        ])
        let to = makeSnapshot(tick: 2, timestamp: 2000, entities: [
            makeEntity(id: 1, x: 10, y: 20, z: 30)
        ])

        let pair = InterpolationPair(from: from, to: to, alpha: 0.5)
        let interpolated = pair.interpolate(entity: EntityID(rawValue: 1))

        #expect(interpolated != nil)
        #expect(interpolated?.transform.position.x == 5)
        #expect(interpolated?.transform.position.y == 10)
        #expect(interpolated?.transform.position.z == 15)
    }

    @Test("Interpolates position at alpha 0")
    func interpolatesPositionAtZero() {
        let from = makeSnapshot(tick: 1, timestamp: 1000, entities: [
            makeEntity(id: 1, x: 0, y: 0, z: 0)
        ])
        let to = makeSnapshot(tick: 2, timestamp: 2000, entities: [
            makeEntity(id: 1, x: 10, y: 10, z: 10)
        ])

        let pair = InterpolationPair(from: from, to: to, alpha: 0)
        let interpolated = pair.interpolate(entity: EntityID(rawValue: 1))

        #expect(interpolated?.transform.position.x == 0)
        #expect(interpolated?.transform.position.y == 0)
        #expect(interpolated?.transform.position.z == 0)
    }

    @Test("Interpolates position at alpha 1")
    func interpolatesPositionAtOne() {
        let from = makeSnapshot(tick: 1, timestamp: 1000, entities: [
            makeEntity(id: 1, x: 0, y: 0, z: 0)
        ])
        let to = makeSnapshot(tick: 2, timestamp: 2000, entities: [
            makeEntity(id: 1, x: 10, y: 10, z: 10)
        ])

        let pair = InterpolationPair(from: from, to: to, alpha: 1.0)
        let interpolated = pair.interpolate(entity: EntityID(rawValue: 1))

        #expect(interpolated?.transform.position.x == 10)
        #expect(interpolated?.transform.position.y == 10)
        #expect(interpolated?.transform.position.z == 10)
    }

    @Test("Returns nil for non-existent entity")
    func returnsNilForNonExistent() {
        let from = makeSnapshot(tick: 1, timestamp: 1000, entities: [
            makeEntity(id: 1, x: 0, y: 0, z: 0)
        ])
        let to = makeSnapshot(tick: 2, timestamp: 2000, entities: [
            makeEntity(id: 1, x: 10, y: 10, z: 10)
        ])

        let pair = InterpolationPair(from: from, to: to, alpha: 0.5)
        let interpolated = pair.interpolate(entity: EntityID(rawValue: 999))

        #expect(interpolated == nil)
    }
}

// MARK: - Spawn/Despawn Handling

@Suite("Entity Interpolation - Spawn/Despawn")
struct SpawnDespawnInterpolationTests {
    @Test("Just spawned entity returns to state")
    func justSpawnedReturnsToState() {
        let from = makeSnapshot(tick: 1, timestamp: 1000, entities: [])
        let to = makeSnapshot(tick: 2, timestamp: 2000, entities: [
            makeEntity(id: 1, x: 10, y: 20, z: 30)
        ])

        let pair = InterpolationPair(from: from, to: to, alpha: 0.5)
        let interpolated = pair.interpolate(entity: EntityID(rawValue: 1))

        #expect(interpolated != nil)
        #expect(interpolated?.transform.position.x == 10)
        #expect(interpolated?.transform.position.y == 20)
        #expect(interpolated?.transform.position.z == 30)
    }

    @Test("Despawning entity returns from state")
    func despawningReturnsFromState() {
        let from = makeSnapshot(tick: 1, timestamp: 1000, entities: [
            makeEntity(id: 1, x: 5, y: 10, z: 15)
        ])
        let to = makeSnapshot(tick: 2, timestamp: 2000, entities: [])

        let pair = InterpolationPair(from: from, to: to, alpha: 0.5)
        let interpolated = pair.interpolate(entity: EntityID(rawValue: 1))

        #expect(interpolated != nil)
        #expect(interpolated?.transform.position.x == 5)
        #expect(interpolated?.transform.position.y == 10)
        #expect(interpolated?.transform.position.z == 15)
    }

    @Test("Detects spawned entity IDs")
    func detectsSpawnedEntityIDs() {
        let from = makeSnapshot(tick: 1, timestamp: 1000, entities: [
            makeEntity(id: 1, x: 0, y: 0, z: 0)
        ])
        let to = makeSnapshot(tick: 2, timestamp: 2000, entities: [
            makeEntity(id: 1, x: 10, y: 10, z: 10),
            makeEntity(id: 2, x: 20, y: 20, z: 20)
        ])

        let pair = InterpolationPair(from: from, to: to, alpha: 0.5)

        #expect(pair.spawnedEntityIDs == [EntityID(rawValue: 2)])
        #expect(pair.despawnedEntityIDs.isEmpty)
        #expect(pair.persistentEntityIDs == [EntityID(rawValue: 1)])
    }

    @Test("Detects despawned entity IDs")
    func detectsDespawnedEntityIDs() {
        let from = makeSnapshot(tick: 1, timestamp: 1000, entities: [
            makeEntity(id: 1, x: 0, y: 0, z: 0),
            makeEntity(id: 2, x: 10, y: 10, z: 10)
        ])
        let to = makeSnapshot(tick: 2, timestamp: 2000, entities: [
            makeEntity(id: 1, x: 10, y: 10, z: 10)
        ])

        let pair = InterpolationPair(from: from, to: to, alpha: 0.5)

        #expect(pair.spawnedEntityIDs.isEmpty)
        #expect(pair.despawnedEntityIDs == [EntityID(rawValue: 2)])
        #expect(pair.persistentEntityIDs == [EntityID(rawValue: 1)])
    }
}

// MARK: - Multiple Entities

@Suite("Entity Interpolation - Multiple Entities")
struct MultipleEntityInterpolationTests {
    @Test("Interpolates all entities")
    func interpolatesAllEntities() {
        let from = makeSnapshot(tick: 1, timestamp: 1000, entities: [
            makeEntity(id: 1, x: 0, y: 0, z: 0),
            makeEntity(id: 2, x: 100, y: 100, z: 100)
        ])
        let to = makeSnapshot(tick: 2, timestamp: 2000, entities: [
            makeEntity(id: 1, x: 10, y: 10, z: 10),
            makeEntity(id: 2, x: 200, y: 200, z: 200)
        ])

        let pair = InterpolationPair(from: from, to: to, alpha: 0.5)
        let interpolated = pair.interpolatedEntities()

        #expect(interpolated.count == 2)

        let entity1 = interpolated.first { $0.id == EntityID(rawValue: 1) }
        let entity2 = interpolated.first { $0.id == EntityID(rawValue: 2) }

        #expect(entity1?.transform.position.x == 5)
        #expect(entity2?.transform.position.x == 150)
    }

    @Test("Interpolated entities includes spawned and despawned")
    func includesSpawnedAndDespawned() {
        let from = makeSnapshot(tick: 1, timestamp: 1000, entities: [
            makeEntity(id: 1, x: 0, y: 0, z: 0),  // persistent
            makeEntity(id: 2, x: 50, y: 50, z: 50)  // will despawn
        ])
        let to = makeSnapshot(tick: 2, timestamp: 2000, entities: [
            makeEntity(id: 1, x: 10, y: 10, z: 10),  // persistent
            makeEntity(id: 3, x: 100, y: 100, z: 100)  // just spawned
        ])

        let pair = InterpolationPair(from: from, to: to, alpha: 0.5)
        let interpolated = pair.interpolatedEntities()

        #expect(interpolated.count == 3)

        let entity1 = interpolated.first { $0.id == EntityID(rawValue: 1) }
        let entity2 = interpolated.first { $0.id == EntityID(rawValue: 2) }
        let entity3 = interpolated.first { $0.id == EntityID(rawValue: 3) }

        #expect(entity1?.transform.position.x == 5)  // interpolated
        #expect(entity2?.transform.position.x == 50)  // despawning, shows from
        #expect(entity3?.transform.position.x == 100)  // spawned, shows to
    }
}

// MARK: - Local Player Exclusion

@Suite("Entity Interpolation - Local Player Exclusion")
struct LocalPlayerExclusionTests {
    @Test("Excludes locally controlled entity")
    func excludesLocallyControlled() {
        let localPlayerID = PlayerID(rawValue: 42)

        let from = makeSnapshot(tick: 1, timestamp: 1000, entities: [
            makeEntity(id: 1, x: 0, y: 0, z: 0, controllingPlayer: localPlayerID)
        ])
        let to = makeSnapshot(tick: 2, timestamp: 2000, entities: [
            makeEntity(id: 1, x: 10, y: 10, z: 10, controllingPlayer: localPlayerID)
        ])

        let pair = InterpolationPair(from: from, to: to, alpha: 0.5)
        let interpolated = pair.interpolate(entity: EntityID(rawValue: 1), excludingLocalPlayer: localPlayerID)

        #expect(interpolated == nil)
    }

    @Test("Includes non-locally controlled entity")
    func includesNonLocallyControlled() {
        let localPlayerID = PlayerID(rawValue: 42)
        let otherPlayerID = PlayerID(rawValue: 99)

        let from = makeSnapshot(tick: 1, timestamp: 1000, entities: [
            makeEntity(id: 1, x: 0, y: 0, z: 0, controllingPlayer: otherPlayerID)
        ])
        let to = makeSnapshot(tick: 2, timestamp: 2000, entities: [
            makeEntity(id: 1, x: 10, y: 10, z: 10, controllingPlayer: otherPlayerID)
        ])

        let pair = InterpolationPair(from: from, to: to, alpha: 0.5)
        let interpolated = pair.interpolate(entity: EntityID(rawValue: 1), excludingLocalPlayer: localPlayerID)

        #expect(interpolated != nil)
        #expect(interpolated?.transform.position.x == 5)
    }
}

// MARK: - Interpolated Snapshot

@Suite("Entity Interpolation - Interpolated Snapshot")
struct InterpolatedSnapshotTests {
    @Test("Creates interpolated snapshot")
    func createsInterpolatedSnapshot() {
        let from = makeSnapshot(tick: 1, timestamp: 1000, entities: [
            makeEntity(id: 1, x: 0, y: 0, z: 0),
            makeEntity(id: 2, x: 100, y: 100, z: 100)
        ])
        let to = makeSnapshot(tick: 2, timestamp: 2000, entities: [
            makeEntity(id: 1, x: 10, y: 10, z: 10),
            makeEntity(id: 2, x: 200, y: 200, z: 200)
        ])

        let pair = InterpolationPair(from: from, to: to, alpha: 0.5)
        let snapshot = pair.interpolatedSnapshot()

        #expect(snapshot.tick == to.tick)
        #expect(snapshot.entities.count == 2)
    }

    @Test("Interpolated timestamp is between from and to")
    func interpolatedTimestampBetween() {
        let from = makeSnapshot(tick: 1, timestamp: 1000, entities: [])
        let to = makeSnapshot(tick: 2, timestamp: 2000, entities: [])

        let pair = InterpolationPair(from: from, to: to, alpha: 0.5)
        let snapshot = pair.interpolatedSnapshot()

        #expect(snapshot.timestamp.rawValue == 1500)
    }
}

// MARK: - Helpers

private func makeSnapshot(
    tick: UInt64,
    timestamp: UInt64,
    entities: [WorldSnapshot.EntityState]
) -> WorldSnapshot {
    WorldSnapshot(
        tick: Tick(rawValue: tick),
        timestamp: SimTime(rawValue: timestamp),
        entities: entities
    )
}

private func makeEntity(
    id: UInt64,
    x: Float,
    y: Float,
    z: Float,
    controllingPlayer: PlayerID? = nil
) -> WorldSnapshot.EntityState {
    let entity = EntityState(
        id: EntityID(rawValue: id),
        transform: SimTransform(position: SimVec3(x: x, y: y, z: z)),
        controllingPlayer: controllingPlayer
    )
    return WorldSnapshot.EntityState(
        entity: entity.id,
        components: entity.makeSnapshotComponents()
    )
}
