// RealityKit registry tests require a RealityKit-compatible environment; enable with -DNUMEN_ENABLE_REALITYKIT_TESTS.
#if NUMEN_ENABLE_REALITYKIT_TESTS && canImport(RealityKit)
import RealityKit
import Testing
@testable import NumenCore
@testable import NumenRealityKit

@MainActor
@Test func registryProvidesBidirectionalLookups() async throws {
    guard RealityKitTestSupport.isAvailable() else { return }
    let registry = RealityKitIDRegistry()
    let entity = Entity()
    let id = EntityID(rawValue: 101)

    registry.register(entity, for: id)

    #expect(registry.entity(for: id) === entity)
    #expect(registry.identifier(for: entity) == id)
    #expect(registry.activeMappings().count == 1)
    #expect(registry.activeCount == 1)
}

@MainActor
@Test func registryRemovesMappingsWhenEntitiesAreRemoved() async throws {
    guard RealityKitTestSupport.isAvailable() else { return }
    let registry = RealityKitIDRegistry()
    let entity = Entity()
    let id = EntityID(rawValue: 7)

    registry.register(entity, for: id)
    _ = registry.remove(entity: entity)

    #expect(registry.entity(for: id) == nil)
    #expect(registry.identifier(for: entity) == nil)
    #expect(registry.activeCount == 0)
}

@MainActor
@Test func registrySupportsIdReuseAndWeakCleanup() async throws {
    guard RealityKitTestSupport.isAvailable() else { return }
    let registry = RealityKitIDRegistry()
    var entity: Entity? = Entity()
    let firstID = EntityID(rawValue: 1)
    let secondID = EntityID(rawValue: 2)

    registry.register(entity!, for: firstID)
    _ = registry.remove(id: firstID)
    registry.register(entity!, for: secondID)

    #expect(registry.identifier(for: entity!) == secondID)

    entity = nil // release strong reference to allow weak cleanup
    registry.cleanupDeadReferences()

    #expect(registry.activeCount == 0)
    #expect(registry.entity(for: secondID) == nil)
}
#endif
