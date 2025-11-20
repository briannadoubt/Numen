import Foundation
import Testing
@testable import NumenCore

@Test func worldSnapshotCodablePreservesEntityOrdering() async throws {
    let componentsEntityOne: [WorldSnapshot.ComponentState] = [
        .init(identifier: "transform", payload: .init(bytes: [0, 1, 2])),
        .init(identifier: "health", payload: .init(bytes: [250]))
    ]

    let componentsEntityTwo: [WorldSnapshot.ComponentState] = [
        .init(identifier: "inventory", payload: .init(bytes: [3, 2, 1]))
    ]

    let snapshot = WorldSnapshot(
        tick: Tick(rawValue: 200),
        timestamp: SimTime.seconds(2.5),
        version: 1,
        entities: [
            .init(entity: EntityID(rawValue: 10), components: componentsEntityOne),
            .init(entity: EntityID(rawValue: 20), components: componentsEntityTwo)
        ]
    )

    let encoder = JSONEncoder()
    let decoder = JSONDecoder()

    let data = try encoder.encode(snapshot)
    let decoded = try decoder.decode(WorldSnapshot.self, from: data)

    #expect(decoded.entities.map { $0.entity } == snapshot.entities.map { $0.entity })
    let expectedFirstComponents = componentsEntityOne.sorted { $0.identifier.rawValue < $1.identifier.rawValue }
    #expect(decoded.entities[0].components.map { $0.identifier } == expectedFirstComponents.map { $0.identifier })
    let healthComponent = decoded.entities[0].components.first { $0.identifier.rawValue == "health" }
    #expect(healthComponent?.payload.bytes == [250])
}

@Test func deltaUpdateApplyingMaintainsOrderingAndMetadata() async throws {
    let initialSnapshot = WorldSnapshot(
        tick: Tick(rawValue: 10),
        timestamp: SimTime.seconds(1.0),
        version: 1,
        entities: [
            .init(
                entity: EntityID(rawValue: 1),
                components: [.init(identifier: "transform", payload: .init(bytes: [1, 1, 1]))]
            ),
            .init(
                entity: EntityID(rawValue: 2),
                components: [.init(identifier: "transform", payload: .init(bytes: [2, 2, 2]))]
            )
        ]
    )

    let delta = DeltaUpdate(
        tick: Tick(rawValue: 11),
        timestamp: SimTime.seconds(1.016),
        version: 2,
        entityChanges: [
            .init(
                entity: EntityID(rawValue: 2),
                operation: .upsert,
                components: [.init(identifier: "transform", payload: .init(bytes: [9, 9, 9]))]
            ),
            .init(
                entity: EntityID(rawValue: 3),
                operation: .upsert,
                components: [.init(identifier: "spawn", payload: .init(bytes: [5]))]
            ),
            .init(entity: EntityID(rawValue: 1), operation: .remove)
        ]
    )

    let merged = initialSnapshot.applying(delta)

    #expect(merged.tick == delta.tick)
    #expect(merged.timestamp == delta.timestamp)
    #expect(merged.version == delta.version)
    #expect(merged.entities.map { $0.entity } == [EntityID(rawValue: 2), EntityID(rawValue: 3)])
    #expect(merged.entities.first?.components.first?.payload.bytes == [9, 9, 9])

    let chained = delta.applied(to: initialSnapshot)
    #expect(chained == merged)
}

@Test func entityDiffOmitsUnchangedComponentsAndUsesMask() async throws {
    let baseline = WorldSnapshot.EntityState(
        entity: EntityID(rawValue: 7),
        components: [
            .init(identifier: "health", payload: .init(bytes: [100])),
            .init(identifier: "physics", payload: .init(bytes: [1, 2])),
            .init(identifier: "transform", payload: .init(bytes: [0, 0, 0]))
        ]
    )

    let current = WorldSnapshot.EntityState(
        entity: baseline.entity,
        components: [
            .init(identifier: "health", payload: .init(bytes: [90])),
            .init(identifier: "inventory", payload: .init(bytes: [3, 4])),
            .init(identifier: "transform", payload: .init(bytes: [0, 0, 0]))
        ]
    )

    guard let change = DeltaUpdate.EntityChange.diff(
        entity: baseline.entity,
        currentComponents: current.components,
        baselineComponents: baseline.components
    ) else {
        Issue.record("Expected diff to be generated for changed entity")
        return
    }

    #expect(change.components.count == 2)
    #expect(change.components.contains(where: { $0.identifier.rawValue == "health" }))
    #expect(change.components.contains(where: { $0.identifier.rawValue == "inventory" }))
    #expect(change.removedComponentMask.contains(1))
    #expect(change.removedComponentMask.setBitCount == 1)
}

@Test func componentMaskRemovalsApplyDeterministically() async throws {
    var snapshot = WorldSnapshot(
        tick: Tick(rawValue: 1),
        timestamp: SimTime.seconds(0.1),
        version: 1,
        entities: [
            .init(
                entity: EntityID(rawValue: 10),
                components: [
                    .init(identifier: "health", payload: .init(bytes: [100])),
                    .init(identifier: "physics", payload: .init(bytes: [5, 5])),
                    .init(identifier: "transform", payload: .init(bytes: [1, 2, 3]))
                ]
            )
        ]
    )

    var mask = DeltaUpdate.ComponentMask()
    mask.insert(1)
    let delta = DeltaUpdate(
        tick: Tick(rawValue: 2),
        timestamp: SimTime.seconds(0.116),
        version: 2,
        entityChanges: [
            .init(
                entity: EntityID(rawValue: 10),
                operation: .upsert,
                components: [
                    .init(identifier: "health", payload: .init(bytes: [80]))
                ],
                removedComponentMask: mask
            )
        ]
    )

    snapshot.apply(delta)
    #expect(snapshot.tick == delta.tick)
    guard let entity = snapshot.entities.first else {
        Issue.record("Expected entity to remain after delta application")
        return
    }

    #expect(entity.components.count == 2)
    #expect(entity.components.contains(where: { $0.identifier.rawValue == "health" && $0.payload.bytes == [80] }))
    #expect(!entity.components.contains(where: { $0.identifier.rawValue == "physics" }))
}
