import Foundation
import NumenCore

// MARK: - Broad Phase Protocol

/// A broad phase collision detection algorithm.
///
/// Broad phase algorithms quickly eliminate pairs that cannot possibly collide,
/// reducing the number of expensive narrow phase checks needed.
public protocol BroadPhase: Sendable {
    /// Inserts a body into the broad phase structure.
    mutating func insert(_ proxy: BroadPhaseProxy)

    /// Removes a body from the broad phase structure.
    mutating func remove(_ proxyID: BroadPhaseProxyID)

    /// Updates a body's AABB after it has moved.
    mutating func update(_ proxyID: BroadPhaseProxyID, aabb: AxisAlignedBounds)

    /// Queries all proxies that overlap with the given AABB.
    func query(_ aabb: AxisAlignedBounds) -> [BroadPhaseProxyID]

    /// Returns all potentially overlapping pairs.
    mutating func computePairs() -> [BroadPhasePair]

    /// Clears all proxies from the structure.
    mutating func clear()

    /// Number of proxies in the structure.
    var count: Int { get }
}

// MARK: - Broad Phase Proxy

/// Identifier for a broad phase proxy.
@frozen
public struct BroadPhaseProxyID: Hashable, Sendable, Codable {
    public let rawValue: UInt64

    public init(rawValue: UInt64) {
        self.rawValue = rawValue
    }

    public init(entityID: EntityID) {
        self.rawValue = entityID.rawValue
    }

    public var entityID: EntityID {
        EntityID(rawValue: rawValue)
    }
}

/// A proxy representing an object in the broad phase.
@frozen
public struct BroadPhaseProxy: Sendable {
    /// Unique identifier for this proxy.
    public let id: BroadPhaseProxyID

    /// Current axis-aligned bounding box.
    public var aabb: AxisAlignedBounds

    /// Whether this proxy represents a static object.
    public var isStatic: Bool

    /// Optional user data for filtering.
    public var collisionGroup: UInt32

    /// Optional collision mask for filtering.
    public var collisionMask: UInt32

    public init(
        id: BroadPhaseProxyID,
        aabb: AxisAlignedBounds,
        isStatic: Bool = false,
        collisionGroup: UInt32 = 0xFFFFFFFF,
        collisionMask: UInt32 = 0xFFFFFFFF
    ) {
        self.id = id
        self.aabb = aabb
        self.isStatic = isStatic
        self.collisionGroup = collisionGroup
        self.collisionMask = collisionMask
    }

    /// Checks if this proxy can collide with another based on collision groups/masks.
    public func canCollide(with other: BroadPhaseProxy) -> Bool {
        (collisionGroup & other.collisionMask) != 0 &&
        (other.collisionGroup & collisionMask) != 0
    }
}

// MARK: - Broad Phase Pair

/// A pair of potentially overlapping proxies.
@frozen
public struct BroadPhasePair: Hashable, Sendable {
    public let proxyA: BroadPhaseProxyID
    public let proxyB: BroadPhaseProxyID

    public init(_ a: BroadPhaseProxyID, _ b: BroadPhaseProxyID) {
        // Normalize order for consistent hashing
        if a.rawValue < b.rawValue {
            self.proxyA = a
            self.proxyB = b
        } else {
            self.proxyA = b
            self.proxyB = a
        }
    }
}

// MARK: - Broad Phase Type

/// The type of broad phase algorithm to use.
public enum BroadPhaseType: String, Sendable, Codable, Hashable {
    /// Brute force O(N²) - good for very small N
    case bruteForce

    /// Uniform spatial grid - good for uniformly distributed objects
    case uniformGrid

    /// Dynamic bounding volume hierarchy - general purpose
    case dynamicBVH

    /// Sweep and prune - good for mostly-horizontal scenes
    case sweepAndPrune
}

// MARK: - Broad Phase Configuration

/// Configuration for broad phase collision detection.
@frozen
public struct BroadPhaseConfiguration: Sendable, Codable, Hashable {
    /// The algorithm to use.
    public let type: BroadPhaseType

    /// Cell size for uniform grid (ignored for other types).
    public let gridCellSize: Float

    /// AABB margin/expansion for BVH (reduces refit frequency).
    public let aabbMargin: Float

    /// Whether to use temporal coherence optimization.
    public let useTemporalCoherence: Bool

    public init(
        type: BroadPhaseType = .dynamicBVH,
        gridCellSize: Float = 2.0,
        aabbMargin: Float = 0.1,
        useTemporalCoherence: Bool = true
    ) {
        self.type = type
        self.gridCellSize = max(0.1, gridCellSize)
        self.aabbMargin = max(0, aabbMargin)
        self.useTemporalCoherence = useTemporalCoherence
    }

    public static let `default` = BroadPhaseConfiguration()

    public static let uniformGrid = BroadPhaseConfiguration(type: .uniformGrid)

    public static let sweepAndPrune = BroadPhaseConfiguration(type: .sweepAndPrune)
}

// MARK: - Brute Force Broad Phase

/// Simple O(N²) brute force broad phase.
/// Good for debugging or very small numbers of objects.
public struct BruteForceBroadPhase: BroadPhase {
    private var proxies: [BroadPhaseProxyID: BroadPhaseProxy]

    public init() {
        self.proxies = [:]
    }

    public mutating func insert(_ proxy: BroadPhaseProxy) {
        proxies[proxy.id] = proxy
    }

    public mutating func remove(_ proxyID: BroadPhaseProxyID) {
        proxies.removeValue(forKey: proxyID)
    }

    public mutating func update(_ proxyID: BroadPhaseProxyID, aabb: AxisAlignedBounds) {
        proxies[proxyID]?.aabb = aabb
    }

    public func query(_ aabb: AxisAlignedBounds) -> [BroadPhaseProxyID] {
        proxies.values.compactMap { proxy in
            proxy.aabb.intersects(aabb) ? proxy.id : nil
        }
    }

    public mutating func computePairs() -> [BroadPhasePair] {
        var pairs: [BroadPhasePair] = []
        let proxyArray = Array(proxies.values)

        for i in 0..<proxyArray.count {
            for j in (i + 1)..<proxyArray.count {
                let a = proxyArray[i]
                let b = proxyArray[j]

                // Skip static-static pairs
                if a.isStatic && b.isStatic { continue }

                // Check collision filter
                guard a.canCollide(with: b) else { continue }

                // Check AABB overlap
                if a.aabb.intersects(b.aabb) {
                    pairs.append(BroadPhasePair(a.id, b.id))
                }
            }
        }

        return pairs
    }

    public mutating func clear() {
        proxies.removeAll()
    }

    public var count: Int { proxies.count }
}

// MARK: - Pair Cache

/// Cache for collision pairs with temporal coherence.
public struct BroadPhasePairCache: Sendable {
    /// Currently overlapping pairs.
    public private(set) var pairs: Set<BroadPhasePair>

    /// Pairs that started overlapping this frame.
    public private(set) var addedPairs: Set<BroadPhasePair>

    /// Pairs that stopped overlapping this frame.
    public private(set) var removedPairs: Set<BroadPhasePair>

    public init() {
        self.pairs = []
        self.addedPairs = []
        self.removedPairs = []
    }

    /// Updates the cache with new pairs.
    public mutating func update(with newPairs: Set<BroadPhasePair>) {
        addedPairs = newPairs.subtracting(pairs)
        removedPairs = pairs.subtracting(newPairs)
        pairs = newPairs
    }

    /// Clears all cached pairs.
    public mutating func clear() {
        pairs.removeAll()
        addedPairs.removeAll()
        removedPairs.removeAll()
    }
}
