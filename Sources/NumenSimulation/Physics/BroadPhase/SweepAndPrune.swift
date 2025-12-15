import Foundation
import NumenCore

// MARK: - Sweep and Prune Broad Phase

/// Sweep and Prune (Sort and Sweep) broad phase collision detection.
///
/// Maintains sorted lists of AABB endpoints along each axis. Objects overlap
/// only if their projections overlap on all axes. Very efficient when objects
/// move incrementally between frames due to temporal coherence.
///
/// Complexity:
/// - Insert: O(N) for initial sort, O(1) amortized with incremental updates
/// - Remove: O(N)
/// - Query: O(N) worst case
/// - Compute pairs: O(N log N) initial, O(N + swaps) incremental
public struct SweepAndPruneBroadPhase: BroadPhase {
    /// The primary axis to sort on (X is usually best for side-scrollers).
    public let primaryAxis: Axis

    /// All proxies stored by ID.
    private var proxies: [BroadPhaseProxyID: BroadPhaseProxy]

    /// Sorted endpoints on primary axis.
    private var endpoints: [Endpoint]

    /// Lookup from proxyID to (minIndex, maxIndex) for O(1) endpoint access.
    /// Indices become stale after sort but are refreshed during sortAndSweep.
    private var endpointIndices: [BroadPhaseProxyID: (min: Int, max: Int)]

    /// Set of currently overlapping pairs on primary axis.
    private var overlappingOnAxis: Set<BroadPhasePair>

    /// Whether endpoints need re-sorting.
    private var needsSort: Bool

    public init(primaryAxis: Axis = .x) {
        self.primaryAxis = primaryAxis
        self.proxies = [:]
        self.endpoints = []
        self.endpointIndices = [:]
        self.overlappingOnAxis = []
        self.needsSort = false
    }

    // MARK: - Types

    /// Axis for sweep direction.
    public enum Axis: String, Sendable, Codable {
        case x, y, z
    }

    /// An endpoint (min or max) of an AABB projection.
    private struct Endpoint: Comparable {
        let proxyID: BroadPhaseProxyID
        let isMin: Bool
        var value: Float

        static func < (lhs: Endpoint, rhs: Endpoint) -> Bool {
            if lhs.value != rhs.value {
                return lhs.value < rhs.value
            }
            // Min endpoints come before max for same value
            if lhs.isMin != rhs.isMin {
                return lhs.isMin
            }
            return lhs.proxyID.rawValue < rhs.proxyID.rawValue
        }
    }

    // MARK: - Helpers

    private func axisValue(_ aabb: AxisAlignedBounds, isMin: Bool) -> Float {
        switch primaryAxis {
        case .x: return isMin ? aabb.minimum.x : aabb.maximum.x
        case .y: return isMin ? aabb.minimum.y : aabb.maximum.y
        case .z: return isMin ? aabb.minimum.z : aabb.maximum.z
        }
    }

    // MARK: - BroadPhase Protocol

    public mutating func insert(_ proxy: BroadPhaseProxy) {
        // Remove existing if present
        remove(proxy.id)

        proxies[proxy.id] = proxy

        // Add endpoints and track indices for O(1) lookup
        let minIndex = endpoints.count
        endpoints.append(Endpoint(
            proxyID: proxy.id,
            isMin: true,
            value: axisValue(proxy.aabb, isMin: true)
        ))
        let maxIndex = endpoints.count
        endpoints.append(Endpoint(
            proxyID: proxy.id,
            isMin: false,
            value: axisValue(proxy.aabb, isMin: false)
        ))
        endpointIndices[proxy.id] = (min: minIndex, max: maxIndex)

        needsSort = true
    }

    public mutating func remove(_ proxyID: BroadPhaseProxyID) {
        guard proxies[proxyID] != nil else { return }

        proxies.removeValue(forKey: proxyID)
        endpoints.removeAll { $0.proxyID == proxyID }

        // Invalidate all cached indices since array shifted
        endpointIndices.removeAll(keepingCapacity: true)

        // Remove pairs involving this proxy
        overlappingOnAxis = overlappingOnAxis.filter {
            $0.proxyA != proxyID && $0.proxyB != proxyID
        }
    }

    public mutating func update(_ proxyID: BroadPhaseProxyID, aabb: AxisAlignedBounds) {
        guard var proxy = proxies[proxyID] else { return }

        proxy.aabb = aabb
        proxies[proxyID] = proxy

        // Use cached indices for O(1) endpoint update instead of O(n) scan
        // Indices may be stale after sort, so fall back to linear scan if needed
        if let indices = endpointIndices[proxyID],
           indices.min < endpoints.count && indices.max < endpoints.count &&
           endpoints[indices.min].proxyID == proxyID &&
           endpoints[indices.max].proxyID == proxyID {
            // Fast path: cached indices are still valid
            endpoints[indices.min].value = axisValue(aabb, isMin: true)
            endpoints[indices.max].value = axisValue(aabb, isMin: false)
        } else {
            // Slow path: indices stale, need linear scan (happens after sort until rebuild)
            for i in endpoints.indices {
                if endpoints[i].proxyID == proxyID {
                    endpoints[i].value = axisValue(aabb, isMin: endpoints[i].isMin)
                }
            }
        }

        needsSort = true
    }

    public func query(_ aabb: AxisAlignedBounds) -> [BroadPhaseProxyID] {
        // Simple linear scan since we don't have spatial indexing
        proxies.values.compactMap { proxy in
            proxy.aabb.intersects(aabb) ? proxy.id : nil
        }
    }

    public mutating func computePairs() -> [BroadPhasePair] {
        if needsSort {
            sortAndSweep()
            needsSort = false
        }

        // Filter overlapping pairs by full AABB intersection
        var pairs: [BroadPhasePair] = []
        pairs.reserveCapacity(overlappingOnAxis.count / 2)  // Estimate ~50% pass full AABB check

        for pair in overlappingOnAxis {
            guard let proxyA = proxies[pair.proxyA],
                  let proxyB = proxies[pair.proxyB] else { continue }

            // Skip static-static
            if proxyA.isStatic && proxyB.isStatic { continue }

            // Check collision filter
            guard proxyA.canCollide(with: proxyB) else { continue }

            // Check full AABB overlap (all axes)
            if proxyA.aabb.intersects(proxyB.aabb) {
                pairs.append(pair)
            }
        }

        return pairs
    }

    public mutating func clear() {
        proxies.removeAll()
        endpoints.removeAll()
        endpointIndices.removeAll()
        overlappingOnAxis.removeAll()
        needsSort = false
    }

    public var count: Int { proxies.count }

    // MARK: - Sort and Sweep

    /// Sorts endpoints and computes axis-overlapping pairs.
    private mutating func sortAndSweep() {
        endpoints.sort()
        overlappingOnAxis.removeAll()

        // Rebuild endpoint indices after sort for O(1) lookups in update()
        endpointIndices.removeAll(keepingCapacity: true)
        endpointIndices.reserveCapacity(proxies.count)

        var activeSet = Set<BroadPhaseProxyID>()

        for (index, endpoint) in endpoints.enumerated() {
            // Track indices for O(1) update lookups
            if endpoint.isMin {
                endpointIndices[endpoint.proxyID] = (min: index, max: -1)
            } else if var existing = endpointIndices[endpoint.proxyID] {
                existing.max = index
                endpointIndices[endpoint.proxyID] = existing
            }

            if endpoint.isMin {
                // Starting a new interval - it overlaps with all active intervals
                for activeID in activeSet {
                    overlappingOnAxis.insert(BroadPhasePair(endpoint.proxyID, activeID))
                }
                activeSet.insert(endpoint.proxyID)
            } else {
                // Ending an interval
                activeSet.remove(endpoint.proxyID)
            }
        }
    }

    // MARK: - Statistics

    /// Number of pairs overlapping on the primary axis.
    public var axisOverlapCount: Int { overlappingOnAxis.count }
}

// MARK: - Multi-Axis Sweep and Prune

/// Sweep and Prune with all three axes for more precise culling.
///
/// Maintains overlap counts for each pair. A pair is potentially colliding
/// only when it overlaps on all three axes.
public struct MultiAxisSAPBroadPhase: BroadPhase {
    /// Proxies stored by ID.
    private var proxies: [BroadPhaseProxyID: BroadPhaseProxy]

    /// Endpoints for each axis.
    private var endpointsX: [Endpoint]
    private var endpointsY: [Endpoint]
    private var endpointsZ: [Endpoint]

    /// Overlap count per pair (0-3, only report when 3).
    private var pairOverlapCount: [BroadPhasePair: Int]

    /// Whether sort is needed.
    private var needsSort: Bool

    public init() {
        self.proxies = [:]
        self.endpointsX = []
        self.endpointsY = []
        self.endpointsZ = []
        self.pairOverlapCount = [:]
        self.needsSort = false
    }

    private struct Endpoint: Comparable {
        let proxyID: BroadPhaseProxyID
        let isMin: Bool
        var value: Float

        static func < (lhs: Endpoint, rhs: Endpoint) -> Bool {
            if lhs.value != rhs.value {
                return lhs.value < rhs.value
            }
            if lhs.isMin != rhs.isMin {
                return lhs.isMin
            }
            return lhs.proxyID.rawValue < rhs.proxyID.rawValue
        }
    }

    public mutating func insert(_ proxy: BroadPhaseProxy) {
        remove(proxy.id)
        proxies[proxy.id] = proxy

        let aabb = proxy.aabb
        endpointsX.append(Endpoint(proxyID: proxy.id, isMin: true, value: aabb.minimum.x))
        endpointsX.append(Endpoint(proxyID: proxy.id, isMin: false, value: aabb.maximum.x))
        endpointsY.append(Endpoint(proxyID: proxy.id, isMin: true, value: aabb.minimum.y))
        endpointsY.append(Endpoint(proxyID: proxy.id, isMin: false, value: aabb.maximum.y))
        endpointsZ.append(Endpoint(proxyID: proxy.id, isMin: true, value: aabb.minimum.z))
        endpointsZ.append(Endpoint(proxyID: proxy.id, isMin: false, value: aabb.maximum.z))

        needsSort = true
    }

    public mutating func remove(_ proxyID: BroadPhaseProxyID) {
        guard proxies[proxyID] != nil else { return }
        proxies.removeValue(forKey: proxyID)

        endpointsX.removeAll { $0.proxyID == proxyID }
        endpointsY.removeAll { $0.proxyID == proxyID }
        endpointsZ.removeAll { $0.proxyID == proxyID }

        pairOverlapCount = pairOverlapCount.filter {
            $0.key.proxyA != proxyID && $0.key.proxyB != proxyID
        }
    }

    public mutating func update(_ proxyID: BroadPhaseProxyID, aabb: AxisAlignedBounds) {
        guard var proxy = proxies[proxyID] else { return }
        proxy.aabb = aabb
        proxies[proxyID] = proxy

        for i in endpointsX.indices where endpointsX[i].proxyID == proxyID {
            endpointsX[i].value = endpointsX[i].isMin ? aabb.minimum.x : aabb.maximum.x
        }
        for i in endpointsY.indices where endpointsY[i].proxyID == proxyID {
            endpointsY[i].value = endpointsY[i].isMin ? aabb.minimum.y : aabb.maximum.y
        }
        for i in endpointsZ.indices where endpointsZ[i].proxyID == proxyID {
            endpointsZ[i].value = endpointsZ[i].isMin ? aabb.minimum.z : aabb.maximum.z
        }

        needsSort = true
    }

    public func query(_ aabb: AxisAlignedBounds) -> [BroadPhaseProxyID] {
        proxies.values.compactMap { proxy in
            proxy.aabb.intersects(aabb) ? proxy.id : nil
        }
    }

    public mutating func computePairs() -> [BroadPhasePair] {
        if needsSort {
            rebuildOverlapCounts()
            needsSort = false
        }

        var pairs: [BroadPhasePair] = []

        for (pair, count) in pairOverlapCount where count == 3 {
            guard let proxyA = proxies[pair.proxyA],
                  let proxyB = proxies[pair.proxyB] else { continue }

            if proxyA.isStatic && proxyB.isStatic { continue }
            guard proxyA.canCollide(with: proxyB) else { continue }

            pairs.append(pair)
        }

        return pairs
    }

    public mutating func clear() {
        proxies.removeAll()
        endpointsX.removeAll()
        endpointsY.removeAll()
        endpointsZ.removeAll()
        pairOverlapCount.removeAll()
        needsSort = false
    }

    public var count: Int { proxies.count }

    private mutating func rebuildOverlapCounts() {
        pairOverlapCount.removeAll()

        func sweep(_ endpoints: inout [Endpoint]) {
            endpoints.sort()
            var activeSet = Set<BroadPhaseProxyID>()

            for endpoint in endpoints {
                if endpoint.isMin {
                    for activeID in activeSet {
                        let pair = BroadPhasePair(endpoint.proxyID, activeID)
                        pairOverlapCount[pair, default: 0] += 1
                    }
                    activeSet.insert(endpoint.proxyID)
                } else {
                    activeSet.remove(endpoint.proxyID)
                }
            }
        }

        sweep(&endpointsX)
        sweep(&endpointsY)
        sweep(&endpointsZ)
    }
}
