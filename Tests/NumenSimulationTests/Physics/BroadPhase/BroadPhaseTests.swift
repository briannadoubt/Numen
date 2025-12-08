import Foundation
import Testing
@testable import NumenSimulation
@testable import NumenCore

// MARK: - Broad Phase Proxy Tests

@Suite("BroadPhaseProxy Tests")
struct BroadPhaseProxyTests {
    @Test("Proxy ID from EntityID")
    func proxyIDFromEntityID() {
        let entityID = EntityID(rawValue: 42)
        let proxyID = BroadPhaseProxyID(entityID: entityID)

        #expect(proxyID.rawValue == 42)
        #expect(proxyID.entityID == entityID)
    }

    @Test("Proxy collision filtering")
    func collisionFiltering() {
        let proxyA = BroadPhaseProxy(
            id: BroadPhaseProxyID(rawValue: 1),
            aabb: AxisAlignedBounds(center: .zero, halfExtents: SimVec3(x: 1, y: 1, z: 1)),
            collisionGroup: 0b0001,
            collisionMask: 0b0010
        )
        let proxyB = BroadPhaseProxy(
            id: BroadPhaseProxyID(rawValue: 2),
            aabb: AxisAlignedBounds(center: .zero, halfExtents: SimVec3(x: 1, y: 1, z: 1)),
            collisionGroup: 0b0010,
            collisionMask: 0b0001
        )
        let proxyC = BroadPhaseProxy(
            id: BroadPhaseProxyID(rawValue: 3),
            aabb: AxisAlignedBounds(center: .zero, halfExtents: SimVec3(x: 1, y: 1, z: 1)),
            collisionGroup: 0b0100,
            collisionMask: 0b0100
        )

        #expect(proxyA.canCollide(with: proxyB) == true)
        #expect(proxyA.canCollide(with: proxyC) == false)
    }

    @Test("BroadPhasePair normalizes order")
    func pairNormalization() {
        let id1 = BroadPhaseProxyID(rawValue: 10)
        let id2 = BroadPhaseProxyID(rawValue: 5)

        let pair1 = BroadPhasePair(id1, id2)
        let pair2 = BroadPhasePair(id2, id1)

        #expect(pair1 == pair2)
        #expect(pair1.proxyA.rawValue == 5)
        #expect(pair1.proxyB.rawValue == 10)
    }
}

// MARK: - Brute Force Tests

@Suite("BruteForceBroadPhase Tests")
struct BruteForceBroadPhaseTests {
    @Test("Insert and query")
    func insertAndQuery() {
        var broadPhase = BruteForceBroadPhase()

        let proxy = BroadPhaseProxy(
            id: BroadPhaseProxyID(rawValue: 1),
            aabb: AxisAlignedBounds(center: .zero, halfExtents: SimVec3(x: 1, y: 1, z: 1))
        )
        broadPhase.insert(proxy)

        #expect(broadPhase.count == 1)

        let results = broadPhase.query(
            AxisAlignedBounds(center: SimVec3(x: 0.5, y: 0, z: 0), halfExtents: SimVec3(x: 0.5, y: 0.5, z: 0.5))
        )
        #expect(results.count == 1)
    }

    @Test("Compute overlapping pairs")
    func computePairs() {
        var broadPhase = BruteForceBroadPhase()

        // Two overlapping boxes
        broadPhase.insert(BroadPhaseProxy(
            id: BroadPhaseProxyID(rawValue: 1),
            aabb: AxisAlignedBounds(center: .zero, halfExtents: SimVec3(x: 1, y: 1, z: 1))
        ))
        broadPhase.insert(BroadPhaseProxy(
            id: BroadPhaseProxyID(rawValue: 2),
            aabb: AxisAlignedBounds(center: SimVec3(x: 1, y: 0, z: 0), halfExtents: SimVec3(x: 1, y: 1, z: 1))
        ))

        let pairs = broadPhase.computePairs()
        #expect(pairs.count == 1)
    }

    @Test("Non-overlapping boxes produce no pairs")
    func nonOverlapping() {
        var broadPhase = BruteForceBroadPhase()

        broadPhase.insert(BroadPhaseProxy(
            id: BroadPhaseProxyID(rawValue: 1),
            aabb: AxisAlignedBounds(center: .zero, halfExtents: SimVec3(x: 1, y: 1, z: 1))
        ))
        broadPhase.insert(BroadPhaseProxy(
            id: BroadPhaseProxyID(rawValue: 2),
            aabb: AxisAlignedBounds(center: SimVec3(x: 10, y: 0, z: 0), halfExtents: SimVec3(x: 1, y: 1, z: 1))
        ))

        let pairs = broadPhase.computePairs()
        #expect(pairs.isEmpty)
    }

    @Test("Static-static pairs are skipped")
    func staticStaticSkipped() {
        var broadPhase = BruteForceBroadPhase()

        broadPhase.insert(BroadPhaseProxy(
            id: BroadPhaseProxyID(rawValue: 1),
            aabb: AxisAlignedBounds(center: .zero, halfExtents: SimVec3(x: 1, y: 1, z: 1)),
            isStatic: true
        ))
        broadPhase.insert(BroadPhaseProxy(
            id: BroadPhaseProxyID(rawValue: 2),
            aabb: AxisAlignedBounds(center: SimVec3(x: 1, y: 0, z: 0), halfExtents: SimVec3(x: 1, y: 1, z: 1)),
            isStatic: true
        ))

        let pairs = broadPhase.computePairs()
        #expect(pairs.isEmpty)
    }

    @Test("Remove proxy")
    func removeProxy() {
        var broadPhase = BruteForceBroadPhase()
        let proxyID = BroadPhaseProxyID(rawValue: 1)

        broadPhase.insert(BroadPhaseProxy(
            id: proxyID,
            aabb: AxisAlignedBounds(center: .zero, halfExtents: SimVec3(x: 1, y: 1, z: 1))
        ))
        #expect(broadPhase.count == 1)

        broadPhase.remove(proxyID)
        #expect(broadPhase.count == 0)
    }
}

// MARK: - Uniform Grid Tests

@Suite("UniformGridBroadPhase Tests")
struct UniformGridBroadPhaseTests {
    @Test("Insert places proxy in correct cells")
    func insertInCells() {
        var grid = UniformGridBroadPhase(cellSize: 2.0)

        let proxy = BroadPhaseProxy(
            id: BroadPhaseProxyID(rawValue: 1),
            aabb: AxisAlignedBounds(center: .zero, halfExtents: SimVec3(x: 0.5, y: 0.5, z: 0.5))
        )
        grid.insert(proxy)

        #expect(grid.count == 1)
        #expect(grid.cellCount >= 1)
    }

    @Test("Large object spans multiple cells")
    func multipleCell() {
        var grid = UniformGridBroadPhase(cellSize: 1.0)

        // 3x3x3 box spans multiple cells
        let proxy = BroadPhaseProxy(
            id: BroadPhaseProxyID(rawValue: 1),
            aabb: AxisAlignedBounds(center: .zero, halfExtents: SimVec3(x: 1.5, y: 1.5, z: 1.5))
        )
        grid.insert(proxy)

        #expect(grid.cellCount > 1)
    }

    @Test("Query returns overlapping proxies")
    func queryOverlapping() {
        var grid = UniformGridBroadPhase(cellSize: 2.0)

        grid.insert(BroadPhaseProxy(
            id: BroadPhaseProxyID(rawValue: 1),
            aabb: AxisAlignedBounds(center: .zero, halfExtents: SimVec3(x: 1, y: 1, z: 1))
        ))
        grid.insert(BroadPhaseProxy(
            id: BroadPhaseProxyID(rawValue: 2),
            aabb: AxisAlignedBounds(center: SimVec3(x: 10, y: 0, z: 0), halfExtents: SimVec3(x: 1, y: 1, z: 1))
        ))

        let nearOrigin = grid.query(AxisAlignedBounds(center: .zero, halfExtents: SimVec3(x: 0.5, y: 0.5, z: 0.5)))
        #expect(nearOrigin.count == 1)
        #expect(nearOrigin.first?.rawValue == 1)

        let nearFar = grid.query(AxisAlignedBounds(center: SimVec3(x: 10, y: 0, z: 0), halfExtents: SimVec3(x: 0.5, y: 0.5, z: 0.5)))
        #expect(nearFar.count == 1)
        #expect(nearFar.first?.rawValue == 2)
    }

    @Test("Compute pairs finds overlapping")
    func computePairs() {
        var grid = UniformGridBroadPhase(cellSize: 2.0)

        grid.insert(BroadPhaseProxy(
            id: BroadPhaseProxyID(rawValue: 1),
            aabb: AxisAlignedBounds(center: .zero, halfExtents: SimVec3(x: 1, y: 1, z: 1))
        ))
        grid.insert(BroadPhaseProxy(
            id: BroadPhaseProxyID(rawValue: 2),
            aabb: AxisAlignedBounds(center: SimVec3(x: 1.5, y: 0, z: 0), halfExtents: SimVec3(x: 1, y: 1, z: 1))
        ))

        let pairs = grid.computePairs()
        #expect(pairs.count == 1)
    }

    @Test("Update moves proxy to new cells")
    func updateCells() {
        var grid = UniformGridBroadPhase(cellSize: 2.0)
        let proxyID = BroadPhaseProxyID(rawValue: 1)

        grid.insert(BroadPhaseProxy(
            id: proxyID,
            aabb: AxisAlignedBounds(center: .zero, halfExtents: SimVec3(x: 0.5, y: 0.5, z: 0.5))
        ))

        // Move far away
        grid.update(proxyID, aabb: AxisAlignedBounds(
            center: SimVec3(x: 100, y: 0, z: 0),
            halfExtents: SimVec3(x: 0.5, y: 0.5, z: 0.5)
        ))

        // Query at origin should find nothing
        let atOrigin = grid.query(AxisAlignedBounds(center: .zero, halfExtents: SimVec3(x: 0.5, y: 0.5, z: 0.5)))
        #expect(atOrigin.isEmpty)

        // Query at new position should find proxy
        let atNew = grid.query(AxisAlignedBounds(center: SimVec3(x: 100, y: 0, z: 0), halfExtents: SimVec3(x: 0.5, y: 0.5, z: 0.5)))
        #expect(atNew.count == 1)
    }
}

// MARK: - Dynamic BVH Tests

@Suite("DynamicBVHBroadPhase Tests")
struct DynamicBVHBroadPhaseTests {
    @Test("Insert single proxy")
    func insertSingle() {
        var bvh = DynamicBVHBroadPhase()

        bvh.insert(BroadPhaseProxy(
            id: BroadPhaseProxyID(rawValue: 1),
            aabb: AxisAlignedBounds(center: .zero, halfExtents: SimVec3(x: 1, y: 1, z: 1))
        ))

        #expect(bvh.count == 1)
        #expect(bvh.height == 0) // Single leaf
    }

    @Test("Insert multiple proxies builds tree")
    func insertMultiple() {
        var bvh = DynamicBVHBroadPhase()

        for i in 0..<10 {
            bvh.insert(BroadPhaseProxy(
                id: BroadPhaseProxyID(rawValue: UInt64(i)),
                aabb: AxisAlignedBounds(
                    center: SimVec3(x: Float(i) * 2, y: 0, z: 0),
                    halfExtents: SimVec3(x: 0.5, y: 0.5, z: 0.5)
                )
            ))
        }

        #expect(bvh.count == 10)
        #expect(bvh.height > 0)
    }

    @Test("Query returns overlapping proxies")
    func queryOverlapping() {
        var bvh = DynamicBVHBroadPhase()

        bvh.insert(BroadPhaseProxy(
            id: BroadPhaseProxyID(rawValue: 1),
            aabb: AxisAlignedBounds(center: .zero, halfExtents: SimVec3(x: 1, y: 1, z: 1))
        ))
        bvh.insert(BroadPhaseProxy(
            id: BroadPhaseProxyID(rawValue: 2),
            aabb: AxisAlignedBounds(center: SimVec3(x: 10, y: 0, z: 0), halfExtents: SimVec3(x: 1, y: 1, z: 1))
        ))

        let nearOrigin = bvh.query(AxisAlignedBounds(center: .zero, halfExtents: SimVec3(x: 0.5, y: 0.5, z: 0.5)))
        #expect(nearOrigin.count == 1)
    }

    @Test("Compute pairs finds overlapping")
    func computePairs() {
        var bvh = DynamicBVHBroadPhase()

        bvh.insert(BroadPhaseProxy(
            id: BroadPhaseProxyID(rawValue: 1),
            aabb: AxisAlignedBounds(center: .zero, halfExtents: SimVec3(x: 1, y: 1, z: 1))
        ))
        bvh.insert(BroadPhaseProxy(
            id: BroadPhaseProxyID(rawValue: 2),
            aabb: AxisAlignedBounds(center: SimVec3(x: 1.5, y: 0, z: 0), halfExtents: SimVec3(x: 1, y: 1, z: 1))
        ))

        let pairs = bvh.computePairs()
        #expect(pairs.count == 1)
    }

    @Test("Remove proxy from tree")
    func removeProxy() {
        var bvh = DynamicBVHBroadPhase()
        let proxyID = BroadPhaseProxyID(rawValue: 1)

        bvh.insert(BroadPhaseProxy(
            id: proxyID,
            aabb: AxisAlignedBounds(center: .zero, halfExtents: SimVec3(x: 1, y: 1, z: 1))
        ))
        bvh.insert(BroadPhaseProxy(
            id: BroadPhaseProxyID(rawValue: 2),
            aabb: AxisAlignedBounds(center: SimVec3(x: 5, y: 0, z: 0), halfExtents: SimVec3(x: 1, y: 1, z: 1))
        ))

        bvh.remove(proxyID)
        #expect(bvh.count == 1)

        let results = bvh.query(AxisAlignedBounds(center: .zero, halfExtents: SimVec3(x: 0.5, y: 0.5, z: 0.5)))
        #expect(results.isEmpty)
    }

    @Test("Update uses fat AABB margin")
    func fatAABBMargin() {
        var bvh = DynamicBVHBroadPhase(margin: 0.5)
        let proxyID = BroadPhaseProxyID(rawValue: 1)

        bvh.insert(BroadPhaseProxy(
            id: proxyID,
            aabb: AxisAlignedBounds(center: .zero, halfExtents: SimVec3(x: 1, y: 1, z: 1))
        ))

        // Small movement within margin shouldn't reinsert
        bvh.update(proxyID, aabb: AxisAlignedBounds(
            center: SimVec3(x: 0.2, y: 0, z: 0),
            halfExtents: SimVec3(x: 1, y: 1, z: 1)
        ))

        #expect(bvh.count == 1)
    }
}

// MARK: - Sweep and Prune Tests

@Suite("SweepAndPruneBroadPhase Tests")
struct SweepAndPruneBroadPhaseTests {
    @Test("Insert and compute pairs")
    func insertAndComputePairs() {
        var sap = SweepAndPruneBroadPhase(primaryAxis: .x)

        sap.insert(BroadPhaseProxy(
            id: BroadPhaseProxyID(rawValue: 1),
            aabb: AxisAlignedBounds(center: .zero, halfExtents: SimVec3(x: 1, y: 1, z: 1))
        ))
        sap.insert(BroadPhaseProxy(
            id: BroadPhaseProxyID(rawValue: 2),
            aabb: AxisAlignedBounds(center: SimVec3(x: 1.5, y: 0, z: 0), halfExtents: SimVec3(x: 1, y: 1, z: 1))
        ))

        let pairs = sap.computePairs()
        #expect(pairs.count == 1)
    }

    @Test("Non-overlapping on axis produces no pairs")
    func nonOverlappingOnAxis() {
        var sap = SweepAndPruneBroadPhase(primaryAxis: .x)

        sap.insert(BroadPhaseProxy(
            id: BroadPhaseProxyID(rawValue: 1),
            aabb: AxisAlignedBounds(center: .zero, halfExtents: SimVec3(x: 1, y: 1, z: 1))
        ))
        sap.insert(BroadPhaseProxy(
            id: BroadPhaseProxyID(rawValue: 2),
            aabb: AxisAlignedBounds(center: SimVec3(x: 10, y: 0, z: 0), halfExtents: SimVec3(x: 1, y: 1, z: 1))
        ))

        let pairs = sap.computePairs()
        #expect(pairs.isEmpty)
    }

    @Test("Update triggers re-sort")
    func updateReSort() {
        var sap = SweepAndPruneBroadPhase(primaryAxis: .x)
        let proxyID = BroadPhaseProxyID(rawValue: 1)

        sap.insert(BroadPhaseProxy(
            id: proxyID,
            aabb: AxisAlignedBounds(center: .zero, halfExtents: SimVec3(x: 1, y: 1, z: 1))
        ))
        sap.insert(BroadPhaseProxy(
            id: BroadPhaseProxyID(rawValue: 2),
            aabb: AxisAlignedBounds(center: SimVec3(x: 10, y: 0, z: 0), halfExtents: SimVec3(x: 1, y: 1, z: 1))
        ))

        // Initial - no overlap
        var pairs = sap.computePairs()
        #expect(pairs.isEmpty)

        // Move proxy 1 to overlap with proxy 2
        sap.update(proxyID, aabb: AxisAlignedBounds(
            center: SimVec3(x: 9, y: 0, z: 0),
            halfExtents: SimVec3(x: 1, y: 1, z: 1)
        ))

        pairs = sap.computePairs()
        #expect(pairs.count == 1)
    }
}

// MARK: - Multi-Axis SAP Tests

@Suite("MultiAxisSAPBroadPhase Tests")
struct MultiAxisSAPBroadPhaseTests {
    @Test("Requires overlap on all three axes")
    func threeAxisOverlap() {
        var sap = MultiAxisSAPBroadPhase()

        // Overlap on X and Y but not Z
        sap.insert(BroadPhaseProxy(
            id: BroadPhaseProxyID(rawValue: 1),
            aabb: AxisAlignedBounds(center: .zero, halfExtents: SimVec3(x: 1, y: 1, z: 1))
        ))
        sap.insert(BroadPhaseProxy(
            id: BroadPhaseProxyID(rawValue: 2),
            aabb: AxisAlignedBounds(center: SimVec3(x: 1, y: 1, z: 10), halfExtents: SimVec3(x: 1, y: 1, z: 1))
        ))

        let pairs = sap.computePairs()
        #expect(pairs.isEmpty)
    }

    @Test("Full overlap produces pair")
    func fullOverlap() {
        var sap = MultiAxisSAPBroadPhase()

        sap.insert(BroadPhaseProxy(
            id: BroadPhaseProxyID(rawValue: 1),
            aabb: AxisAlignedBounds(center: .zero, halfExtents: SimVec3(x: 1, y: 1, z: 1))
        ))
        sap.insert(BroadPhaseProxy(
            id: BroadPhaseProxyID(rawValue: 2),
            aabb: AxisAlignedBounds(center: SimVec3(x: 1, y: 1, z: 1), halfExtents: SimVec3(x: 1, y: 1, z: 1))
        ))

        let pairs = sap.computePairs()
        #expect(pairs.count == 1)
    }
}

// MARK: - Pair Cache Tests

@Suite("BroadPhasePairCache Tests")
struct BroadPhasePairCacheTests {
    @Test("Tracks added pairs")
    func addedPairs() {
        var cache = BroadPhasePairCache()
        let pair1 = BroadPhasePair(BroadPhaseProxyID(rawValue: 1), BroadPhaseProxyID(rawValue: 2))

        cache.update(with: [pair1])

        #expect(cache.pairs.count == 1)
        #expect(cache.addedPairs.count == 1)
        #expect(cache.removedPairs.isEmpty)
    }

    @Test("Tracks removed pairs")
    func removedPairs() {
        var cache = BroadPhasePairCache()
        let pair1 = BroadPhasePair(BroadPhaseProxyID(rawValue: 1), BroadPhaseProxyID(rawValue: 2))

        cache.update(with: [pair1])
        cache.update(with: [])

        #expect(cache.pairs.isEmpty)
        #expect(cache.addedPairs.isEmpty)
        #expect(cache.removedPairs.count == 1)
    }

    @Test("Tracks persisting pairs")
    func persistingPairs() {
        var cache = BroadPhasePairCache()
        let pair1 = BroadPhasePair(BroadPhaseProxyID(rawValue: 1), BroadPhaseProxyID(rawValue: 2))

        cache.update(with: [pair1])
        cache.update(with: [pair1])

        #expect(cache.pairs.count == 1)
        #expect(cache.addedPairs.isEmpty)
        #expect(cache.removedPairs.isEmpty)
    }
}

// MARK: - Configuration Tests

@Suite("BroadPhaseConfiguration Tests")
struct BroadPhaseConfigurationTests {
    @Test("Default configuration")
    func defaultConfig() {
        let config = BroadPhaseConfiguration.default

        #expect(config.type == .dynamicBVH)
        #expect(config.useTemporalCoherence == true)
    }

    @Test("Configuration is codable")
    func codable() throws {
        let config = BroadPhaseConfiguration(
            type: .uniformGrid,
            gridCellSize: 3.0,
            aabbMargin: 0.2,
            useTemporalCoherence: false
        )

        let encoded = try JSONEncoder().encode(config)
        let decoded = try JSONDecoder().decode(BroadPhaseConfiguration.self, from: encoded)

        #expect(decoded.type == config.type)
        #expect(decoded.gridCellSize == config.gridCellSize)
        #expect(decoded.aabbMargin == config.aabbMargin)
        #expect(decoded.useTemporalCoherence == config.useTemporalCoherence)
    }
}

// MARK: - All Algorithms Find All Collisions Test

@Suite("BroadPhase Correctness Tests")
struct BroadPhaseCorrectnessTests {
    /// Creates a set of test proxies with known overlaps.
    func createTestScenario() -> ([BroadPhaseProxy], Int) {
        var proxies: [BroadPhaseProxy] = []

        // Cluster 1: 3 overlapping boxes at origin
        proxies.append(BroadPhaseProxy(
            id: BroadPhaseProxyID(rawValue: 1),
            aabb: AxisAlignedBounds(center: .zero, halfExtents: SimVec3(x: 1, y: 1, z: 1))
        ))
        proxies.append(BroadPhaseProxy(
            id: BroadPhaseProxyID(rawValue: 2),
            aabb: AxisAlignedBounds(center: SimVec3(x: 1, y: 0, z: 0), halfExtents: SimVec3(x: 1, y: 1, z: 1))
        ))
        proxies.append(BroadPhaseProxy(
            id: BroadPhaseProxyID(rawValue: 3),
            aabb: AxisAlignedBounds(center: SimVec3(x: 0, y: 1, z: 0), halfExtents: SimVec3(x: 1, y: 1, z: 1))
        ))

        // Isolated box far away
        proxies.append(BroadPhaseProxy(
            id: BroadPhaseProxyID(rawValue: 4),
            aabb: AxisAlignedBounds(center: SimVec3(x: 100, y: 0, z: 0), halfExtents: SimVec3(x: 1, y: 1, z: 1))
        ))

        // Expected pairs: (1,2), (1,3), (2,3) = 3 pairs
        return (proxies, 3)
    }

    @Test("Brute force finds all collisions")
    func bruteForceFindsAll() {
        var broadPhase = BruteForceBroadPhase()
        let (proxies, expectedCount) = createTestScenario()

        for proxy in proxies {
            broadPhase.insert(proxy)
        }

        let pairs = broadPhase.computePairs()
        #expect(pairs.count == expectedCount)
    }

    @Test("Uniform grid finds all collisions")
    func uniformGridFindsAll() {
        var broadPhase = UniformGridBroadPhase(cellSize: 2.0)
        let (proxies, expectedCount) = createTestScenario()

        for proxy in proxies {
            broadPhase.insert(proxy)
        }

        let pairs = broadPhase.computePairs()
        #expect(pairs.count == expectedCount)
    }

    @Test("Dynamic BVH finds all collisions")
    func bvhFindsAll() {
        var broadPhase = DynamicBVHBroadPhase()
        let (proxies, expectedCount) = createTestScenario()

        for proxy in proxies {
            broadPhase.insert(proxy)
        }

        let pairs = broadPhase.computePairs()
        #expect(pairs.count == expectedCount)
    }

    @Test("Sweep and Prune finds all collisions")
    func sapFindsAll() {
        var broadPhase = SweepAndPruneBroadPhase()
        let (proxies, expectedCount) = createTestScenario()

        for proxy in proxies {
            broadPhase.insert(proxy)
        }

        let pairs = broadPhase.computePairs()
        #expect(pairs.count == expectedCount)
    }

    @Test("Multi-axis SAP finds all collisions")
    func multiAxisSapFindsAll() {
        var broadPhase = MultiAxisSAPBroadPhase()
        let (proxies, expectedCount) = createTestScenario()

        for proxy in proxies {
            broadPhase.insert(proxy)
        }

        let pairs = broadPhase.computePairs()
        #expect(pairs.count == expectedCount)
    }
}
