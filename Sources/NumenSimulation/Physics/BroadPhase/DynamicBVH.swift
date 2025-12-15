import Foundation
import NumenCore

// MARK: - Dynamic BVH Broad Phase

/// Dynamic Bounding Volume Hierarchy for broad phase collision detection.
///
/// A tree structure where each node holds an AABB. Leaf nodes contain proxies,
/// internal nodes hold the merged AABB of their children. Supports efficient
/// incremental insertion, removal, and updates.
///
/// Complexity:
/// - Insert: O(log N)
/// - Remove: O(log N)
/// - Query: O(log N + K) where K = results
/// - Compute pairs: O(N log N)
public struct DynamicBVHBroadPhase: BroadPhase {
    /// AABB expansion margin to reduce refit frequency.
    public let margin: Float

    /// Root node index (nil if empty).
    private var root: Int?

    /// Node storage pool.
    private var nodes: [Node]

    /// Free list for node recycling.
    private var freeList: [Int]

    /// Mapping from proxy ID to leaf node index.
    private var proxyToNode: [BroadPhaseProxyID: Int]

    public init(margin: Float = 0.1) {
        self.margin = max(0, margin)
        self.root = nil
        self.nodes = []
        self.freeList = []
        self.proxyToNode = [:]
    }

    // MARK: - Node Structure

    /// A node in the BVH tree.
    private struct Node {
        /// AABB of this node (includes margin for leaves).
        var aabb: AxisAlignedBounds

        /// Parent node index (nil for root).
        var parent: Int?

        /// Left child index (nil for leaves).
        var left: Int?

        /// Right child index (nil for leaves).
        var right: Int?

        /// Proxy ID (only for leaves).
        var proxyID: BroadPhaseProxyID?

        /// Proxy data (only for leaves).
        var proxy: BroadPhaseProxy?

        /// Height of subtree (0 for leaves).
        var height: Int

        var isLeaf: Bool { left == nil }

        init(aabb: AxisAlignedBounds) {
            self.aabb = aabb
            self.parent = nil
            self.left = nil
            self.right = nil
            self.proxyID = nil
            self.proxy = nil
            self.height = 0
        }

        static func leaf(proxy: BroadPhaseProxy, fatAABB: AxisAlignedBounds) -> Node {
            var node = Node(aabb: fatAABB)
            node.proxyID = proxy.id
            node.proxy = proxy
            node.height = 0
            return node
        }

        static func branch(aabb: AxisAlignedBounds, left: Int, right: Int, height: Int) -> Node {
            var node = Node(aabb: aabb)
            node.left = left
            node.right = right
            node.height = height
            return node
        }
    }

    // MARK: - Node Allocation

    private mutating func allocateNode() -> Int {
        if let index = freeList.popLast() {
            return index
        }
        let index = nodes.count
        nodes.append(Node(aabb: AxisAlignedBounds(minimum: .zero, maximum: .zero)))
        return index
    }

    private mutating func freeNode(_ index: Int) {
        nodes[index] = Node(aabb: AxisAlignedBounds(minimum: .zero, maximum: .zero))
        freeList.append(index)
    }

    // MARK: - AABB Helpers

    /// Creates a "fat" AABB with margin for a proxy.
    private func fatAABB(for aabb: AxisAlignedBounds) -> AxisAlignedBounds {
        aabb.expanded(by: margin)
    }

    /// Merges two AABBs.
    private func merge(_ a: AxisAlignedBounds, _ b: AxisAlignedBounds) -> AxisAlignedBounds {
        AxisAlignedBounds(
            minimum: SimVec3(
                x: min(a.minimum.x, b.minimum.x),
                y: min(a.minimum.y, b.minimum.y),
                z: min(a.minimum.z, b.minimum.z)
            ),
            maximum: SimVec3(
                x: max(a.maximum.x, b.maximum.x),
                y: max(a.maximum.y, b.maximum.y),
                z: max(a.maximum.z, b.maximum.z)
            )
        )
    }

    /// Surface area of an AABB (used for SAH).
    private func surfaceArea(_ aabb: AxisAlignedBounds) -> Float {
        let size = aabb.size
        return 2.0 * (size.x * size.y + size.y * size.z + size.z * size.x)
    }

    // MARK: - BroadPhase Protocol

    public mutating func insert(_ proxy: BroadPhaseProxy) {
        // Remove existing if present
        remove(proxy.id)

        let fat = fatAABB(for: proxy.aabb)
        let leafIndex = allocateNode()
        nodes[leafIndex] = Node.leaf(proxy: proxy, fatAABB: fat)
        proxyToNode[proxy.id] = leafIndex

        insertLeaf(leafIndex)
    }

    public mutating func remove(_ proxyID: BroadPhaseProxyID) {
        guard let leafIndex = proxyToNode[proxyID] else { return }

        removeLeaf(leafIndex)
        freeNode(leafIndex)
        proxyToNode.removeValue(forKey: proxyID)
    }

    public mutating func update(_ proxyID: BroadPhaseProxyID, aabb: AxisAlignedBounds) {
        guard let leafIndex = proxyToNode[proxyID] else { return }

        // Check if current fat AABB still contains the new AABB
        if nodes[leafIndex].aabb.contains(aabb.center) &&
           nodes[leafIndex].aabb.intersects(aabb) {
            // Fat AABB still valid, just update proxy's actual AABB
            nodes[leafIndex].proxy?.aabb = aabb
            return
        }

        // Need to reinsert with new fat AABB
        guard let proxy = nodes[leafIndex].proxy else { return }
        var updatedProxy = proxy
        updatedProxy.aabb = aabb

        removeLeaf(leafIndex)
        let fat = fatAABB(for: aabb)
        nodes[leafIndex] = Node.leaf(proxy: updatedProxy, fatAABB: fat)
        insertLeaf(leafIndex)
    }

    public func query(_ aabb: AxisAlignedBounds) -> [BroadPhaseProxyID] {
        guard let root = root else { return [] }

        var result: [BroadPhaseProxyID] = []
        var stack = [root]

        while let nodeIndex = stack.popLast() {
            let node = nodes[nodeIndex]

            guard node.aabb.intersects(aabb) else { continue }

            if node.isLeaf {
                if let proxyID = node.proxyID {
                    result.append(proxyID)
                }
            } else {
                if let left = node.left {
                    stack.append(left)
                }
                if let right = node.right {
                    stack.append(right)
                }
            }
        }

        return result
    }

    public func computePairs() -> [BroadPhasePair] {
        guard root != nil else { return [] }

        var pairs: [BroadPhasePair] = []

        // For each leaf, query against rest of tree
        // Only process pairs where proxyID < otherID to avoid double work
        for (proxyID, leafIndex) in proxyToNode {
            guard let proxy = nodes[leafIndex].proxy else { continue }

            let overlapping = query(proxy.aabb)

            for otherID in overlapping {
                // Only process when proxyID < otherID to avoid checking each pair twice
                guard proxyID.rawValue < otherID.rawValue else { continue }
                guard let otherIndex = proxyToNode[otherID],
                      let otherProxy = nodes[otherIndex].proxy else { continue }

                // Skip static-static
                if proxy.isStatic && otherProxy.isStatic { continue }

                // Check collision filter
                guard proxy.canCollide(with: otherProxy) else { continue }

                // Check actual AABB overlap (not fat AABB)
                if proxy.aabb.intersects(otherProxy.aabb) {
                    pairs.append(BroadPhasePair(proxyID, otherID))
                }
            }
        }

        return pairs
    }

    public mutating func clear() {
        root = nil
        nodes.removeAll()
        freeList.removeAll()
        proxyToNode.removeAll()
    }

    public var count: Int { proxyToNode.count }

    // MARK: - Tree Operations

    /// Inserts a leaf node into the tree.
    private mutating func insertLeaf(_ leafIndex: Int) {
        guard let currentRoot = root else {
            // Tree is empty, make this the root
            root = leafIndex
            nodes[leafIndex].parent = nil
            return
        }

        // Find best sibling using Surface Area Heuristic
        let leafAABB = nodes[leafIndex].aabb
        var siblingIndex = currentRoot

        while !nodes[siblingIndex].isLeaf {
            let node = nodes[siblingIndex]
            guard let left = node.left, let right = node.right else { break }

            let combinedAABB = merge(node.aabb, leafAABB)
            let combinedArea = surfaceArea(combinedAABB)

            // Cost of creating a new parent
            let cost = 2.0 * combinedArea

            // Minimum cost of pushing down further
            let inheritanceCost = 2.0 * (combinedArea - surfaceArea(node.aabb))

            // Cost of descending into left child
            let leftAABB = merge(nodes[left].aabb, leafAABB)
            let costLeft: Float
            if nodes[left].isLeaf {
                costLeft = surfaceArea(leftAABB) + inheritanceCost
            } else {
                costLeft = surfaceArea(leftAABB) - surfaceArea(nodes[left].aabb) + inheritanceCost
            }

            // Cost of descending into right child
            let rightAABB = merge(nodes[right].aabb, leafAABB)
            let costRight: Float
            if nodes[right].isLeaf {
                costRight = surfaceArea(rightAABB) + inheritanceCost
            } else {
                costRight = surfaceArea(rightAABB) - surfaceArea(nodes[right].aabb) + inheritanceCost
            }

            // Decide whether to create a new parent or descend
            if cost < costLeft && cost < costRight {
                break
            }

            siblingIndex = costLeft < costRight ? left : right
        }

        // Create new parent
        let oldParent = nodes[siblingIndex].parent
        let newParent = allocateNode()
        let newAABB = merge(nodes[siblingIndex].aabb, leafAABB)
        let newHeight = nodes[siblingIndex].height + 1

        nodes[newParent] = Node.branch(
            aabb: newAABB,
            left: siblingIndex,
            right: leafIndex,
            height: newHeight
        )
        nodes[newParent].parent = oldParent
        nodes[siblingIndex].parent = newParent
        nodes[leafIndex].parent = newParent

        if let oldParent = oldParent {
            // Update old parent's child reference
            if nodes[oldParent].left == siblingIndex {
                nodes[oldParent].left = newParent
            } else {
                nodes[oldParent].right = newParent
            }
        } else {
            // New parent is the new root
            root = newParent
        }

        // Walk up tree fixing heights and AABBs
        refitAncestors(newParent)
    }

    /// Removes a leaf node from the tree.
    private mutating func removeLeaf(_ leafIndex: Int) {
        guard let currentRoot = root else { return }

        if leafIndex == currentRoot {
            root = nil
            return
        }

        guard let parentIndex = nodes[leafIndex].parent else { return }
        let grandparentIndex = nodes[parentIndex].parent

        // Find sibling
        let siblingIndex: Int
        if nodes[parentIndex].left == leafIndex {
            siblingIndex = nodes[parentIndex].right!
        } else {
            siblingIndex = nodes[parentIndex].left!
        }

        if let grandparent = grandparentIndex {
            // Replace parent with sibling
            if nodes[grandparent].left == parentIndex {
                nodes[grandparent].left = siblingIndex
            } else {
                nodes[grandparent].right = siblingIndex
            }
            nodes[siblingIndex].parent = grandparent

            // Free parent node
            freeNode(parentIndex)

            // Refit ancestors
            refitAncestors(grandparent)
        } else {
            // Parent was root, sibling becomes new root
            root = siblingIndex
            nodes[siblingIndex].parent = nil
            freeNode(parentIndex)
        }
    }

    /// Walks up tree, updating AABBs and heights.
    private mutating func refitAncestors(_ startIndex: Int) {
        var index: Int? = startIndex

        while let current = index {
            guard let left = nodes[current].left,
                  let right = nodes[current].right else {
                index = nodes[current].parent
                continue
            }

            nodes[current].aabb = merge(nodes[left].aabb, nodes[right].aabb)
            nodes[current].height = 1 + max(nodes[left].height, nodes[right].height)

            index = nodes[current].parent
        }
    }

    // MARK: - Statistics

    /// Height of the tree (0 if empty).
    public var height: Int {
        guard let root = root else { return 0 }
        return nodes[root].height
    }

    /// Maximum balance factor in the tree.
    public var maxBalance: Int {
        guard root != nil else { return 0 }

        var maxBal = 0
        for node in nodes {
            guard let left = node.left, let right = node.right else { continue }
            let balance = abs(nodes[left].height - nodes[right].height)
            maxBal = max(maxBal, balance)
        }
        return maxBal
    }
}

// MARK: - AxisAlignedBounds Extension

private extension AxisAlignedBounds {
    /// Checks if this AABB fully contains a point.
    func contains(_ point: SimVec3) -> Bool {
        point.x >= minimum.x && point.x <= maximum.x &&
        point.y >= minimum.y && point.y <= maximum.y &&
        point.z >= minimum.z && point.z <= maximum.z
    }
}
