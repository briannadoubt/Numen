import Foundation
import NumenCore

// MARK: - Network Authority

/// Describes who has authority over an entity's state in networked games.
public enum NetworkAuthority: Sendable, Equatable {
    /// Server/host is authoritative - state comes from server snapshots.
    case server
    /// Specific player owns and is authoritative for this entity.
    case player(PlayerID)
    /// Any client can modify this entity (collaborative objects).
    case shared
}

// MARK: - Prediction Mode

/// How an entity handles client-side prediction and interpolation.
public enum PredictionMode: Sendable, Equatable {
    /// No prediction - entity follows authoritative snapshots directly.
    case none
    /// Client predicts locally controlled entity, reconciles on server correction.
    case predicted
    /// Entity position is interpolated between snapshots for smooth rendering.
    case interpolated(delayTicks: UInt16)
}

// MARK: - Sync Configuration

/// Controls how frequently and reliably an entity's state is synchronized.
public struct SyncConfiguration: Sendable, Equatable {
    /// How often the entity syncs (every N ticks). 1 = every tick.
    public var syncRate: UInt16

    /// Distance-based sync culling. Entities farther than this may sync less frequently.
    public var relevanceDistance: Float?

    /// Whether updates require reliable delivery (TCP-like) or can use best-effort (UDP-like).
    public var isReliable: Bool

    /// Bandwidth priority (0-255). Higher priority entities sync first when bandwidth limited.
    public var priority: UInt8

    public init(
        syncRate: UInt16 = 1,
        relevanceDistance: Float? = nil,
        isReliable: Bool = false,
        priority: UInt8 = 128
    ) {
        self.syncRate = max(1, syncRate)
        self.relevanceDistance = relevanceDistance
        self.isReliable = isReliable
        self.priority = priority
    }

    public static let `default` = SyncConfiguration()
}

// MARK: - Network Modifiers Storage

/// Collected network modifiers for an entity.
public struct NetworkModifiers: Sendable, Equatable {
    /// Whether this entity participates in network synchronization.
    public var isNetworked: Bool = false

    /// Who has authority over this entity's state.
    public var authority: NetworkAuthority = .server

    /// How the entity handles prediction/interpolation.
    public var predictionMode: PredictionMode = .none

    /// Sync frequency and reliability settings.
    public var syncConfig: SyncConfiguration = .default

    public init() {}
}

// MARK: - Network Event Callbacks

/// Callback ID for network events.
public struct NetworkCallbackID: Sendable, Equatable, Hashable {
    public let rawValue: UInt64

    public init(rawValue: UInt64) {
        self.rawValue = rawValue
    }
}

/// Context for network event callbacks.
public struct NetworkEventContext: Sendable {
    public let tick: Tick
    public let deltaTime: Float

    public init(tick: Tick, deltaTime: Float) {
        self.tick = tick
        self.deltaTime = deltaTime
    }
}

// MARK: - Entity Modifier Extensions

extension EntityModifiable {
    /// Mark this entity for network synchronization.
    /// Networked entities have their state included in snapshots/deltas sent to clients.
    public func networked() -> Self {
        withDescriptor { descriptor in
            ensureNetworkModifiers(&descriptor)
            descriptor.modifiers.network?.isNetworked = true
        }
    }

    /// Set server/host as authoritative for this entity.
    /// The server's state is always considered correct; clients just render it.
    public func authoritative() -> Self {
        withDescriptor { descriptor in
            ensureNetworkModifiers(&descriptor)
            descriptor.modifiers.network?.authority = .server
        }
    }

    /// Set a specific player as the owner/authority for this entity.
    /// That player can send commands that affect this entity.
    public func owned(by playerID: PlayerID) -> Self {
        withDescriptor { descriptor in
            ensureNetworkModifiers(&descriptor)
            descriptor.modifiers.network?.authority = .player(playerID)
        }
    }

    /// Allow any client to modify this entity.
    /// Useful for collaborative objects like shared whiteboards.
    public func shared() -> Self {
        withDescriptor { descriptor in
            ensureNetworkModifiers(&descriptor)
            descriptor.modifiers.network?.authority = .shared
        }
    }

    /// Enable client-side prediction for this entity.
    /// Local input is applied immediately; corrections are reconciled when server responds.
    public func predicted() -> Self {
        withDescriptor { descriptor in
            ensureNetworkModifiers(&descriptor)
            descriptor.modifiers.network?.predictionMode = .predicted
        }
    }

    /// Enable interpolation for smooth remote entity movement.
    /// Uses the scene's default interpolation delay.
    public func interpolated() -> Self {
        withDescriptor { descriptor in
            ensureNetworkModifiers(&descriptor)
            // Use 0 to indicate "use scene default"
            descriptor.modifiers.network?.predictionMode = .interpolated(delayTicks: 0)
        }
    }

    /// Enable interpolation with a custom delay.
    /// Higher delay = smoother movement but more latency.
    public func interpolated(delay ticks: UInt16) -> Self {
        withDescriptor { descriptor in
            ensureNetworkModifiers(&descriptor)
            descriptor.modifiers.network?.predictionMode = .interpolated(delayTicks: ticks)
        }
    }

    /// Set how often this entity's state is synchronized.
    /// A rate of 1 means every tick; 2 means every other tick, etc.
    public func syncRate(_ rate: UInt16) -> Self {
        withDescriptor { descriptor in
            ensureNetworkModifiers(&descriptor)
            descriptor.modifiers.network?.syncConfig.syncRate = max(1, rate)
        }
    }

    /// Set distance-based sync culling.
    /// Entities beyond this distance from a client may sync less frequently.
    public func relevance(distance: Float) -> Self {
        withDescriptor { descriptor in
            ensureNetworkModifiers(&descriptor)
            descriptor.modifiers.network?.syncConfig.relevanceDistance = distance
        }
    }

    /// Mark this entity's updates as requiring reliable delivery.
    /// Use for important state changes that must not be lost.
    public func reliable() -> Self {
        withDescriptor { descriptor in
            ensureNetworkModifiers(&descriptor)
            descriptor.modifiers.network?.syncConfig.isReliable = true
        }
    }

    /// Mark this entity's updates as best-effort (unreliable).
    /// This is the default - newer updates supersede missed ones.
    public func unreliable() -> Self {
        withDescriptor { descriptor in
            ensureNetworkModifiers(&descriptor)
            descriptor.modifiers.network?.syncConfig.isReliable = false
        }
    }

    /// Set bandwidth priority for this entity (0-255).
    /// Higher priority entities sync first when bandwidth is limited.
    public func snapshotPriority(_ priority: UInt8) -> Self {
        withDescriptor { descriptor in
            ensureNetworkModifiers(&descriptor)
            descriptor.modifiers.network?.syncConfig.priority = priority
        }
    }
}

private func ensureNetworkModifiers(_ descriptor: inout EntityDescriptor) {
    if descriptor.modifiers.network == nil {
        descriptor.modifiers.network = NetworkModifiers()
    }
}

// MARK: - Scene Network Events

/// Storage for scene-level network event callbacks.
public struct SceneNetworkCallbacks: Sendable, Equatable {
    public var onJoinCallbackID: NetworkCallbackID?
    public var onLeaveCallbackID: NetworkCallbackID?
    public var onSyncCallbackID: NetworkCallbackID?

    public init() {}
}

// MARK: - Network Callback Registry

/// Registry for network event callbacks.
public final class NetworkCallbackRegistry: @unchecked Sendable {
    public typealias PlayerCallback = @Sendable (PlayerID) -> Void
    public typealias SyncCallback = @Sendable () -> Void

    private var playerCallbacks: [NetworkCallbackID: PlayerCallback] = [:]
    private var syncCallbacks: [NetworkCallbackID: SyncCallback] = [:]
    private var nextID: UInt64 = 1
    private let lock = NSLock()

    public static let shared = NetworkCallbackRegistry()

    private init() {}

    public func registerPlayerCallback(_ callback: @escaping PlayerCallback) -> NetworkCallbackID {
        lock.lock()
        defer { lock.unlock() }
        let id = NetworkCallbackID(rawValue: nextID)
        nextID += 1
        playerCallbacks[id] = callback
        return id
    }

    public func registerSyncCallback(_ callback: @escaping SyncCallback) -> NetworkCallbackID {
        lock.lock()
        defer { lock.unlock() }
        let id = NetworkCallbackID(rawValue: nextID)
        nextID += 1
        syncCallbacks[id] = callback
        return id
    }

    public func executePlayerCallback(id: NetworkCallbackID, playerID: PlayerID) {
        lock.lock()
        let callback = playerCallbacks[id]
        lock.unlock()
        callback?(playerID)
    }

    public func executeSyncCallback(id: NetworkCallbackID) {
        lock.lock()
        let callback = syncCallbacks[id]
        lock.unlock()
        callback?()
    }

    public func clearAll() {
        lock.lock()
        defer { lock.unlock() }
        playerCallbacks.removeAll()
        syncCallbacks.removeAll()
    }
}

// MARK: - Scene Network Modifier Extensions

extension NumenScene {
    /// Called when a player joins the network session.
    public func onNetworkJoin(_ handler: @escaping @Sendable (PlayerID) -> Void) -> Self {
        let callbackID = NetworkCallbackRegistry.shared.registerPlayerCallback(handler)
        var copy = self
        if copy.networkCallbacks == nil {
            copy.networkCallbacks = SceneNetworkCallbacks()
        }
        copy.networkCallbacks?.onJoinCallbackID = callbackID
        return copy
    }

    /// Called when a player leaves the network session.
    public func onNetworkLeave(_ handler: @escaping @Sendable (PlayerID) -> Void) -> Self {
        let callbackID = NetworkCallbackRegistry.shared.registerPlayerCallback(handler)
        var copy = self
        if copy.networkCallbacks == nil {
            copy.networkCallbacks = SceneNetworkCallbacks()
        }
        copy.networkCallbacks?.onLeaveCallbackID = callbackID
        return copy
    }

    /// Called when the scene receives a network sync/snapshot.
    public func onNetworkSync(_ handler: @escaping @Sendable () -> Void) -> Self {
        let callbackID = NetworkCallbackRegistry.shared.registerSyncCallback(handler)
        var copy = self
        if copy.networkCallbacks == nil {
            copy.networkCallbacks = SceneNetworkCallbacks()
        }
        copy.networkCallbacks?.onSyncCallbackID = callbackID
        return copy
    }
}
