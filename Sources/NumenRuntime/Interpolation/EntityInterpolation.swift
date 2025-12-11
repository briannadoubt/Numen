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
        guard let entry = snapshot.entities.first(where: { $0.entity == id }) else {
            return nil
        }
        return EntityState(snapshotEntity: entry)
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
    /// Entity IDs that exist in `to` but not in `from` (just spawned).
    public var spawnedEntityIDs: Set<EntityID> {
        let fromIDs = Set(from.entities.map(\.entity))
        let toIDs = Set(to.entities.map(\.entity))
        return toIDs.subtracting(fromIDs)
    }

    /// Entity IDs that exist in `from` but not in `to` (despawning).
    public var despawnedEntityIDs: Set<EntityID> {
        let fromIDs = Set(from.entities.map(\.entity))
        let toIDs = Set(to.entities.map(\.entity))
        return fromIDs.subtracting(toIDs)
    }

    /// Entity IDs that exist in both snapshots.
    public var persistentEntityIDs: Set<EntityID> {
        let fromIDs = Set(from.entities.map(\.entity))
        let toIDs = Set(to.entities.map(\.entity))
        return fromIDs.intersection(toIDs)
    }
}
