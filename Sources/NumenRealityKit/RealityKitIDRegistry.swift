#if canImport(RealityKit)
import RealityKit
import NumenCore

/// Bi-directional registry that tracks the association between simulation `EntityID`s and
/// RealityKit entities. The registry is main-actor isolated to match RealityKit threading
/// expectations and uses weak storage so despawned entities don't linger.
@MainActor
public final class RealityKitIDRegistry {
    private struct WeakEntity {
        weak var reference: Entity?
    }

    private var idToEntity: [EntityID: WeakEntity] = [:]
    private var entityToID: [ObjectIdentifier: EntityID] = [:]

    public init() {}

    public func register(_ entity: Entity, for id: EntityID) {
        cleanupDeadReferences()
        idToEntity[id] = WeakEntity(reference: entity)
        entityToID[ObjectIdentifier(entity)] = id
    }

    public func entity(for id: EntityID) -> Entity? {
        guard let entity = idToEntity[id]?.reference else {
            idToEntity.removeValue(forKey: id)
            return nil
        }
        return entity
    }

    public func identifier(for entity: Entity) -> EntityID? {
        entityToID[ObjectIdentifier(entity)]
    }

    @discardableResult
    public func remove(id: EntityID) -> Entity? {
        let entity = idToEntity.removeValue(forKey: id)?.reference
        if let entity {
            entityToID.removeValue(forKey: ObjectIdentifier(entity))
        }
        return entity
    }

    @discardableResult
    public func remove(entity: Entity) -> EntityID? {
        let objectID = ObjectIdentifier(entity)
        guard let id = entityToID.removeValue(forKey: objectID) else { return nil }
        if let stored = idToEntity[id]?.reference, stored === entity {
            idToEntity.removeValue(forKey: id)
        }
        return id
    }

    /// Returns the active mapping set, filtering out any deallocated entities.
    public func activeMappings() -> [(EntityID, Entity)] {
        cleanupDeadReferences()
        var pairs: [(EntityID, Entity)] = []
        pairs.reserveCapacity(idToEntity.count)
        for (id, weakEntity) in idToEntity {
            if let entity = weakEntity.reference {
                pairs.append((id, entity))
            }
        }
        return pairs.sorted { $0.0.rawValue < $1.0.rawValue }
    }

    public var activeCount: Int {
        cleanupDeadReferences()
        return idToEntity.values.reduce(into: 0) { count, weakEntity in
            if weakEntity.reference != nil {
                count += 1
            }
        }
    }

    /// Prunes any mappings whose entities have been deallocated. Callers can invoke this when
    /// iterating for diagnostics to avoid stale bookkeeping.
    public func cleanupDeadReferences() {
        var staleIDs: [EntityID] = []
        for (id, weakEntity) in idToEntity where weakEntity.reference == nil {
            staleIDs.append(id)
        }
        for id in staleIDs {
            idToEntity.removeValue(forKey: id)
        }

        var staleEntities: [ObjectIdentifier] = []
        for (objectID, id) in entityToID {
            if idToEntity[id]?.reference == nil {
                staleEntities.append(objectID)
            }
        }
        for objectID in staleEntities {
            entityToID.removeValue(forKey: objectID)
        }
    }
}
#endif
