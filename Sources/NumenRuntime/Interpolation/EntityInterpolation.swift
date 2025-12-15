import Foundation
import NumenCore
import NumenSimulation

// MARK: - InterpolationPair Entity Extensions

extension InterpolationPair {
    /// Interpolates all entities between the `from` and `to` snapshots.
    ///
    /// Handles spawn/despawn cases:
    /// - Entity in both: Interpolated using alpha
    /// - Entity only in `to`: Returns the `to` state (just spawned)
    /// - Entity only in `from`: Returns the `from` state (about to despawn)
    ///
    /// - Returns: Array of interpolated entity states
    public func interpolatedEntities() -> [EntityState] {
        let fromLookup = entityLookup(for: from)
        let toLookup = entityLookup(for: to)

        // Collect all entity IDs from both snapshots
        var allEntityIDs = Set(fromLookup.keys)
        allEntityIDs.formUnion(toLookup.keys)

        var results: [EntityState] = []
        results.reserveCapacity(allEntityIDs.count)

        for entityID in allEntityIDs.sorted(by: { $0.rawValue < $1.rawValue }) {
            if let interpolated = interpolate(
                from: fromLookup[entityID],
                to: toLookup[entityID],
                alpha: alpha
            ) {
                results.append(interpolated)
            }
        }

        return results
    }

    /// Interpolates a specific entity between the `from` and `to` snapshots.
    ///
    /// - Parameter id: The entity ID to interpolate
    /// - Returns: The interpolated entity state, or nil if the entity doesn't exist in either snapshot
    public func interpolate(entity id: EntityID) -> EntityState? {
        let fromEntity = findEntity(id: id, in: from)
        let toEntity = findEntity(id: id, in: to)
        return interpolate(from: fromEntity, to: toEntity, alpha: alpha)
    }

    /// Interpolates a specific entity, excluding locally-controlled entities.
    ///
    /// Use this when rendering to avoid interpolating the local player's entity,
    /// which should use client-side prediction instead.
    ///
    /// - Parameters:
    ///   - id: The entity ID to interpolate
    ///   - localPlayerID: The local player's ID (will return nil if entity is controlled by this player)
    /// - Returns: The interpolated entity state, or nil if entity doesn't exist or is locally controlled
    public func interpolate(entity id: EntityID, excludingLocalPlayer localPlayerID: PlayerID?) -> EntityState? {
        guard let result = interpolate(entity: id) else { return nil }

        // Skip if controlled by local player
        if let localPlayerID, result.controllingPlayer == localPlayerID {
            return nil
        }

        return result
    }

    /// Creates an interpolated WorldSnapshot from this pair.
    ///
    /// The resulting snapshot has:
    /// - Tick and timestamp from the `to` snapshot
    /// - All entities interpolated between `from` and `to`
    ///
    /// - Returns: A new WorldSnapshot with interpolated entity states
    public func interpolatedSnapshot() -> WorldSnapshot {
        let interpolatedEntities = self.interpolatedEntities()

        return WorldSnapshot(
            tick: to.tick,
            timestamp: interpolatedTimestamp(),
            version: max(from.version, to.version),
            entities: interpolatedEntities.map { entity in
                WorldSnapshot.EntityState(
                    entity: entity.id,
                    components: entity.makeSnapshotComponents()
                )
            }
        )
    }

    // MARK: - Private Helpers

    private func entityLookup(for snapshot: WorldSnapshot) -> [EntityID: EntityState] {
        var lookup: [EntityID: EntityState] = [:]
        lookup.reserveCapacity(snapshot.entities.count)
        for entry in snapshot.entities {
            let state = EntityState(snapshotEntity: entry)
            lookup[entry.entity] = state
        }
        return lookup
    }

    private func findEntity(id: EntityID, in snapshot: WorldSnapshot) -> EntityState? {
        // Binary search since entities are sorted by ID
        var low = 0
        var high = snapshot.entities.count
        while low < high {
            let mid = (low + high) / 2
            let midID = snapshot.entities[mid].entity
            if midID < id {
                low = mid + 1
            } else if midID > id {
                high = mid
            } else {
                return EntityState(snapshotEntity: snapshot.entities[mid])
            }
        }
        return nil
    }

    private func interpolate(from: EntityState?, to: EntityState?, alpha: Float) -> EntityState? {
        switch (from, to) {
        case let (.some(fromState), .some(toState)):
            // Both exist: interpolate
            return fromState.interpolated(to: toState, t: alpha)

        case let (.none, .some(toState)):
            // Just spawned: snap to spawn position
            return toState

        case let (.some(fromState), .none):
            // About to despawn: show at last known position
            return fromState

        case (.none, .none):
            // Doesn't exist in either
            return nil
        }
    }

    private func interpolatedTimestamp() -> SimTime {
        guard from.tick != to.tick else { return to.timestamp }

        let fromNanos = Double(from.timestamp.rawValue)
        let toNanos = Double(to.timestamp.rawValue)
        let interpolated = fromNanos + (toNanos - fromNanos) * Double(alpha)

        if interpolated.isFinite && interpolated >= 0 {
            return SimTime(rawValue: UInt64(interpolated.rounded()))
        }
        return to.timestamp
    }
}

// MARK: - Spawn/Despawn Detection

extension InterpolationPair {
    /// Cached entity ID sets to avoid redundant allocations.
    /// Call this once when you need multiple spawn/despawn/persistent checks.
    public func computeEntitySets() -> EntitySetDiff {
        EntitySetDiff(from: from, to: to)
    }

    /// Entity IDs that exist in `to` but not in `from` (just spawned).
    /// Note: If calling multiple spawn/despawn properties, use `computeEntitySets()` instead.
    public var spawnedEntityIDs: Set<EntityID> {
        computeEntitySets().spawned
    }

    /// Entity IDs that exist in `from` but not in `to` (despawning).
    /// Note: If calling multiple spawn/despawn properties, use `computeEntitySets()` instead.
    public var despawnedEntityIDs: Set<EntityID> {
        computeEntitySets().despawned
    }

    /// Entity IDs that exist in both snapshots.
    /// Note: If calling multiple spawn/despawn properties, use `computeEntitySets()` instead.
    public var persistentEntityIDs: Set<EntityID> {
        computeEntitySets().persistent
    }
}

/// Pre-computed entity set differences between two snapshots.
/// Use this when you need spawned, despawned, and persistent entity IDs together.
public struct EntitySetDiff: Sendable {
    /// Entity IDs that exist in `to` but not in `from` (just spawned).
    public let spawned: Set<EntityID>
    /// Entity IDs that exist in `from` but not in `to` (despawning).
    public let despawned: Set<EntityID>
    /// Entity IDs that exist in both snapshots.
    public let persistent: Set<EntityID>

    /// Creates entity set differences by computing Sets once.
    public init(from: WorldSnapshot, to: WorldSnapshot) {
        // Build Sets once - O(n) each
        var fromIDs = Set<EntityID>()
        fromIDs.reserveCapacity(from.entities.count)
        for entity in from.entities {
            fromIDs.insert(entity.entity)
        }

        var toIDs = Set<EntityID>()
        toIDs.reserveCapacity(to.entities.count)
        for entity in to.entities {
            toIDs.insert(entity.entity)
        }

        // Compute differences - O(n) each
        self.spawned = toIDs.subtracting(fromIDs)
        self.despawned = fromIDs.subtracting(toIDs)
        self.persistent = fromIDs.intersection(toIDs)
    }
}
