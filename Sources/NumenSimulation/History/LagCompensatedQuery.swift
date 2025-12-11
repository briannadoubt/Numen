import Foundation
import NumenCore

// MARK: - LagCompensatedRaycastHit

/// Result of a lag-compensated raycast.
public struct LagCompensatedRaycastHit: Sendable, Equatable {
    /// The entity that was hit.
    public let entityID: EntityID

    /// The hit point in world space.
    public let point: SimVec3

    /// The surface normal at the hit point.
    public let normal: SimVec3

    /// Distance from ray origin to hit point.
    public let distance: Float

    /// The historical tick used for this hit detection.
    public let historicalTick: Tick

    public init(
        entityID: EntityID,
        point: SimVec3,
        normal: SimVec3,
        distance: Float,
        historicalTick: Tick
    ) {
        self.entityID = entityID
        self.point = point
        self.normal = normal
        self.distance = distance
        self.historicalTick = historicalTick
    }
}

// MARK: - CollisionFilter

/// Filter for collision queries.
public struct CollisionFilter: Sendable, Equatable {
    /// Entity IDs to include (empty means include all).
    public var includeEntities: Set<EntityID>

    /// Entity IDs to exclude.
    public var excludeEntities: Set<EntityID>

    /// Whether to include static geometry.
    public var includeStatic: Bool

    /// Creates a collision filter.
    public init(
        includeEntities: Set<EntityID> = [],
        excludeEntities: Set<EntityID> = [],
        includeStatic: Bool = true
    ) {
        self.includeEntities = includeEntities
        self.excludeEntities = excludeEntities
        self.includeStatic = includeStatic
    }

    /// Filter that includes all entities except the specified ones.
    public static func excluding(_ entities: Set<EntityID>) -> CollisionFilter {
        CollisionFilter(excludeEntities: entities)
    }

    /// Filter that only includes specified entities.
    public static func including(_ entities: Set<EntityID>) -> CollisionFilter {
        CollisionFilter(includeEntities: entities, includeStatic: false)
    }

    /// Filter that includes everything.
    public static let all = CollisionFilter()

    /// Filter that excludes static geometry.
    public static let dynamicOnly = CollisionFilter(includeStatic: false)

    /// Returns whether an entity passes this filter.
    public func allows(_ entityID: EntityID) -> Bool {
        if excludeEntities.contains(entityID) {
            return false
        }
        if !includeEntities.isEmpty && !includeEntities.contains(entityID) {
            return false
        }
        return true
    }
}

// MARK: - LagCompensatedQuery

/// Provides lag-compensated collision queries against historical world state.
///
/// ## Usage
/// ```swift
/// let query = LagCompensatedQuery(history: worldStateHistory)
///
/// // Raycast against historical positions
/// let filter = CollisionFilter.excluding([shooterID])
/// if let hit = query.raycast(
///     from: shooterPosition,
///     direction: aimDirection,
///     maxDistance: 100,
///     at: clientTick,
///     filter: filter
/// ) {
///     applyDamage(to: hit.entityID)
/// }
/// ```
public struct LagCompensatedQuery: Sendable {
    /// The underlying world state history.
    private let history: WorldStateHistory

    /// Default collision bounds radius for entities without explicit bounds.
    public static let defaultCollisionRadius: Float = 0.5

    /// Creates a lag-compensated query from world state history.
    public init(history: WorldStateHistory) {
        self.history = history
    }

    // MARK: - Raycast

    /// Performs a raycast against historical world state.
    ///
    /// - Parameters:
    ///   - origin: Ray origin in world space
    ///   - direction: Ray direction (will be normalized)
    ///   - maxDistance: Maximum raycast distance
    ///   - tick: Historical tick to query against
    ///   - filter: Collision filter
    /// - Returns: The closest hit, or nil if no hit
    public func raycast(
        from origin: SimVec3,
        direction: SimVec3,
        maxDistance: Float,
        at tick: Tick,
        filter: CollisionFilter = .all
    ) -> LagCompensatedRaycastHit? {
        guard let state = history.worldState(at: tick) else {
            return nil
        }

        return raycastAgainstState(
            state,
            from: origin,
            direction: direction,
            maxDistance: maxDistance,
            tick: tick,
            filter: filter
        )
    }

    /// Performs a raycast against a given world state.
    private func raycastAgainstState(
        _ state: WorldState,
        from origin: SimVec3,
        direction: SimVec3,
        maxDistance: Float,
        tick: Tick,
        filter: CollisionFilter
    ) -> LagCompensatedRaycastHit? {
        let normalizedDir = direction.normalized()
        var closestHit: LagCompensatedRaycastHit?
        var closestDistance: Float = maxDistance

        // Check all entities in the state
        for entity in state.orderedEntities {
            let entityID = entity.entityState.id
            guard filter.allows(entityID) else { continue }

            let entityPos = entity.entityState.transform.position

            // Simple sphere collision - find closest point on ray to entity center
            let toEntity = entityPos - origin
            let projection = toEntity.dot(normalizedDir)

            // Entity is behind ray or too far
            if projection < 0 || projection > closestDistance { continue }

            // Calculate closest point on ray to entity center
            let closestPoint = origin + normalizedDir * projection
            let distance = entityPos.subtracting(closestPoint).length

            // Check if within collision radius
            let radius = collisionRadius(for: entity.entityState)
            if distance < radius && projection < closestDistance {
                closestDistance = projection

                // Calculate hit point and normal
                let hitPoint = origin + normalizedDir * projection
                let normal = (hitPoint - entityPos).normalized()

                closestHit = LagCompensatedRaycastHit(
                    entityID: entityID,
                    point: hitPoint,
                    normal: normal,
                    distance: projection,
                    historicalTick: tick
                )
            }
        }

        // Check static geometry if filter allows
        if filter.includeStatic {
            if let staticHit = raycastStaticGeometry(
                state,
                from: origin,
                direction: normalizedDir,
                maxDistance: closestDistance,
                tick: tick
            ) {
                // Static hit is closer
                closestHit = staticHit
            }
        }

        return closestHit
    }

    /// Performs raycast against static geometry.
    private func raycastStaticGeometry(
        _ state: WorldState,
        from origin: SimVec3,
        direction: SimVec3,
        maxDistance: Float,
        tick: Tick
    ) -> LagCompensatedRaycastHit? {
        var closestHit: LagCompensatedRaycastHit?
        var closestDistance = maxDistance

        for solid in state.collisionSpace.staticSolids {
            if let hit = raycastAABB(
                origin: origin,
                direction: direction,
                bounds: solid.bounds,
                maxDistance: closestDistance
            ) {
                if hit.distance < closestDistance {
                    closestDistance = hit.distance
                    closestHit = LagCompensatedRaycastHit(
                        entityID: .invalid,  // Static geometry has no entity
                        point: hit.point,
                        normal: hit.normal,
                        distance: hit.distance,
                        historicalTick: tick
                    )
                }
            }
        }

        return closestHit
    }

    /// Raycast against an axis-aligned bounding box.
    private func raycastAABB(
        origin: SimVec3,
        direction: SimVec3,
        bounds: AxisAlignedBounds,
        maxDistance: Float
    ) -> (point: SimVec3, normal: SimVec3, distance: Float)? {
        // Slab method for AABB ray intersection
        var tMin: Float = 0
        var tMax: Float = maxDistance
        var hitNormal = SimVec3.zero

        // X axis
        if abs(direction.x) < 0.0001 {
            if origin.x < bounds.minimum.x || origin.x > bounds.maximum.x {
                return nil
            }
        } else {
            let invD = 1.0 / direction.x
            var t0 = (bounds.minimum.x - origin.x) * invD
            var t1 = (bounds.maximum.x - origin.x) * invD
            var normal = SimVec3(x: -1, y: 0, z: 0)
            if invD < 0 {
                swap(&t0, &t1)
                normal.x = 1
            }
            if t0 > tMin {
                tMin = t0
                hitNormal = normal
            }
            tMax = min(tMax, t1)
            if tMin > tMax { return nil }
        }

        // Y axis
        if abs(direction.y) < 0.0001 {
            if origin.y < bounds.minimum.y || origin.y > bounds.maximum.y {
                return nil
            }
        } else {
            let invD = 1.0 / direction.y
            var t0 = (bounds.minimum.y - origin.y) * invD
            var t1 = (bounds.maximum.y - origin.y) * invD
            var normal = SimVec3(x: 0, y: -1, z: 0)
            if invD < 0 {
                swap(&t0, &t1)
                normal.y = 1
            }
            if t0 > tMin {
                tMin = t0
                hitNormal = normal
            }
            tMax = min(tMax, t1)
            if tMin > tMax { return nil }
        }

        // Z axis
        if abs(direction.z) < 0.0001 {
            if origin.z < bounds.minimum.z || origin.z > bounds.maximum.z {
                return nil
            }
        } else {
            let invD = 1.0 / direction.z
            var t0 = (bounds.minimum.z - origin.z) * invD
            var t1 = (bounds.maximum.z - origin.z) * invD
            var normal = SimVec3(x: 0, y: 0, z: -1)
            if invD < 0 {
                swap(&t0, &t1)
                normal.z = 1
            }
            if t0 > tMin {
                tMin = t0
                hitNormal = normal
            }
            tMax = min(tMax, t1)
            if tMin > tMax { return nil }
        }

        let hitPoint = origin + direction * tMin
        return (hitPoint, hitNormal, tMin)
    }

    // MARK: - Overlap Queries

    /// Performs a sphere overlap query against historical world state.
    ///
    /// - Parameters:
    ///   - center: Sphere center in world space
    ///   - radius: Sphere radius
    ///   - tick: Historical tick to query against
    ///   - filter: Collision filter
    /// - Returns: Array of entity IDs overlapping the sphere
    public func overlapSphere(
        center: SimVec3,
        radius: Float,
        at tick: Tick,
        filter: CollisionFilter = .all
    ) -> [EntityID] {
        guard let state = history.worldState(at: tick) else {
            return []
        }

        var results: [EntityID] = []

        for entity in state.orderedEntities {
            let entityID = entity.entityState.id
            guard filter.allows(entityID) else { continue }

            let entityPos = entity.entityState.transform.position
            let delta = entityPos.subtracting(center)
            let distance = delta.length
            let entityRadius = collisionRadius(for: entity.entityState)

            if distance < radius + entityRadius {
                results.append(entityID)
            }
        }

        return results
    }

    /// Performs a box overlap query against historical world state.
    ///
    /// - Parameters:
    ///   - center: Box center in world space
    ///   - halfExtents: Box half-extents
    ///   - tick: Historical tick to query against
    ///   - filter: Collision filter
    /// - Returns: Array of entity IDs overlapping the box
    public func overlapBox(
        center: SimVec3,
        halfExtents: SimVec3,
        at tick: Tick,
        filter: CollisionFilter = .all
    ) -> [EntityID] {
        guard let state = history.worldState(at: tick) else {
            return []
        }

        let queryBounds = AxisAlignedBounds(center: center, halfExtents: halfExtents)
        var results: [EntityID] = []

        for entity in state.orderedEntities {
            let entityID = entity.entityState.id
            guard filter.allows(entityID) else { continue }

            let entityPos = entity.entityState.transform.position
            let entityRadius = collisionRadius(for: entity.entityState)
            let entityBounds = AxisAlignedBounds(
                center: entityPos,
                halfExtents: SimVec3(x: entityRadius, y: entityRadius, z: entityRadius)
            )

            if queryBounds.intersects(entityBounds) {
                results.append(entityID)
            }
        }

        return results
    }

    // MARK: - Helpers

    /// Returns the collision radius for an entity.
    private func collisionRadius(for entity: EntityState) -> Float {
        // Check if entity has explicit collision component
        // For now, use default radius
        Self.defaultCollisionRadius
    }

    // MARK: - Availability

    /// Returns whether the specified tick is available in history.
    public func isAvailable(tick: Tick) -> Bool {
        history.contains(tick: tick)
    }

    /// Returns the range of ticks available for queries.
    public var availableTickRange: ClosedRange<Tick>? {
        history.tickRange
    }
}
