import Foundation
import NumenCore

// MARK: - Uniform Grid Broad Phase

/// Uniform spatial grid for broad phase collision detection.
///
/// Divides space into cells of uniform size. Objects are assigned to all cells
/// they overlap. Good for scenes with uniformly distributed, similarly-sized objects.
///
/// Complexity:
/// - Insert: O(C) where C = cells object spans
/// - Remove: O(C)
/// - Query: O(C + K) where K = objects in queried cells
/// - Compute pairs: O(N + P) where P = total pairs in all cells
public struct UniformGridBroadPhase: BroadPhase {
    /// Size of each cell in world units.
    public let cellSize: Float

    /// Inverse cell size for fast conversion.
    private let inverseCellSize: Float

    /// Grid cells mapping cell coordinates to proxy IDs.
    private var cells: [CellKey: Set<BroadPhaseProxyID>]

    /// All proxies stored by ID.
    private var proxies: [BroadPhaseProxyID: BroadPhaseProxy]

    /// Mapping from proxy ID to cells it occupies.
    private var proxyCells: [BroadPhaseProxyID: Set<CellKey>]

    public init(cellSize: Float = 2.0) {
        self.cellSize = max(0.1, cellSize)
        self.inverseCellSize = 1.0 / self.cellSize
        self.cells = [:]
        self.proxies = [:]
        self.proxyCells = [:]
    }

    // MARK: - Cell Key

    /// Key for a grid cell.
    private struct CellKey: Hashable {
        let x: Int32
        let y: Int32
        let z: Int32
    }

    /// Converts a world position to cell coordinates.
    private func cellCoordinate(_ value: Float) -> Int32 {
        Int32(floor(value * inverseCellSize))
    }

    /// Returns all cells that an AABB overlaps.
    private func cellsFor(aabb: AxisAlignedBounds) -> [CellKey] {
        let minX = cellCoordinate(aabb.minimum.x)
        let minY = cellCoordinate(aabb.minimum.y)
        let minZ = cellCoordinate(aabb.minimum.z)
        let maxX = cellCoordinate(aabb.maximum.x)
        let maxY = cellCoordinate(aabb.maximum.y)
        let maxZ = cellCoordinate(aabb.maximum.z)

        var result: [CellKey] = []
        result.reserveCapacity(Int((maxX - minX + 1) * (maxY - minY + 1) * (maxZ - minZ + 1)))

        for x in minX...maxX {
            for y in minY...maxY {
                for z in minZ...maxZ {
                    result.append(CellKey(x: x, y: y, z: z))
                }
            }
        }

        return result
    }

    // MARK: - BroadPhase Protocol

    public mutating func insert(_ proxy: BroadPhaseProxy) {
        // Remove existing if present
        remove(proxy.id)

        // Store proxy
        proxies[proxy.id] = proxy

        // Add to all overlapping cells
        let cellKeys = cellsFor(aabb: proxy.aabb)
        var occupiedCells = Set<CellKey>()

        for key in cellKeys {
            cells[key, default: []].insert(proxy.id)
            occupiedCells.insert(key)
        }

        proxyCells[proxy.id] = occupiedCells
    }

    public mutating func remove(_ proxyID: BroadPhaseProxyID) {
        guard let occupiedCells = proxyCells[proxyID] else { return }

        // Remove from all cells
        for key in occupiedCells {
            cells[key]?.remove(proxyID)
            if cells[key]?.isEmpty == true {
                cells.removeValue(forKey: key)
            }
        }

        proxyCells.removeValue(forKey: proxyID)
        proxies.removeValue(forKey: proxyID)
    }

    public mutating func update(_ proxyID: BroadPhaseProxyID, aabb: AxisAlignedBounds) {
        guard var proxy = proxies[proxyID] else { return }

        // Calculate new cells
        let newCellKeys = Set(cellsFor(aabb: aabb))
        let oldCellKeys = proxyCells[proxyID] ?? []

        // Check if cells changed
        if newCellKeys != oldCellKeys {
            // Remove from old cells not in new
            for key in oldCellKeys.subtracting(newCellKeys) {
                cells[key]?.remove(proxyID)
                if cells[key]?.isEmpty == true {
                    cells.removeValue(forKey: key)
                }
            }

            // Add to new cells not in old
            for key in newCellKeys.subtracting(oldCellKeys) {
                cells[key, default: []].insert(proxyID)
            }

            proxyCells[proxyID] = newCellKeys
        }

        // Update AABB
        proxy.aabb = aabb
        proxies[proxyID] = proxy
    }

    public func query(_ aabb: AxisAlignedBounds) -> [BroadPhaseProxyID] {
        var result = Set<BroadPhaseProxyID>()

        let cellKeys = cellsFor(aabb: aabb)
        for key in cellKeys {
            if let proxyIDs = cells[key] {
                for proxyID in proxyIDs {
                    if let proxy = proxies[proxyID],
                       proxy.aabb.intersects(aabb) {
                        result.insert(proxyID)
                    }
                }
            }
        }

        return Array(result)
    }

    public func computePairs() -> [BroadPhasePair] {
        var pairs = Set<BroadPhasePair>()

        // Check each cell for internal pairs
        for (_, proxyIDs) in cells {
            let proxyArray = Array(proxyIDs)
            for i in 0..<proxyArray.count {
                for j in (i + 1)..<proxyArray.count {
                    let idA = proxyArray[i]
                    let idB = proxyArray[j]

                    guard let proxyA = proxies[idA],
                          let proxyB = proxies[idB] else { continue }

                    // Skip static-static pairs
                    if proxyA.isStatic && proxyB.isStatic { continue }

                    // Check collision filter
                    guard proxyA.canCollide(with: proxyB) else { continue }

                    // Check AABB overlap
                    if proxyA.aabb.intersects(proxyB.aabb) {
                        pairs.insert(BroadPhasePair(idA, idB))
                    }
                }
            }
        }

        return Array(pairs)
    }

    public mutating func clear() {
        cells.removeAll()
        proxies.removeAll()
        proxyCells.removeAll()
    }

    public var count: Int { proxies.count }

    // MARK: - Statistics

    /// Number of non-empty cells.
    public var cellCount: Int { cells.count }

    /// Average proxies per cell.
    public var averageProxiesPerCell: Float {
        guard !cells.isEmpty else { return 0 }
        let total = cells.values.reduce(0) { $0 + $1.count }
        return Float(total) / Float(cells.count)
    }
}
