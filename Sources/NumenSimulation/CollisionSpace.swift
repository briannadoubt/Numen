import NumenCore

/// Axis-aligned bounds primitive expressed using deterministic math types from `NumenCore`.
@frozen
public struct AxisAlignedBounds: Sendable, Codable, Equatable {
    public var minimum: SimVec3
    public var maximum: SimVec3

    public init(minimum: SimVec3, maximum: SimVec3) {
        self.minimum = SimVec3(
            x: Swift.min(minimum.x, maximum.x),
            y: Swift.min(minimum.y, maximum.y),
            z: Swift.min(minimum.z, maximum.z)
        )
        self.maximum = SimVec3(
            x: Swift.max(minimum.x, maximum.x),
            y: Swift.max(minimum.y, maximum.y),
            z: Swift.max(minimum.z, maximum.z)
        )
    }

    public init(center: SimVec3, halfExtents: SimVec3) {
        let clamped = AxisAlignedBounds.clampedHalfExtents(halfExtents)
        minimum = SimVec3(x: center.x - clamped.x, y: center.y - clamped.y, z: center.z - clamped.z)
        maximum = SimVec3(x: center.x + clamped.x, y: center.y + clamped.y, z: center.z + clamped.z)
    }

    public var center: SimVec3 {
        SimVec3(
            x: (minimum.x + maximum.x) * 0.5,
            y: (minimum.y + maximum.y) * 0.5,
            z: (minimum.z + maximum.z) * 0.5
        )
    }

    public var size: SimVec3 {
        SimVec3(x: maximum.x - minimum.x, y: maximum.y - minimum.y, z: maximum.z - minimum.z)
    }

    public var halfExtents: SimVec3 {
        size * 0.5
    }

    public var isValid: Bool {
        maximum.x >= minimum.x && maximum.y >= minimum.y && maximum.z >= minimum.z
    }

    public func translated(by delta: SimVec3) -> AxisAlignedBounds {
        AxisAlignedBounds(minimum: minimum + delta, maximum: maximum + delta)
    }

    public func withCenter(_ center: SimVec3) -> AxisAlignedBounds {
        AxisAlignedBounds(center: center, halfExtents: halfExtents)
    }

    public func contains(_ point: SimVec3, tolerance: Float = SimMath.defaultTolerance) -> Bool {
        point.x >= minimum.x - tolerance && point.x <= maximum.x + tolerance &&
        point.y >= minimum.y - tolerance && point.y <= maximum.y + tolerance &&
        point.z >= minimum.z - tolerance && point.z <= maximum.z + tolerance
    }

    public func intersects(_ other: AxisAlignedBounds, tolerance: Float = SimMath.defaultTolerance) -> Bool {
        !(other.minimum.x > maximum.x + tolerance ||
          other.maximum.x < minimum.x - tolerance ||
          other.minimum.y > maximum.y + tolerance ||
          other.maximum.y < minimum.y - tolerance ||
          other.minimum.z > maximum.z + tolerance ||
          other.maximum.z < minimum.z - tolerance)
    }

    public func clampedPoint(_ point: SimVec3) -> SimVec3 {
        SimVec3(
            x: SimMath.clamp(point.x, min: minimum.x, max: maximum.x),
            y: SimMath.clamp(point.y, min: minimum.y, max: maximum.y),
            z: SimMath.clamp(point.z, min: minimum.z, max: maximum.z)
        )
    }

    /// Returns the minimum translation vector required to separate two overlapping boxes. The
    /// direction always points away from `other`, moving `self` out of penetration.
    public func separationVector(from other: AxisAlignedBounds) -> SimVec3? {
        guard intersects(other) else { return nil }

        let overlapX = Swift.min(maximum.x, other.maximum.x) - Swift.max(minimum.x, other.minimum.x)
        let overlapY = Swift.min(maximum.y, other.maximum.y) - Swift.max(minimum.y, other.minimum.y)
        let overlapZ = Swift.min(maximum.z, other.maximum.z) - Swift.max(minimum.z, other.minimum.z)

        if overlapX <= 0 || overlapY <= 0 || overlapZ <= 0 {
            return nil
        }

        let centerDelta = center - other.center

        if overlapX <= overlapY && overlapX <= overlapZ {
            let direction = separationDirection(
                centerDelta: centerDelta.x,
                selfMin: minimum.x,
                otherMin: other.minimum.x
            )
            return SimVec3(x: overlapX * direction, y: 0, z: 0)
        } else if overlapY <= overlapX && overlapY <= overlapZ {
            let direction = separationDirection(
                centerDelta: centerDelta.y,
                selfMin: minimum.y,
                otherMin: other.minimum.y
            )
            return SimVec3(x: 0, y: overlapY * direction, z: 0)
        } else {
            let direction = separationDirection(
                centerDelta: centerDelta.z,
                selfMin: minimum.z,
                otherMin: other.minimum.z
            )
            return SimVec3(x: 0, y: 0, z: overlapZ * direction)
        }
    }

    public func expanded(by margin: Float) -> AxisAlignedBounds {
        guard margin > 0 else { return self }
        let delta = SimVec3(x: margin, y: margin, z: margin)
        return AxisAlignedBounds(minimum: minimum - delta, maximum: maximum + delta)
    }

    private static func clampedHalfExtents(_ extents: SimVec3) -> SimVec3 {
        SimVec3(x: max(0, extents.x), y: max(0, extents.y), z: max(0, extents.z))
    }

    private func separationDirection(centerDelta: Float, selfMin: Float, otherMin: Float) -> Float {
        let tolerance = SimMath.defaultTolerance
        if centerDelta > tolerance { return 1 }
        if centerDelta < -tolerance { return -1 }
        if selfMin < otherMin { return -1 }
        if selfMin > otherMin { return 1 }
        return -1
    }
}

/// A static solid with collision bounds and physics properties.
@frozen
public struct StaticSolid: Sendable, Codable, Equatable {
    public var bounds: AxisAlignedBounds
    public var restitution: Float
    public var friction: Float

    /// Default restitution for static solids.
    public static let defaultRestitution: Float = 0.5

    /// Default friction for static solids.
    public static let defaultFriction: Float = 0.5

    public init(
        bounds: AxisAlignedBounds,
        restitution: Float = Self.defaultRestitution,
        friction: Float = Self.defaultFriction
    ) {
        self.bounds = bounds
        self.restitution = max(0, restitution)
        self.friction = SimMath.clamp01(friction)
    }
}

/// Describes the static collision data owned by a `WorldState`. Dynamic entity bounds are derived from
/// `EntityState.Collision` entries at runtime.
@frozen
public struct CollisionSpace: Sendable, Equatable {
    public var worldBounds: AxisAlignedBounds?
    public var worldBoundsRestitution: Float
    public var worldBoundsFriction: Float
    public var staticSolids: [StaticSolid]

    /// Default restitution for world bounds.
    public static let defaultWorldBoundsRestitution: Float = 0.5

    /// Default friction for world bounds.
    public static let defaultWorldBoundsFriction: Float = 0.5

    public init(
        worldBounds: AxisAlignedBounds? = nil,
        worldBoundsRestitution: Float = Self.defaultWorldBoundsRestitution,
        worldBoundsFriction: Float = Self.defaultWorldBoundsFriction,
        staticSolids: [StaticSolid] = []
    ) {
        self.worldBounds = worldBounds
        self.worldBoundsRestitution = max(0, worldBoundsRestitution)
        self.worldBoundsFriction = SimMath.clamp01(worldBoundsFriction)
        self.staticSolids = staticSolids
    }

    public mutating func setWorldBounds(
        _ bounds: AxisAlignedBounds?,
        restitution: Float? = nil,
        friction: Float? = nil
    ) {
        worldBounds = bounds
        if let restitution {
            worldBoundsRestitution = max(0, restitution)
        }
        if let friction {
            worldBoundsFriction = SimMath.clamp01(friction)
        }
    }

    public mutating func setStaticSolids(_ solids: [StaticSolid]) {
        staticSolids = solids
    }

    public mutating func addStaticSolid(_ solid: StaticSolid) {
        staticSolids.append(solid)
    }

    public mutating func addStaticSolid(
        _ bounds: AxisAlignedBounds,
        restitution: Float = StaticSolid.defaultRestitution,
        friction: Float = StaticSolid.defaultFriction
    ) {
        staticSolids.append(StaticSolid(bounds: bounds, restitution: restitution, friction: friction))
    }

    public mutating func removeAllStaticSolids(keepingCapacity: Bool = true) {
        staticSolids.removeAll(keepingCapacity: keepingCapacity)
    }

    public static let empty = CollisionSpace()
}
