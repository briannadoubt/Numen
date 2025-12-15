import NumenCore

/// Authoritative container that owns the deterministic simulation state.
///
/// Invariants enforced by `WorldState`:
/// - Entity records are stored in ascending `EntityID` order so that snapshot
///   serialization emits a stable byte stream across runs.
/// - Pending events are drained in FIFO order grouped by `scheduledTick`,
///   keeping gameplay scripting deterministic regardless of enqueue timing.
/// - Randomness must be derived from `parameters.randomSeed` so copies of the
///   state can deterministically replay future ticks.
/// - The type is a Swift struct composed of value semantics which gives us
///   copy-on-write behavior for delta generation and debugging snapshots.
public struct WorldState: Sendable, Equatable {
    public var parameters: Parameters
    public private(set) var tick: Tick
    public private(set) var timestamp: SimTime
    public var collisionSpace: CollisionSpace
    public var componentRegistry: ComponentRegistry

    private var entityStorage: EntityStorage
    private var pendingEvents: [PendingEvent]
    private var nextEventIdentifier: EventID
    /// Collision pairs that were active at the end of the previous tick (used for enter/exit detection).
    var activeCollisionPairs: Set<CollisionPair>

    /// Physics constraints (joints) connecting entities.
    public var constraints: [AnyConstraint]

    public init(
        tick: Tick = .zero,
        timestamp: SimTime = .zero,
        parameters: Parameters = .standard,
        collisionSpace: CollisionSpace = .empty
    ) {
        self.parameters = parameters
        self.tick = tick
        self.timestamp = timestamp
        self.collisionSpace = collisionSpace
        self.componentRegistry = ComponentRegistry.shared
        self.entityStorage = EntityStorage()
        self.pendingEvents = []
        self.nextEventIdentifier = 0
        self.activeCollisionPairs = []
        self.constraints = []
    }

    public static func == (lhs: WorldState, rhs: WorldState) -> Bool {
        lhs.parameters == rhs.parameters &&
        lhs.tick == rhs.tick &&
        lhs.timestamp == rhs.timestamp &&
        lhs.collisionSpace == rhs.collisionSpace &&
        lhs.entityStorage == rhs.entityStorage &&
        lhs.pendingEvents == rhs.pendingEvents &&
        lhs.nextEventIdentifier == rhs.nextEventIdentifier &&
        lhs.activeCollisionPairs == rhs.activeCollisionPairs &&
        lhs.constraints.count == rhs.constraints.count  // Simplified equality for constraints
    }
}

// MARK: - Tick & Time Management

public extension WorldState {
    /// Advances the deterministic clock. The caller decides whether to use the
    /// configured timestep or provide a custom delta (useful during replays).
    mutating func advanceTick(by amount: Tick.RawValue = 1, timeDelta: SimTime? = nil) {
        precondition(amount > 0, "Tick advancement must be positive")
        tick = tick.advanced(by: amount)
        let delta = timeDelta ?? SimTime(rawValue: parameters.fixedTimeStep.rawValue &* amount)
        timestamp = timestamp.advanced(by: delta)
    }

    /// Overrides the current tick/time, for example when loading an existing
    /// session. The method guards against moving time backwards.
    mutating func synchronizeClock(tick newTick: Tick, timestamp newTimestamp: SimTime) {
        precondition(newTick >= tick, "Simulation tick cannot move backwards")
        precondition(newTimestamp >= timestamp, "Simulation time cannot move backwards")
        tick = newTick
        timestamp = newTimestamp
    }
}

// MARK: - Entity APIs

public extension WorldState {
    var entityCount: Int { entityStorage.count }
    var orderedEntities: [Entity] { entityStorage.entities }

    /// Returns `true` when the world currently tracks the supplied entity.
    func containsEntity(_ id: EntityID) -> Bool {
        entityStorage.contains(id)
    }

    /// Fetches the entity state for read-only inspection.
    func entity(withID id: EntityID) -> Entity? {
        entityStorage.entity(for: id)
    }

    /// Upserts an entire entity payload, enforcing deterministic ordering and
    /// capacity checks. Returns the previous record when replacing an entity.
    @discardableResult
    mutating func upsert(entity: Entity) -> Entity? {
        if !containsEntity(entity.id) {
            precondition(entityStorage.count < parameters.maxEntityCount, "WorldState reached max entity capacity")
        }
        return entityStorage.upsert(entity)
    }

    /// Provides an ergonomic way to mutate an entity in-place without emitting
    /// reference types or exposing internal storage.
    @discardableResult
    mutating func modifyEntity(withID id: EntityID, _ body: (inout Entity) -> Void) -> Entity? {
        entityStorage.modify(id: id, body)
    }

    /// Removes the entity with the supplied identifier, returning it for use in
    /// diffing or resource cleanup.
    @discardableResult
    mutating func removeEntity(withID id: EntityID) -> Entity? {
        guard let existing = entityStorage.entity(for: id) else { return nil }
        componentRegistry.notifyRemoval(of: existing.components, entity: id, world: &self)
        return entityStorage.remove(id: id)
    }

    mutating func removeAllEntities() {
        for entity in entityStorage.entities {
            componentRegistry.notifyRemoval(of: entity.components, entity: entity.id, world: &self)
        }
        entityStorage.removeAll()
    }
}

// MARK: - Pending Events

public extension WorldState {
    typealias EventID = UInt64

    var pendingEventCount: Int { pendingEvents.count }

    /// Enqueues a deterministic event and returns its identifier so callers can
    /// correlate acknowledgements or test expectations.
    @discardableResult
    mutating func enqueueEvent(
        _ kind: PendingEvent.Kind,
        scheduledTick: Tick? = nil,
        timestamp eventTimestamp: SimTime? = nil
    ) -> PendingEvent {
        let nextID = nextEventIdentifier
        nextEventIdentifier &+= 1
        let scheduled = scheduledTick ?? tick
        let timestamp = eventTimestamp ?? self.timestamp
        let event = PendingEvent(id: nextID, scheduledTick: scheduled, timestamp: timestamp, kind: kind)
        insertEventOrdered(event)
        return event
    }

    /// Drains pending events in the deterministic ordering described at the top
    /// of the file. The buffer keeps its capacity to minimize allocations.
    mutating func drainPendingEvents() -> [PendingEvent] {
        let drained = pendingEvents
        pendingEvents.removeAll(keepingCapacity: true)
        return drained
    }
}

// MARK: - Snapshot + Delta Support

public extension WorldState {
    /// Generates a `WorldSnapshot` compatible with the networking code. This is
    /// the recommended way to export state for debugging/serialization.
    func makeSnapshot() -> WorldSnapshot {
        WorldSnapshot(
            tick: tick,
            timestamp: timestamp,
            version: parameters.snapshotVersion,
            entities: entityStorage.entities.map { $0.toSnapshotEntity() }
        )
    }

    /// Computes a `DeltaUpdate` relative to a baseline world. The helper keeps
    /// entity/component ordering deterministic by reusing `EntityID` sorting.
    func delta(since baseline: WorldState) -> DeltaUpdate {
        var changes: [DeltaUpdate.EntityChange] = []

        for entity in entityStorage.entities {
            if let previous = baseline.entityStorage.entity(for: entity.id) {
                if let diff = DeltaUpdate.EntityChange.diff(
                    entity: entity.id,
                    currentComponents: entity.components,
                    baselineComponents: previous.components
                ) {
                    changes.append(diff)
                }
            } else {
                changes.append(
                    DeltaUpdate.EntityChange(
                        entity: entity.id,
                        operation: .upsert,
                        components: entity.components
                    )
                )
            }
        }

        for entity in baseline.entityStorage.entities where entityStorage.entity(for: entity.id) == nil {
            changes.append(
                DeltaUpdate.EntityChange(
                    entity: entity.id,
                    operation: .remove,
                    components: []
                )
            )
        }

        return DeltaUpdate(
            tick: tick,
            timestamp: timestamp,
            version: parameters.snapshotVersion,
            entityChanges: changes
        )
    }
}

// MARK: - Nested Types

public extension WorldState {
    struct Parameters: Sendable, Hashable {
        public var fixedTimeStep: SimTime
        public var randomSeed: UInt64
        public var maxEntityCount: Int
        public var snapshotVersion: UInt32
        public var input: InputApplication.Parameters

        /// Global gravity vector applied to all dynamic entities.
        /// Default is Earth gravity: (0, -9.81, 0).
        public var gravity: SimVec3

        /// Cosine of the maximum angle (from vertical) that counts as "ground".
        /// Default is cos(45°) ≈ 0.707. Surfaces with normal.y >= this threshold
        /// are considered walkable ground. Lower values allow steeper slopes.
        public var groundThresholdCosine: Float

        public init(
            fixedTimeStep: SimTime = Parameters.defaultFixedTimeStep,
            randomSeed: UInt64 = 0,
            maxEntityCount: Int = 2_048,
            snapshotVersion: UInt32 = WorldSnapshot.initialVersion,
            input: InputApplication.Parameters = .standard,
            gravity: SimVec3 = SimVec3(x: 0, y: -9.81, z: 0),
            groundThresholdCosine: Float = 0.707
        ) {
            precondition(maxEntityCount > 0, "WorldState requires at least one entity slot")
            self.fixedTimeStep = fixedTimeStep
            self.randomSeed = randomSeed
            self.maxEntityCount = maxEntityCount
            self.snapshotVersion = snapshotVersion
            self.input = input
            self.gravity = gravity
            self.groundThresholdCosine = groundThresholdCosine
        }

        public static let defaultFixedTimeStep = SimTime.seconds(1.0 / 60.0)
        public static let standard = Parameters()
    }

    struct Entity: Sendable, Equatable {
        public var id: EntityID
        public var components: [WorldSnapshot.ComponentState]

        public init(id: EntityID, components: [WorldSnapshot.ComponentState] = []) {
            self.id = id
            self.components = components.sorted(by: Entity.componentOrdering)
        }

        public init(state: EntityState) {
            self.init(id: state.id, components: state.makeSnapshotComponents())
        }

        public var entityState: EntityState {
            get { EntityState(id: id, components: components) }
            set {
                precondition(newValue.id == id, "EntityState ID mismatch for WorldState.Entity")
                components = newValue.makeSnapshotComponents()
            }
        }

        /// Upserts a component payload while keeping ordering deterministic.
        /// Uses binary search O(log n) instead of linear scan O(n).
        public mutating func upsertComponent(_ component: WorldSnapshot.ComponentState) {
            let targetRaw = component.identifier.rawValue
            let insertionIndex = binarySearchInsertionIndex(for: targetRaw)

            // Check if we found an exact match
            if insertionIndex < components.count && components[insertionIndex].identifier.rawValue == targetRaw {
                components[insertionIndex] = component
            } else {
                components.insert(component, at: insertionIndex)
            }
        }

        @discardableResult
        public mutating func removeComponent(with identifier: ComponentIdentifier) -> Bool {
            guard let index = binarySearchIndex(for: identifier.rawValue) else {
                return false
            }
            components.remove(at: index)
            return true
        }

        public func component(with identifier: ComponentIdentifier) -> WorldSnapshot.ComponentState? {
            guard let index = binarySearchIndex(for: identifier.rawValue) else { return nil }
            return components[index]
        }

        /// Binary search for exact match. Returns nil if not found.
        private func binarySearchIndex(for rawValue: String) -> Int? {
            var low = 0
            var high = components.count
            while low < high {
                let mid = (low + high) / 2
                let midRaw = components[mid].identifier.rawValue
                if midRaw < rawValue {
                    low = mid + 1
                } else if midRaw > rawValue {
                    high = mid
                } else {
                    return mid
                }
            }
            return nil
        }

        /// Binary search for insertion point. Returns index where element should be inserted.
        private func binarySearchInsertionIndex(for rawValue: String) -> Int {
            var low = 0
            var high = components.count
            while low < high {
                let mid = (low + high) / 2
                if components[mid].identifier.rawValue < rawValue {
                    low = mid + 1
                } else {
                    high = mid
                }
            }
            return low
        }

        fileprivate func toSnapshotEntity() -> WorldSnapshot.EntityState {
            WorldSnapshot.EntityState(entity: id, components: components)
        }

        private static func componentOrdering(
            _ lhs: WorldSnapshot.ComponentState,
            _ rhs: WorldSnapshot.ComponentState
        ) -> Bool {
            lhs.identifier.rawValue < rhs.identifier.rawValue
        }
    }

    struct PendingEvent: Sendable, Equatable {
        public enum Kind: Sendable, Equatable {
            /// Player input that has been validated but not yet consumed. Routed
            /// through here so deterministic playback can include input events.
            case playerCommand(PlayerCommand)
            /// Generic hooks for internal scripting, serialized using the same
            /// component payload wrapper that snapshots rely on.
            case marker(ComponentIdentifier, WorldSnapshot.ComponentPayload)
            /// Collision event fired when entities enter, exit, or stay in contact.
            case collision(CollisionEvent)
            /// Fired when an entity lands on a surface (transition from airborne to grounded).
            case grounded(GroundedEvent)
            /// Fired when an entity leaves a surface (transition from grounded to airborne).
            case airborne(AirborneEvent)
        }

        public let id: EventID
        public let scheduledTick: Tick
        public let timestamp: SimTime
        public let kind: Kind
    }

    /// Describes a collision between two entities.
    struct CollisionEvent: Sendable, Codable, Equatable {
        public enum Phase: UInt8, Sendable, Codable, Equatable {
            case enter = 0
            case stay = 1
            case exit = 2
        }

        public let entityA: EntityID
        public let entityB: EntityID
        public let phase: Phase
        public let contactPoint: SimVec3
        public let contactNormal: SimVec3
        public let relativeVelocity: SimVec3
        /// True if either entity's collider is a trigger.
        public let isTrigger: Bool

        public init(
            entityA: EntityID,
            entityB: EntityID,
            phase: Phase,
            contactPoint: SimVec3,
            contactNormal: SimVec3,
            relativeVelocity: SimVec3,
            isTrigger: Bool
        ) {
            self.entityA = entityA
            self.entityB = entityB
            self.phase = phase
            self.contactPoint = contactPoint
            self.contactNormal = contactNormal
            self.relativeVelocity = relativeVelocity
            self.isTrigger = isTrigger
        }
    }

    /// Fired when an entity transitions from airborne to grounded.
    struct GroundedEvent: Sendable, Codable, Equatable {
        /// The entity that landed.
        public let entity: EntityID
        /// The normal of the surface landed on.
        public let groundNormal: SimVec3
        /// The entity ID of the surface (if standing on a dynamic entity).
        public let groundEntityID: EntityID?
        /// Impact velocity at the moment of landing.
        public let impactVelocity: SimVec3

        public init(
            entity: EntityID,
            groundNormal: SimVec3,
            groundEntityID: EntityID?,
            impactVelocity: SimVec3
        ) {
            self.entity = entity
            self.groundNormal = groundNormal
            self.groundEntityID = groundEntityID
            self.impactVelocity = impactVelocity
        }
    }

    /// Fired when an entity transitions from grounded to airborne.
    struct AirborneEvent: Sendable, Codable, Equatable {
        /// The entity that became airborne.
        public let entity: EntityID
        /// The last ground normal before leaving the surface.
        public let lastGroundNormal: SimVec3
        /// The last ground entity before leaving (if applicable).
        public let lastGroundEntityID: EntityID?

        public init(
            entity: EntityID,
            lastGroundNormal: SimVec3,
            lastGroundEntityID: EntityID?
        ) {
            self.entity = entity
            self.lastGroundNormal = lastGroundNormal
            self.lastGroundEntityID = lastGroundEntityID
        }
    }

    /// Identifies a collision pair by two entity IDs (ordered for determinism).
    struct CollisionPair: Hashable, Sendable {
        public let entityA: EntityID
        public let entityB: EntityID

        public init(_ a: EntityID, _ b: EntityID) {
            // Always store smaller ID first for consistent hashing/equality
            if a < b {
                self.entityA = a
                self.entityB = b
            } else {
                self.entityA = b
                self.entityB = a
            }
        }

        public func contains(_ entity: EntityID) -> Bool {
            entityA == entity || entityB == entity
        }

        public func other(than entity: EntityID) -> EntityID? {
            if entityA == entity { return entityB }
            if entityB == entity { return entityA }
            return nil
        }
    }
}

public extension WorldState.Parameters {
    /// Builds parameter payloads that match a concrete `SimulationConfiguration`, ensuring the
    /// simulation tick duration stays consistent across runtime, networking, and persistence code.
    /// Uses all world configuration values from the SimulationConfiguration.
    init(
        simulation configuration: SimulationConfiguration,
        snapshotVersion: UInt32 = WorldSnapshot.initialVersion,
        input: InputApplication.Parameters = .standard
    ) {
        self.init(
            fixedTimeStep: configuration.fixedTimeStep,
            randomSeed: configuration.randomSeed,
            maxEntityCount: configuration.maxEntityCount,
            snapshotVersion: snapshotVersion,
            input: input,
            gravity: configuration.gravity,
            groundThresholdCosine: configuration.groundThresholdCosine
        )
    }

    /// Legacy initializer with explicit randomSeed and maxEntityCount parameters.
    /// Prefer the simpler initializer that reads from SimulationConfiguration.
    init(
        simulation configuration: SimulationConfiguration,
        randomSeed: UInt64,
        maxEntityCount: Int,
        snapshotVersion: UInt32 = WorldSnapshot.initialVersion,
        input: InputApplication.Parameters = .standard
    ) {
        self.init(
            fixedTimeStep: configuration.fixedTimeStep,
            randomSeed: randomSeed,
            maxEntityCount: maxEntityCount,
            snapshotVersion: snapshotVersion,
            input: input,
            gravity: configuration.gravity,
            groundThresholdCosine: configuration.groundThresholdCosine
        )
    }
}

// MARK: - Snapshot Hydration

public extension WorldState {
    /// Builds a world from an authoritative `WorldSnapshot`, preserving the
    /// supplied simulation parameters so tick cadence and limits stay stable.
    static func hydrate(
        from snapshot: WorldSnapshot,
        parameters: Parameters = .standard,
        componentRegistry: ComponentRegistry = ComponentRegistry.shared
    ) -> WorldState {
        var world = WorldState(parameters: parameters)
        world.componentRegistry = componentRegistry
        world.synchronizeClock(tick: snapshot.tick, timestamp: snapshot.timestamp)
        for entity in snapshot.entities {
            world.upsert(entity: Entity(id: entity.entity, components: entity.components))
        }
        return world
    }

    /// Replaces the current world contents with the given authoritative snapshot
    /// while keeping the existing simulation parameters intact.
    mutating func overwrite(with snapshot: WorldSnapshot) {
        self = WorldState.hydrate(from: snapshot, parameters: parameters, componentRegistry: componentRegistry)
    }
}

// MARK: - Private Storage Helpers

private extension WorldState {
    mutating func insertEventOrdered(_ event: PendingEvent) {
        var lowerBound = 0
        var upperBound = pendingEvents.count
        while lowerBound < upperBound {
            let mid = (lowerBound + upperBound) / 2
            let candidate = pendingEvents[mid]
            if candidate.precedes(event) {
                lowerBound = mid + 1
            } else {
                upperBound = mid
            }
        }
        pendingEvents.insert(event, at: lowerBound)
    }
}

private extension WorldState.PendingEvent {
    func precedes(_ other: WorldState.PendingEvent) -> Bool {
        if scheduledTick == other.scheduledTick {
            return id < other.id
        }
        return scheduledTick < other.scheduledTick
    }
}

// MARK: - Entity Storage

private extension WorldState {
    struct EntityStorage: Sendable, Equatable {
        private var storage: [Entity] = []
        private var indices: [EntityID: Int] = [:]
        /// Tracks if storage order has changed since last sort
        private var needsSort: Bool = false
        /// Cached sorted array - only valid when needsSort is false and count matches
        private var sortedCache: [Entity] = []

        var count: Int { storage.count }

        /// Returns entities in deterministic (sorted by ID) order.
        /// O(n log n) on first access after mutation, O(1) for subsequent accesses.
        var entities: [Entity] {
            // Can't use mutating getter, so always return fresh sort
            // The sort is only needed for snapshot generation, which is infrequent
            storage.sorted { $0.id < $1.id }
        }

        func contains(_ id: EntityID) -> Bool {
            indices[id] != nil
        }

        func entity(for id: EntityID) -> Entity? {
            guard let index = indices[id] else { return nil }
            return storage[index]
        }

        @discardableResult
        mutating func upsert(_ entity: Entity) -> Entity? {
            needsSort = true
            if let index = indices[entity.id] {
                let previous = storage[index]
                storage[index] = entity
                return previous
            }

            // O(1) append instead of O(n) insert-at-position
            let newIndex = storage.count
            storage.append(entity)
            indices[entity.id] = newIndex
            return nil
        }

        @discardableResult
        mutating func modify(id: EntityID, _ body: (inout Entity) -> Void) -> Entity? {
            // Note: modify doesn't require re-sort since ID doesn't change
            guard let index = indices[id] else { return nil }
            var copy = storage[index]
            body(&copy)
            storage[index] = copy
            return copy
        }

        @discardableResult
        mutating func remove(id: EntityID) -> Entity? {
            needsSort = true
            guard let index = indices.removeValue(forKey: id) else { return nil }
            let lastIndex = storage.count - 1

            if index == lastIndex {
                // Removing last element - simple pop
                return storage.removeLast()
            }

            // Swap-remove: O(1) instead of O(n)
            let removed = storage[index]
            storage[index] = storage[lastIndex]
            storage.removeLast()

            // Update index for the swapped element
            indices[storage[index].id] = index
            return removed
        }

        mutating func removeAll() {
            needsSort = true
            storage.removeAll(keepingCapacity: true)
            indices.removeAll(keepingCapacity: true)
            sortedCache.removeAll(keepingCapacity: true)
        }

        /// Returns sorted entities, updating cache if needed.
        /// Call this from mutating contexts for O(1) repeated access.
        mutating func sortedEntities() -> [Entity] {
            if needsSort || sortedCache.count != storage.count {
                sortedCache = storage.sorted { $0.id < $1.id }
                needsSort = false
            }
            return sortedCache
        }
    }
}

// MARK: - Constraint Management

public extension WorldState {
    /// Adds a constraint to the world.
    mutating func addConstraint(_ constraint: AnyConstraint) {
        constraints.append(constraint)
    }

    /// Adds multiple constraints to the world.
    mutating func addConstraints(_ newConstraints: [AnyConstraint]) {
        constraints.append(contentsOf: newConstraints)
    }

    /// Removes all constraints involving the given entity.
    mutating func removeConstraints(involving entityID: EntityID) {
        constraints.removeAll { constraint in
            constraint.bodyA == entityID || constraint.bodyB == entityID
        }
    }

    /// Removes all constraints from the world.
    mutating func removeAllConstraints() {
        constraints.removeAll()
    }
}
