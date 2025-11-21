import NumenCore

struct EntityLifecycleChanges {
    var upserts: [WorldSnapshot.EntityState] = []
    var despawned: [EntityID] = []
}

struct EntityLifecycleTracker {
    private var lastSeenTick: [EntityID: Tick] = [:]
    private var missingSinceTick: [EntityID: Tick] = [:]

    mutating func reconcile(
        snapshot: WorldSnapshot,
        explicitRemovals: Set<EntityID>,
        graceTicks: UInt16
    ) -> EntityLifecycleChanges {
        var changes = EntityLifecycleChanges()
        let filteredStates = snapshot.entities.filter { explicitRemovals.contains($0.entity) == false }
        let activeIDs = Set(filteredStates.map { $0.entity })

        for id in explicitRemovals {
            lastSeenTick.removeValue(forKey: id)
            missingSinceTick.removeValue(forKey: id)
            changes.despawned.append(id)
        }

        for id in Array(lastSeenTick.keys) where activeIDs.contains(id) == false {
            if explicitRemovals.contains(id) {
                continue
            }
            if missingSinceTick[id] == nil {
                missingSinceTick[id] = snapshot.tick
            }
        }

        let grace = Tick.RawValue(graceTicks)
        var expiredIDs: [EntityID] = []
        for (id, missingTick) in missingSinceTick {
            if snapshot.tick.rawValue >= missingTick.rawValue + grace {
                expiredIDs.append(id)
            }
        }

        for id in expiredIDs {
            missingSinceTick.removeValue(forKey: id)
            lastSeenTick.removeValue(forKey: id)
            changes.despawned.append(id)
        }

        for state in filteredStates {
            lastSeenTick[state.entity] = snapshot.tick
            missingSinceTick.removeValue(forKey: state.entity)
        }

        changes.upserts = filteredStates
        return changes
    }

    mutating func reset() {
        lastSeenTick.removeAll()
        missingSinceTick.removeAll()
    }
}
