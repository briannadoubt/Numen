import Foundation
import NumenCore

/// Context passed to entity tick callbacks.
public struct EntityTickContext: Sendable {
    public let entityID: EntityID
    public let tick: Tick
    public let deltaTime: Float

    public init(entityID: EntityID, tick: Tick, deltaTime: Float) {
        self.entityID = entityID
        self.tick = tick
        self.deltaTime = deltaTime
    }
}

/// Context passed to scene-level tick callbacks.
/// Provides access to simulation queries within tick logic.
public struct SceneTickContext: Sendable {
    public let tick: Tick
    public let deltaTime: Float
    public let entityCount: Int

    /// World query provider for spatial and entity queries.
    /// Will be nil until engine wiring is complete (10.2.1).
    private let worldQuery: WorldQueryProvider?

    public init(tick: Tick, deltaTime: Float, entityCount: Int, worldQuery: WorldQueryProvider? = nil) {
        self.tick = tick
        self.deltaTime = deltaTime
        self.entityCount = entityCount
        self.worldQuery = worldQuery
    }

    // MARK: - Simulation Queries

    /// Find all entities within a radius of a point.
    /// Returns empty array if world query is not available.
    public func entities(near position: SimVec3, radius: Float) -> [EntityQueryResult] {
        worldQuery?.entities(near: position, radius: radius) ?? []
    }

    /// Get a specific entity by ID.
    /// Returns nil if entity doesn't exist or world query is not available.
    public func entity(_ id: EntityID) -> EntityQueryResult? {
        worldQuery?.entity(id)
    }

    /// Cast a ray and return the first hit.
    /// Returns nil if no hit or world query is not available.
    public func raycast(from origin: SimVec3, direction: SimVec3, maxDistance: Float = 100) -> RaycastHit? {
        worldQuery?.raycast(from: origin, direction: direction, maxDistance: maxDistance)
    }

    /// Get all simulatable entities in the scene.
    /// Returns empty array if world query is not available.
    public var allEntities: [EntityQueryResult] {
        worldQuery?.allEntities ?? []
    }
}

// MARK: - World Query Types

/// Protocol for world query implementations.
/// Actual implementation will be provided by engine wiring in 10.2.1.
public protocol WorldQueryProvider: Sendable {
    func entities(near position: SimVec3, radius: Float) -> [EntityQueryResult]
    func entity(_ id: EntityID) -> EntityQueryResult?
    func raycast(from origin: SimVec3, direction: SimVec3, maxDistance: Float) -> RaycastHit?
    var allEntities: [EntityQueryResult] { get }
}

/// Result of an entity query, containing position and velocity info.
public struct EntityQueryResult: Sendable {
    public let id: EntityID
    public let position: SimVec3
    public let velocity: SimVec3

    public init(id: EntityID, position: SimVec3, velocity: SimVec3 = .zero) {
        self.id = id
        self.position = position
        self.velocity = velocity
    }

    /// Distance from this entity to a point.
    public func distance(to point: SimVec3) -> Float {
        position.subtracting(point).length
    }
}

/// Result of a raycast query.
public struct RaycastHit: Sendable {
    public let entityID: EntityID
    public let point: SimVec3
    public let normal: SimVec3
    public let distance: Float

    public init(entityID: EntityID, point: SimVec3, normal: SimVec3, distance: Float) {
        self.entityID = entityID
        self.point = point
        self.normal = normal
        self.distance = distance
    }
}

/// Registry for tick callbacks.
/// Stores callbacks separately from entity descriptors to maintain Sendable conformance.
public final class TickCallbackRegistry: @unchecked Sendable {
    public typealias EntityTickCallback = @Sendable (EntityTickContext) -> Void
    public typealias SceneTickCallback = @Sendable (SceneTickContext) -> Void

    private var entityCallbacks: [TickCallbackID: EntityTickCallback] = [:]
    private var sceneCallbacks: [SceneTickCallbackID: SceneTickCallback] = [:]
    private let lock = NSLock()

    public static let shared = TickCallbackRegistry()

    private init() {}

    // MARK: - Entity Callbacks

    public func register(_ callback: @escaping EntityTickCallback) -> TickCallbackID {
        lock.lock()
        defer { lock.unlock() }
        let id = generateTickCallbackID()
        entityCallbacks[id] = callback
        return id
    }

    public func entityCallback(for id: TickCallbackID) -> EntityTickCallback? {
        lock.lock()
        defer { lock.unlock() }
        return entityCallbacks[id]
    }

    public func removeEntityCallback(for id: TickCallbackID) {
        lock.lock()
        defer { lock.unlock() }
        entityCallbacks.removeValue(forKey: id)
    }

    // MARK: - Scene Callbacks

    public func registerSceneCallback(_ callback: @escaping SceneTickCallback) -> SceneTickCallbackID {
        lock.lock()
        defer { lock.unlock() }
        let id = generateSceneTickCallbackID()
        sceneCallbacks[id] = callback
        return id
    }

    public func sceneCallback(for id: SceneTickCallbackID) -> SceneTickCallback? {
        lock.lock()
        defer { lock.unlock() }
        return sceneCallbacks[id]
    }

    public func removeSceneCallback(for id: SceneTickCallbackID) {
        lock.lock()
        defer { lock.unlock() }
        sceneCallbacks.removeValue(forKey: id)
    }

    // MARK: - Execution

    /// Execute all entity tick callbacks for a given tick.
    public func executeEntityCallbacks(context: EntityTickContext, callbackID: TickCallbackID) {
        guard let callback = entityCallback(for: callbackID) else { return }
        callback(context)
    }

    /// Execute a scene tick callback.
    public func executeSceneCallback(context: SceneTickContext, callbackID: SceneTickCallbackID) {
        guard let callback = sceneCallback(for: callbackID) else { return }
        callback(context)
    }

    /// Clear all registered callbacks (useful for testing).
    public func clearAll() {
        lock.lock()
        defer { lock.unlock() }
        entityCallbacks.removeAll()
        sceneCallbacks.removeAll()
    }
}

/// Identifier for scene-level tick callbacks.
public struct SceneTickCallbackID: Sendable, Equatable, Hashable {
    public let rawValue: UInt64

    public init(rawValue: UInt64) {
        self.rawValue = rawValue
    }
}

/// Counter for generating unique scene tick callback IDs.
private let sceneTickCallbackIDCounter = SceneTickCallbackIDCounter()

private final class SceneTickCallbackIDCounter: @unchecked Sendable {
    private var _value: UInt64 = 1
    private let lock = NSLock()

    func next() -> SceneTickCallbackID {
        lock.lock()
        defer { lock.unlock() }
        let id = _value
        _value += 1
        return SceneTickCallbackID(rawValue: id)
    }
}

func generateSceneTickCallbackID() -> SceneTickCallbackID {
    sceneTickCallbackIDCounter.next()
}
