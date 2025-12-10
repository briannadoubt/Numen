import Foundation
import NumenCore

// MARK: - Lifecycle Context Types

/// Context passed to entity lifecycle callbacks.
public struct EntityLifecycleContext: Sendable {
    /// The entity's unique identifier.
    public let entityID: EntityID
    /// Current simulation tick when the event occurred.
    public let tick: Tick
    /// The entity's current position.
    public let position: SimVec3
    /// Attribute query provider for reading entity attributes.
    private let attributeQuery: AttributeQueryProvider?

    public init(
        entityID: EntityID,
        tick: Tick,
        position: SimVec3,
        attributeQuery: AttributeQueryProvider? = nil
    ) {
        self.entityID = entityID
        self.tick = tick
        self.position = position
        self.attributeQuery = attributeQuery
    }

    // MARK: - Attribute Access

    /// Get the current value of an attribute.
    ///
    /// Example:
    /// ```swift
    /// .onCollision { context, info in
    ///     if let health = context.attribute(.health) {
    ///         print("Health: \(health)")
    ///     }
    /// }
    /// ```
    public func attribute(_ key: AttributeKey) -> Float? {
        attributeQuery?.attribute(key, for: entityID)
    }

    /// Get the full attribute value including min, max, and regen rate.
    public func attributeValue(_ key: AttributeKey) -> AttributeValueSnapshot? {
        attributeQuery?.attributeValue(key, for: entityID)
    }

    /// Request an attribute change for the next tick.
    /// Changes are queued and applied during the next simulation step.
    ///
    /// Example:
    /// ```swift
    /// .onCollision { context, info in
    ///     if let health = context.attribute(.health) {
    ///         context.setAttribute(.health, value: health - 10)
    ///     }
    /// }
    /// ```
    public func setAttribute(_ key: AttributeKey, value: Float) {
        attributeQuery?.requestAttributeChange(entityID: entityID, key: key, value: value)
    }

    /// Adjust an attribute by a delta value.
    /// Convenience method equivalent to `setAttribute(key, value: current + delta)`.
    public func adjustAttribute(_ key: AttributeKey, by delta: Float) {
        if let current = attribute(key) {
            setAttribute(key, value: current + delta)
        }
    }
}

/// Context passed to scene lifecycle callbacks.
public struct SceneLifecycleContext: Sendable {
    /// Current simulation tick.
    public let tick: Tick
    /// Total number of entities in the scene.
    public let entityCount: Int

    public init(tick: Tick, entityCount: Int) {
        self.tick = tick
        self.entityCount = entityCount
    }
}

// MARK: - Collision Types

/// Information about a collision between two entities.
public struct CollisionInfo: Sendable {
    /// ID of the other entity involved in the collision.
    public let otherEntityID: EntityID
    /// Approximate contact point in world space.
    public let contactPoint: SimVec3
    /// Collision normal (pointing away from other entity).
    public let normal: SimVec3
    /// Penetration depth.
    public let penetrationDepth: Float
    /// Tag of the other entity, if any.
    public let otherTag: String?

    public init(
        otherEntityID: EntityID,
        contactPoint: SimVec3,
        normal: SimVec3,
        penetrationDepth: Float,
        otherTag: String? = nil
    ) {
        self.otherEntityID = otherEntityID
        self.contactPoint = contactPoint
        self.normal = normal
        self.penetrationDepth = penetrationDepth
        self.otherTag = otherTag
    }
}

/// Trigger event types.
public enum TriggerEventType: Sendable, Equatable {
    case enter
    case exit
    case stay
}

/// Information about a trigger event.
public struct TriggerInfo: Sendable {
    /// Type of trigger event.
    public let eventType: TriggerEventType
    /// ID of the entity that entered/exited the trigger.
    public let otherEntityID: EntityID
    /// Tag of the other entity, if any.
    public let otherTag: String?

    public init(eventType: TriggerEventType, otherEntityID: EntityID, otherTag: String? = nil) {
        self.eventType = eventType
        self.otherEntityID = otherEntityID
        self.otherTag = otherTag
    }
}

/// Information about a grounded event (landing on a surface).
public struct GroundedInfo: Sendable {
    /// Normal of the surface landed on.
    public let groundNormal: SimVec3
    /// Entity ID of the surface (if standing on a dynamic entity).
    public let groundEntityID: EntityID?
    /// Tag of the ground entity, if any.
    public let groundTag: String?
    /// Impact velocity at the moment of landing.
    public let impactVelocity: SimVec3

    public init(
        groundNormal: SimVec3,
        groundEntityID: EntityID?,
        groundTag: String? = nil,
        impactVelocity: SimVec3
    ) {
        self.groundNormal = groundNormal
        self.groundEntityID = groundEntityID
        self.groundTag = groundTag
        self.impactVelocity = impactVelocity
    }
}

/// Information about an airborne event (leaving a surface).
public struct AirborneInfo: Sendable {
    /// Last ground normal before leaving the surface.
    public let lastGroundNormal: SimVec3
    /// Last ground entity before leaving (if applicable).
    public let lastGroundEntityID: EntityID?
    /// Tag of the last ground entity, if any.
    public let lastGroundTag: String?

    public init(
        lastGroundNormal: SimVec3,
        lastGroundEntityID: EntityID?,
        lastGroundTag: String? = nil
    ) {
        self.lastGroundNormal = lastGroundNormal
        self.lastGroundEntityID = lastGroundEntityID
        self.lastGroundTag = lastGroundTag
    }
}

// MARK: - Callback IDs

/// Unique identifier for lifecycle callbacks.
public struct LifecycleCallbackID: Sendable, Equatable, Hashable {
    public let rawValue: UInt64

    public init(rawValue: UInt64) {
        self.rawValue = rawValue
    }
}

// MARK: - Lifecycle Modifiers Storage

/// Collected lifecycle modifiers for an entity.
public struct LifecycleModifiers: Sendable, Equatable {
    /// Entity tag for lookup.
    public var tag: String?

    /// Whether this entity is a trigger volume (no physics response).
    public var isTrigger: Bool = false

    /// Callback when entity spawns.
    public var onSpawnCallbackID: LifecycleCallbackID?

    /// Callback when entity despawns.
    public var onDespawnCallbackID: LifecycleCallbackID?

    /// Callback on collision.
    public var onCollisionCallbackID: LifecycleCallbackID?

    /// Callback on trigger enter.
    public var onTriggerEnterCallbackID: LifecycleCallbackID?

    /// Callback on trigger exit.
    public var onTriggerExitCallbackID: LifecycleCallbackID?

    /// Callback when entity lands on a surface.
    public var onGroundedCallbackID: LifecycleCallbackID?

    /// Callback when entity leaves a surface.
    public var onAirborneCallbackID: LifecycleCallbackID?

    public init() {}
}

// MARK: - Scene Lifecycle Storage

/// Scene-level lifecycle callbacks.
public struct SceneLifecycleCallbacks: Sendable, Equatable {
    public var onStartCallbackID: LifecycleCallbackID?
    public var onStopCallbackID: LifecycleCallbackID?

    public init() {}
}

// MARK: - Lifecycle Callback Registry

/// Registry for lifecycle event callbacks.
public final class LifecycleCallbackRegistry: @unchecked Sendable {
    public typealias EntityCallback = @Sendable (EntityLifecycleContext) -> Void
    public typealias SceneCallback = @Sendable (SceneLifecycleContext) -> Void
    public typealias CollisionCallback = @Sendable (EntityLifecycleContext, CollisionInfo) -> Void
    public typealias TriggerCallback = @Sendable (EntityLifecycleContext, TriggerInfo) -> Void
    public typealias GroundedCallback = @Sendable (EntityLifecycleContext, GroundedInfo) -> Void
    public typealias AirborneCallback = @Sendable (EntityLifecycleContext, AirborneInfo) -> Void

    private var entityCallbacks: [LifecycleCallbackID: EntityCallback] = [:]
    private var sceneCallbacks: [LifecycleCallbackID: SceneCallback] = [:]
    private var collisionCallbacks: [LifecycleCallbackID: CollisionCallback] = [:]
    private var triggerCallbacks: [LifecycleCallbackID: TriggerCallback] = [:]
    private var groundedCallbacks: [LifecycleCallbackID: GroundedCallback] = [:]
    private var airborneCallbacks: [LifecycleCallbackID: AirborneCallback] = [:]
    private var nextID: UInt64 = 1
    private let lock = NSLock()

    public static let shared = LifecycleCallbackRegistry()

    private init() {}

    // MARK: - Registration

    public func registerEntityCallback(_ callback: @escaping EntityCallback) -> LifecycleCallbackID {
        lock.lock()
        defer { lock.unlock() }
        let id = LifecycleCallbackID(rawValue: nextID)
        nextID += 1
        entityCallbacks[id] = callback
        return id
    }

    public func registerSceneCallback(_ callback: @escaping SceneCallback) -> LifecycleCallbackID {
        lock.lock()
        defer { lock.unlock() }
        let id = LifecycleCallbackID(rawValue: nextID)
        nextID += 1
        sceneCallbacks[id] = callback
        return id
    }

    public func registerCollisionCallback(_ callback: @escaping CollisionCallback) -> LifecycleCallbackID {
        lock.lock()
        defer { lock.unlock() }
        let id = LifecycleCallbackID(rawValue: nextID)
        nextID += 1
        collisionCallbacks[id] = callback
        return id
    }

    public func registerTriggerCallback(_ callback: @escaping TriggerCallback) -> LifecycleCallbackID {
        lock.lock()
        defer { lock.unlock() }
        let id = LifecycleCallbackID(rawValue: nextID)
        nextID += 1
        triggerCallbacks[id] = callback
        return id
    }

    public func registerGroundedCallback(_ callback: @escaping GroundedCallback) -> LifecycleCallbackID {
        lock.lock()
        defer { lock.unlock() }
        let id = LifecycleCallbackID(rawValue: nextID)
        nextID += 1
        groundedCallbacks[id] = callback
        return id
    }

    public func registerAirborneCallback(_ callback: @escaping AirborneCallback) -> LifecycleCallbackID {
        lock.lock()
        defer { lock.unlock() }
        let id = LifecycleCallbackID(rawValue: nextID)
        nextID += 1
        airborneCallbacks[id] = callback
        return id
    }

    // MARK: - Execution

    public func executeEntityCallback(id: LifecycleCallbackID, context: EntityLifecycleContext) {
        lock.lock()
        let callback = entityCallbacks[id]
        lock.unlock()
        callback?(context)
    }

    public func executeSceneCallback(id: LifecycleCallbackID, context: SceneLifecycleContext) {
        lock.lock()
        let callback = sceneCallbacks[id]
        lock.unlock()
        callback?(context)
    }

    public func executeCollisionCallback(
        id: LifecycleCallbackID,
        context: EntityLifecycleContext,
        collision: CollisionInfo
    ) {
        lock.lock()
        let callback = collisionCallbacks[id]
        lock.unlock()
        callback?(context, collision)
    }

    public func executeTriggerCallback(
        id: LifecycleCallbackID,
        context: EntityLifecycleContext,
        trigger: TriggerInfo
    ) {
        lock.lock()
        let callback = triggerCallbacks[id]
        lock.unlock()
        callback?(context, trigger)
    }

    public func executeGroundedCallback(
        id: LifecycleCallbackID,
        context: EntityLifecycleContext,
        grounded: GroundedInfo
    ) {
        lock.lock()
        let callback = groundedCallbacks[id]
        lock.unlock()
        callback?(context, grounded)
    }

    public func executeAirborneCallback(
        id: LifecycleCallbackID,
        context: EntityLifecycleContext,
        airborne: AirborneInfo
    ) {
        lock.lock()
        let callback = airborneCallbacks[id]
        lock.unlock()
        callback?(context, airborne)
    }

    // MARK: - Cleanup

    public func clearAll() {
        lock.lock()
        defer { lock.unlock() }
        entityCallbacks.removeAll()
        sceneCallbacks.removeAll()
        collisionCallbacks.removeAll()
        triggerCallbacks.removeAll()
        groundedCallbacks.removeAll()
        airborneCallbacks.removeAll()
    }
}

// MARK: - Entity Modifier Extensions

extension EntityModifiable {
    // MARK: - Tagging

    /// Tag this entity for lookup by name.
    public func tag(_ name: String) -> Self {
        withDescriptor { descriptor in
            ensureLifecycleModifiers(&descriptor)
            descriptor.modifiers.lifecycle?.tag = name
        }
    }

    // MARK: - Lifecycle Events

    /// Called when this entity spawns into the scene.
    public func onSpawn(_ handler: @escaping @Sendable (EntityLifecycleContext) -> Void) -> Self {
        let callbackID = LifecycleCallbackRegistry.shared.registerEntityCallback(handler)
        return withDescriptor { descriptor in
            ensureLifecycleModifiers(&descriptor)
            descriptor.modifiers.lifecycle?.onSpawnCallbackID = callbackID
        }
    }

    /// Called when this entity is removed from the scene.
    public func onDespawn(_ handler: @escaping @Sendable (EntityLifecycleContext) -> Void) -> Self {
        let callbackID = LifecycleCallbackRegistry.shared.registerEntityCallback(handler)
        return withDescriptor { descriptor in
            ensureLifecycleModifiers(&descriptor)
            descriptor.modifiers.lifecycle?.onDespawnCallbackID = callbackID
        }
    }

    // MARK: - Collision Events

    /// Called when this entity collides with another entity.
    public func onCollision(
        _ handler: @escaping @Sendable (EntityLifecycleContext, CollisionInfo) -> Void
    ) -> Self {
        let callbackID = LifecycleCallbackRegistry.shared.registerCollisionCallback(handler)
        return withDescriptor { descriptor in
            ensureLifecycleModifiers(&descriptor)
            descriptor.modifiers.lifecycle?.onCollisionCallbackID = callbackID
        }
    }

    /// Mark this entity as a trigger volume (no physics response).
    public func trigger() -> Self {
        withDescriptor { descriptor in
            ensureLifecycleModifiers(&descriptor)
            descriptor.modifiers.lifecycle?.isTrigger = true
        }
    }

    /// Called when another entity enters this trigger volume.
    public func onTriggerEnter(
        _ handler: @escaping @Sendable (EntityLifecycleContext, TriggerInfo) -> Void
    ) -> Self {
        let callbackID = LifecycleCallbackRegistry.shared.registerTriggerCallback(handler)
        return withDescriptor { descriptor in
            ensureLifecycleModifiers(&descriptor)
            descriptor.modifiers.lifecycle?.isTrigger = true
            descriptor.modifiers.lifecycle?.onTriggerEnterCallbackID = callbackID
        }
    }

    /// Called when another entity exits this trigger volume.
    public func onTriggerExit(
        _ handler: @escaping @Sendable (EntityLifecycleContext, TriggerInfo) -> Void
    ) -> Self {
        let callbackID = LifecycleCallbackRegistry.shared.registerTriggerCallback(handler)
        return withDescriptor { descriptor in
            ensureLifecycleModifiers(&descriptor)
            descriptor.modifiers.lifecycle?.isTrigger = true
            descriptor.modifiers.lifecycle?.onTriggerExitCallbackID = callbackID
        }
    }

    // MARK: - Ground Events

    /// Called when this entity lands on a surface.
    public func onGrounded(
        _ handler: @escaping @Sendable (EntityLifecycleContext, GroundedInfo) -> Void
    ) -> Self {
        let callbackID = LifecycleCallbackRegistry.shared.registerGroundedCallback(handler)
        return withDescriptor { descriptor in
            ensureLifecycleModifiers(&descriptor)
            descriptor.modifiers.lifecycle?.onGroundedCallbackID = callbackID
        }
    }

    /// Called when this entity leaves a surface and becomes airborne.
    public func onAirborne(
        _ handler: @escaping @Sendable (EntityLifecycleContext, AirborneInfo) -> Void
    ) -> Self {
        let callbackID = LifecycleCallbackRegistry.shared.registerAirborneCallback(handler)
        return withDescriptor { descriptor in
            ensureLifecycleModifiers(&descriptor)
            descriptor.modifiers.lifecycle?.onAirborneCallbackID = callbackID
        }
    }
}

private func ensureLifecycleModifiers(_ descriptor: inout EntityDescriptor) {
    if descriptor.modifiers.lifecycle == nil {
        descriptor.modifiers.lifecycle = LifecycleModifiers()
    }
}

// MARK: - Scene Lifecycle Extensions

extension NumenScene {
    /// Called when the scene starts (after all entities are spawned).
    public func onStart(_ handler: @escaping @Sendable (SceneLifecycleContext) -> Void) -> Self {
        let callbackID = LifecycleCallbackRegistry.shared.registerSceneCallback(handler)
        var copy = self
        if copy.lifecycleCallbacks == nil {
            copy.lifecycleCallbacks = SceneLifecycleCallbacks()
        }
        copy.lifecycleCallbacks?.onStartCallbackID = callbackID
        return copy
    }

    /// Called when the scene stops.
    public func onStop(_ handler: @escaping @Sendable (SceneLifecycleContext) -> Void) -> Self {
        let callbackID = LifecycleCallbackRegistry.shared.registerSceneCallback(handler)
        var copy = self
        if copy.lifecycleCallbacks == nil {
            copy.lifecycleCallbacks = SceneLifecycleCallbacks()
        }
        copy.lifecycleCallbacks?.onStopCallbackID = callbackID
        return copy
    }
}

// MARK: - Entity Tag Registry

/// Registry for looking up entities by tag.
public final class EntityTagRegistry: @unchecked Sendable {
    private var tagToEntityID: [String: EntityID] = [:]
    private var entityIDToTag: [EntityID: String] = [:]
    private let lock = NSLock()

    public static let shared = EntityTagRegistry()

    private init() {}

    /// Register an entity with a tag.
    public func register(entityID: EntityID, tag: String) {
        lock.lock()
        defer { lock.unlock() }
        // Remove old tag if entity had one
        if let oldTag = entityIDToTag[entityID] {
            tagToEntityID.removeValue(forKey: oldTag)
        }
        tagToEntityID[tag] = entityID
        entityIDToTag[entityID] = tag
    }

    /// Unregister an entity.
    public func unregister(entityID: EntityID) {
        lock.lock()
        defer { lock.unlock() }
        if let tag = entityIDToTag.removeValue(forKey: entityID) {
            tagToEntityID.removeValue(forKey: tag)
        }
    }

    /// Find entity by tag.
    public func entityID(for tag: String) -> EntityID? {
        lock.lock()
        defer { lock.unlock() }
        return tagToEntityID[tag]
    }

    /// Get tag for entity.
    public func tag(for entityID: EntityID) -> String? {
        lock.lock()
        defer { lock.unlock() }
        return entityIDToTag[entityID]
    }

    /// Clear all registrations.
    public func clearAll() {
        lock.lock()
        defer { lock.unlock() }
        tagToEntityID.removeAll()
        entityIDToTag.removeAll()
    }
}

// MARK: - Dynamic Entity Spawning

/// Context for dynamic entity spawning operations.
public struct SpawnContext: Sendable {
    private let spawnHandler: @Sendable (EntityDescriptor) -> EntityID?
    private let despawnHandler: @Sendable (EntityID) -> Bool

    public init(
        spawnHandler: @escaping @Sendable (EntityDescriptor) -> EntityID?,
        despawnHandler: @escaping @Sendable (EntityID) -> Bool
    ) {
        self.spawnHandler = spawnHandler
        self.despawnHandler = despawnHandler
    }

    /// Spawn an entity from a descriptor.
    @discardableResult
    public func spawn(_ descriptor: EntityDescriptor) -> EntityID? {
        spawnHandler(descriptor)
    }

    /// Spawn an entity using a builder.
    @discardableResult
    public func spawn<T: NumenContent>(_ content: T) -> EntityID? {
        var collector = SceneCollector()
        content.collect(into: &collector)
        guard let descriptor = collector.entities.first else { return nil }
        return spawn(descriptor)
    }

    /// Despawn an entity by ID.
    @discardableResult
    public func despawn(_ entityID: EntityID) -> Bool {
        despawnHandler(entityID)
    }

    /// Despawn an entity by tag.
    @discardableResult
    public func despawn(tagged tag: String) -> Bool {
        guard let entityID = EntityTagRegistry.shared.entityID(for: tag) else { return false }
        return despawn(entityID)
    }
}
