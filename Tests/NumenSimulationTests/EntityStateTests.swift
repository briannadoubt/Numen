import Foundation
import NumenCore
import Testing
@testable import NumenSimulation

@Test func entityStateCodableRoundTripPreservesData() async throws {
    var attributes = EntityState.Attributes()
    attributes.upsertValue(.init(current: 75, minimum: 0, maximum: 100, regenPerSecond: 5), for: "health")
    attributes.upsertValue(.init(current: 40, minimum: 0, maximum: 50), for: "energy")

    let state = EntityState(
        id: 42,
        transform: SimTransform(
            position: SimVec3(x: 1, y: 2, z: 3),
            rotation: SimAngle(degrees: 90),
            scale: SimVec3(x: 1, y: 2, z: 1)
        ),
        kinematics: .init(
            linearVelocity: SimVec3(x: 5, y: 0, z: 0),
            linearAcceleration: SimVec3(x: 1, y: 0, z: 0),
            angularVelocity: SimAngle(degrees: 30),
            damping: 0.25
        ),
        attributes: attributes,
        flags: [.isPlayerControlled, .isVisible],
        controllingPlayer: PlayerID(rawValue: 7)
    )

    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    let data = try encoder.encode(state)
    let decoded = try JSONDecoder().decode(EntityState.self, from: data)

    #expect(decoded == state)
}

@Test func attributesMaintainDeterministicOrderingAndInterpolation() async throws {
    func computeBlend() -> EntityState.Attributes {
        var attributes = EntityState.Attributes()
        attributes.upsertValue(.init(current: 10, maximum: 20), for: "shield")
        attributes.upsertValue(.init(current: 80, maximum: 100), for: "health")
        attributes.upsertValue(.init(current: 30, maximum: 50), for: "energy")

        attributes.modifyValue(for: "health") { value in
            value.current = 90
        }

        var other = EntityState.Attributes()
        other.upsertValue(.init(current: 0, maximum: 0), for: "energy")
        other.upsertValue(.init(current: 10, maximum: 10), for: "stamina")

        return attributes.interpolated(to: other, t: 0.5)
    }

    // Test ordering is correct
    var attributes = EntityState.Attributes()
    attributes.upsertValue(.init(current: 10, maximum: 20), for: "shield")
    attributes.upsertValue(.init(current: 80, maximum: 100), for: "health")
    attributes.upsertValue(.init(current: 30, maximum: 50), for: "energy")
    let orderedKeys = attributes.orderedEntries.map(\.key.rawValue)
    #expect(orderedKeys == ["energy", "health", "shield"])

    // Test interpolation is deterministic
    let blended1 = computeBlend()
    let blended2 = computeBlend()
    #expect(blended1 == blended2)
}

@Test func componentRoundTripHydratesEquivalentEntityState() async throws {
    var attributes = EntityState.Attributes()
    attributes.upsertValue(.init(current: 35, minimum: 0, maximum: 50, regenPerSecond: 1), for: "energy")
    attributes.upsertValue(.init(current: 100, minimum: 0, maximum: 100), for: "health")

    let original = EntityState(
        id: 99,
        transform: SimTransform(position: SimVec3(x: 10, y: 0, z: -4)),
        kinematics: .init(
            linearVelocity: SimVec3(x: 0, y: 0, z: 12),
            linearAcceleration: SimVec3(x: 0, y: 0, z: -1),
            angularVelocity: SimAngle(degrees: 10),
            damping: 0.1
        ),
        attributes: attributes,
        flags: [.isAuthoritative, .isDynamic],
        controllingPlayer: PlayerID(rawValue: 3)
    )

    let components = original.makeSnapshotComponents()
    let snapshotEntity = WorldSnapshot.EntityState(entity: original.id, components: components)
    let reconstructed = EntityState(snapshotEntity: snapshotEntity)

    #expect(reconstructed == original)
}

@Test func collisionComponentSerializesAndRoundTrips() async throws {
    let collision = EntityState.Collision(offset: SimVec3(x: 0, y: 1, z: 0), halfExtents: SimVec3(x: 0.25, y: 0.75, z: 0.25))
    let original = EntityState(id: 123, collision: collision)

    let components = original.makeSnapshotComponents()
    #expect(components.contains { $0.identifier.rawValue == "entity.collision" })

    let reconstructed = EntityState(id: original.id, components: components)
    #expect(reconstructed.collision == collision)
}

@Test func interpolationBlendsSpatialValuesDeterministically() async throws {
    func computeInterpolation() -> EntityState {
        let start = EntityState(
            id: 1,
            transform: SimTransform(position: SimVec3(x: 0, y: 0, z: 0)),
            kinematics: .init(linearVelocity: SimVec3(x: 0, y: 0, z: 10))
        )

        let end = EntityState(
            id: 1,
            transform: SimTransform(position: SimVec3(x: 10, y: 0, z: 0), rotation: SimAngle(degrees: 90)),
            kinematics: .init(
                linearVelocity: SimVec3(x: 10, y: 0, z: 0),
                angularVelocity: SimAngle(degrees: 90),
                damping: 0.5
            )
        )

        return start.interpolated(to: end, t: 0.5)
    }

    let midpoint1 = computeInterpolation()
    let midpoint2 = computeInterpolation()

    #expect(midpoint1 == midpoint2)
    #expect(midpoint1.flags == [])
}

@Test func kinematicsInterpolationCarriesMaxSpeedOverrides() async throws {
    func computeBlend() -> EntityState.Kinematics {
        let start = EntityState.Kinematics(maxSpeedOverride: 2)
        let end = EntityState.Kinematics(maxSpeedOverride: 6)
        return start.interpolated(to: end, t: 0.25)
    }

    let blended1 = computeBlend()
    let blended2 = computeBlend()
    #expect(blended1 == blended2)

    // Test clearing override
    let start = EntityState.Kinematics(maxSpeedOverride: 2)
    let cleared = start.interpolated(to: .init(maxSpeedOverride: nil), t: 1)
    #expect(cleared.maxSpeedOverride == nil)

    let mid = start.interpolated(to: .init(maxSpeedOverride: nil), t: 0.5)
    #expect(mid.maxSpeedOverride == start.maxSpeedOverride)

    let adopted = EntityState.Kinematics(maxSpeedOverride: nil)
        .interpolated(to: .init(maxSpeedOverride: 4), t: 0.5)
    #expect(adopted.maxSpeedOverride == 4)
}

@Test func worldStateEntityBridgesEntityState() async throws {
    var attributes = EntityState.Attributes()
    attributes.upsertValue(.init(current: 5, maximum: 5), for: "ammo")

    let state = EntityState(
        id: 10,
        attributes: attributes,
        flags: [.isVisible]
    )

    var entity = WorldState.Entity(state: state)
    #expect(entity.entityState == state)

    var mutated = entity.entityState
    mutated.flags.insert(.isInvulnerable)
    entity.entityState = mutated

    #expect(entity.entityState.flags.contains(.isInvulnerable))
}

// MARK: - Performance regression tests

@Test func attributeBinarySearchFindsCorrectIndices() async throws {
    // Test the binary search optimization for EntityState.Attributes
    var attributes = EntityState.Attributes()

    // Insert in non-alphabetical order to test binary search ordering
    attributes.upsertValue(.init(current: 100, maximum: 100), for: "health")
    attributes.upsertValue(.init(current: 50, maximum: 100), for: "stamina")
    attributes.upsertValue(.init(current: 25, maximum: 50), for: "energy")
    attributes.upsertValue(.init(current: 10, maximum: 10), for: "ammo")
    attributes.upsertValue(.init(current: 75, maximum: 75), for: "shield")

    // Keys should be sorted alphabetically
    let keys = attributes.orderedEntries.map(\.key.rawValue)
    #expect(keys == ["ammo", "energy", "health", "shield", "stamina"])

    // Binary search should find all existing keys
    #expect(attributes.value(for: "health")?.current == 100)
    #expect(attributes.value(for: "stamina")?.current == 50)
    #expect(attributes.value(for: "energy")?.current == 25)
    #expect(attributes.value(for: "ammo")?.current == 10)
    #expect(attributes.value(for: "shield")?.current == 75)

    // Binary search should return nil for non-existent keys
    #expect(attributes.value(for: "nonexistent") == nil)
    #expect(attributes.value(for: "aaa") == nil)  // Before all keys
    #expect(attributes.value(for: "zzz") == nil)  // After all keys

    // Update existing value via binary search
    attributes.upsertValue(.init(current: 80, maximum: 100), for: "health")
    #expect(attributes.value(for: "health")?.current == 80)
    #expect(attributes.orderedEntries.count == 5)  // No duplicate

    // Remove via binary search
    let removed = attributes.removeValue(for: "energy")
    #expect(removed?.current == 25)
    #expect(attributes.value(for: "energy") == nil)
    #expect(attributes.orderedEntries.count == 4)
}

@Test func componentBinarySearchFindsCorrectComponents() async throws {
    // Test the binary search optimization for WorldState.Entity.upsertComponent
    var entity = WorldState.Entity(id: EntityID(rawValue: 1))

    // Add components via the optimized upsert path
    let transform = WorldSnapshot.ComponentState(
        identifier: ComponentIdentifier(rawValue: "entity.transform"),
        payload: WorldSnapshot.ComponentPayload(bytes: [1, 2, 3])
    )
    let collision = WorldSnapshot.ComponentState(
        identifier: ComponentIdentifier(rawValue: "entity.collision"),
        payload: WorldSnapshot.ComponentPayload(bytes: [4, 5, 6])
    )
    let kinematics = WorldSnapshot.ComponentState(
        identifier: ComponentIdentifier(rawValue: "entity.kinematics"),
        payload: WorldSnapshot.ComponentPayload(bytes: [7, 8, 9])
    )

    entity.upsertComponent(transform)
    entity.upsertComponent(collision)
    entity.upsertComponent(kinematics)

    // Components should be sorted by identifier
    let identifiers = entity.components.map(\.identifier.rawValue)
    #expect(identifiers == identifiers.sorted())

    // Binary search should find existing components
    #expect(entity.component(with: ComponentIdentifier(rawValue: "entity.transform"))?.payload.bytes == [1, 2, 3])
    #expect(entity.component(with: ComponentIdentifier(rawValue: "entity.collision"))?.payload.bytes == [4, 5, 6])
    #expect(entity.component(with: ComponentIdentifier(rawValue: "entity.kinematics"))?.payload.bytes == [7, 8, 9])

    // Binary search should return nil for non-existent components
    #expect(entity.component(with: ComponentIdentifier(rawValue: "nonexistent")) == nil)
    #expect(entity.component(with: ComponentIdentifier(rawValue: "aaa.first")) == nil)
    #expect(entity.component(with: ComponentIdentifier(rawValue: "zzz.last")) == nil)

    // Update existing component
    let updatedTransform = WorldSnapshot.ComponentState(
        identifier: ComponentIdentifier(rawValue: "entity.transform"),
        payload: WorldSnapshot.ComponentPayload(bytes: [10, 20, 30])
    )
    entity.upsertComponent(updatedTransform)
    #expect(entity.components.count == 3)  // No duplicate
    #expect(entity.component(with: ComponentIdentifier(rawValue: "entity.transform"))?.payload.bytes == [10, 20, 30])

    // Remove component via binary search
    let removed = entity.removeComponent(with: ComponentIdentifier(rawValue: "entity.collision"))
    #expect(removed == true)
    #expect(entity.component(with: ComponentIdentifier(rawValue: "entity.collision")) == nil)
    #expect(entity.components.count == 2)

    // Remove non-existent should return false
    #expect(entity.removeComponent(with: ComponentIdentifier(rawValue: "nonexistent")) == false)
}

@Test func entityStorageSwapRemoveMaintainsCorrectness() async throws {
    // Test the O(1) swap-remove optimization for EntityStorage
    var worldState = WorldState(parameters: .standard)

    // Add entities
    for i in 1...10 {
        var entity = WorldState.Entity(id: EntityID(rawValue: UInt64(i)))
        entity.upsertComponent(WorldSnapshot.ComponentState(
            identifier: ComponentIdentifier(rawValue: "test"),
            payload: WorldSnapshot.ComponentPayload(bytes: [UInt8(i)])
        ))
        worldState.upsert(entity: entity)
    }

    #expect(worldState.orderedEntities.count == 10)

    // Remove from middle - should use swap-remove
    let removed = worldState.removeEntity(withID: EntityID(rawValue: 5))
    #expect(removed != nil)
    #expect(removed?.id.rawValue == 5)
    #expect(worldState.orderedEntities.count == 9)

    // Verify all remaining entities are accessible
    for i in [1, 2, 3, 4, 6, 7, 8, 9, 10] {
        let entity = worldState.entity(withID: EntityID(rawValue: UInt64(i)))
        #expect(entity != nil, "Entity \(i) should exist")
        #expect(entity?.id.rawValue == UInt64(i))
    }

    // Entity 5 should be gone
    #expect(worldState.entity(withID: EntityID(rawValue: 5)) == nil)

    // Remove from end
    let lastRemoved = worldState.removeEntity(withID: EntityID(rawValue: 10))
    #expect(lastRemoved?.id.rawValue == 10)
    #expect(worldState.orderedEntities.count == 8)

    // Remove from beginning
    let firstRemoved = worldState.removeEntity(withID: EntityID(rawValue: 1))
    #expect(firstRemoved?.id.rawValue == 1)
    #expect(worldState.orderedEntities.count == 7)
}

// MARK: - Stability regression tests

@Test func entityStateDecodesGracefullyWithCorruptedComponents() async throws {
    // Simulates corrupted network data that could crash with preconditionFailure
    let corruptedPayload = WorldSnapshot.ComponentPayload(bytes: [0xFF, 0xFE, 0x00, 0x01])
    let corruptedComponent = WorldSnapshot.ComponentState(
        identifier: ComponentIdentifier(rawValue: "entity.transform"),
        payload: corruptedPayload
    )

    let snapshotEntity = WorldSnapshot.EntityState(
        entity: EntityID(rawValue: 42),
        components: [corruptedComponent]
    )

    // This should NOT crash - EntityState should handle invalid data gracefully
    let reconstructed = EntityState(snapshotEntity: snapshotEntity)

    // Entity should be created with default values when component decoding fails
    #expect(reconstructed.id.rawValue == 42)
    #expect(reconstructed.transform == SimTransform())
}

@Test func entityStateHandlesMixedValidAndCorruptedComponents() async throws {
    // Create a valid collision component - wrapped in CollisionComponentPayload structure
    let validCollision = EntityState.Collision(
        offset: SimVec3(x: 0, y: 1, z: 0),
        halfExtents: SimVec3(x: 0.5, y: 0.5, z: 0.5)
    )
    // EntityState wraps collision in {"collision": {...}} wrapper for encoding
    struct CollisionWrapper: Codable {
        var collision: EntityState.Collision
    }
    let encoder = NumenCodec.JSON.encoder(prettyPrinted: false)
    let validData = try encoder.encode(CollisionWrapper(collision: validCollision))
    let validPayload = WorldSnapshot.ComponentPayload(bytes: Array(validData))
    let validComponent = WorldSnapshot.ComponentState(
        identifier: ComponentIdentifier(rawValue: "entity.collision"),
        payload: validPayload
    )

    // Create a corrupted transform component
    let corruptedPayload = WorldSnapshot.ComponentPayload(bytes: [0x00, 0x01, 0x02])
    let corruptedComponent = WorldSnapshot.ComponentState(
        identifier: ComponentIdentifier(rawValue: "entity.transform"),
        payload: corruptedPayload
    )

    let snapshotEntity = WorldSnapshot.EntityState(
        entity: EntityID(rawValue: 99),
        components: [validComponent, corruptedComponent]
    )

    // Should decode valid components while gracefully handling corrupted ones
    let reconstructed = EntityState(snapshotEntity: snapshotEntity)

    #expect(reconstructed.id.rawValue == 99)
    #expect(reconstructed.collision == validCollision)
    #expect(reconstructed.transform == SimTransform()) // Default when corrupted
}
