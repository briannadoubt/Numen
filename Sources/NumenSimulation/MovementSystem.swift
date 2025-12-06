import Foundation
import NumenCore

/// Deterministic movement integration and collision resolution for dynamic entities living inside a
/// `WorldState`. The system is intentionally simple but provides well-defined extension points for
/// swept volumes or continuous collision detection in future roadmap items.
public struct MovementSystem: Sendable {
    public var maxCollisionResolutionPasses: Int

    public init(maxCollisionResolutionPasses: Int = 3) {
        self.maxCollisionResolutionPasses = max(1, maxCollisionResolutionPasses)
    }

    /// Advances all dynamic entities by one fixed simulation step, clamping velocity against the
    /// configured profile and reconciling collisions against the world's collision space.
    public mutating func step(world: inout WorldState, deltaTime overrideDelta: SimTime? = nil) {
        let stepDelta = overrideDelta ?? world.parameters.fixedTimeStep
        let deltaSeconds = Float(stepDelta.seconds)
        guard deltaSeconds > 0 else { return }

        let movementParameters = world.parameters.input
        let gravity = world.parameters.gravity
        var motions: [Motion] = []
        motions.reserveCapacity(world.entityCount)

        for entity in world.orderedEntities {
            var state = entity.entityState
            guard state.flags.contains(.isDynamic) else { continue }
            integrate(&state, deltaSeconds: deltaSeconds, gravity: gravity, parameters: movementParameters)
            motions.append(Motion(entityID: entity.id, state: state))
        }

        guard !motions.isEmpty else { return }
        resolveCollisions(for: &motions, in: world.collisionSpace)

        for motion in motions {
            world.modifyEntity(withID: motion.entityID) { entity in
                entity.entityState = motion.state
            }
        }
    }
}

private extension MovementSystem {
    /// Key for per-entity gravity scale attribute.
    static let gravityScaleKey = EntityState.AttributeKey(rawValue: "physics.gravityScale")

    func integrate(
        _ state: inout EntityState,
        deltaSeconds: Float,
        gravity: SimVec3,
        parameters: InputApplication.Parameters
    ) {
        var kinematics = state.kinematics

        // Get per-entity gravity scale (default 1.0 if not set)
        let gravityScale = state.attributes.value(for: Self.gravityScaleKey)?.current ?? 1.0

        // Apply gravity first (gravity is acceleration, not force - mass-independent)
        // velocity += gravity * gravityScale * deltaTime
        var velocity = kinematics.linearVelocity + gravity * gravityScale * deltaSeconds

        // Apply user-defined acceleration
        velocity = velocity + kinematics.linearAcceleration * deltaSeconds

        // Apply time-based damping (exponential decay)
        // damping is the decay rate per second, so we compute the per-frame multiplier
        let damping = SimMath.clamp(kinematics.damping, min: 0, max: 1)
        if damping > 0 {
            // Using exponential decay: v = v * e^(-damping * dt)
            // For small damping values, approximate as: v = v * (1 - damping * dt)
            // But for proper framerate independence, use pow
            let dampingFactor = Foundation.pow(1.0 - damping, deltaSeconds * 60.0)
            velocity = velocity * dampingFactor
        }

        let maxSpeed = kinematics.maxSpeedOverride ?? parameters.maxSpeed
        if maxSpeed > 0 {
            let planar = SimVec3(x: velocity.x, y: 0, z: velocity.z)
                .clampedMagnitude(maxLength: maxSpeed)
            velocity = SimVec3(x: planar.x, y: velocity.y, z: planar.z)
        }

        kinematics.linearVelocity = velocity
        kinematics.linearAcceleration = .zero
        state.transform.position = state.transform.position + velocity * deltaSeconds
        state.kinematics = kinematics
    }

    mutating func resolveCollisions(for motions: inout [Motion], in space: CollisionSpace) {
        let hasAnyBounds = motions.contains { $0.bounds != nil }
        guard hasAnyBounds else { return }

        for _ in 0..<maxCollisionResolutionPasses {
            var resolvedAny = false
            if let worldBounds = space.worldBounds {
                resolvedAny = clampToWorldBounds(&motions, worldBounds: worldBounds) || resolvedAny
            }
            if !space.staticSolids.isEmpty {
                resolvedAny = resolveStaticSolids(&motions, solids: space.staticSolids) || resolvedAny
            }
            resolvedAny = resolveDynamicPairs(&motions) || resolvedAny
            if !resolvedAny { break }
        }
    }

    func clampToWorldBounds(_ motions: inout [Motion], worldBounds: AxisAlignedBounds) -> Bool {
        let tolerance = SimMath.defaultTolerance
        var resolved = false

        for index in motions.indices {
            guard var bounds = motions[index].bounds else { continue }
            let halfExtents = bounds.halfExtents
            var translation = SimVec3.zero

            let minCenterX = worldBounds.minimum.x + halfExtents.x
            let maxCenterX = worldBounds.maximum.x - halfExtents.x
            let clampedCenterX = SimMath.clamp(
                bounds.center.x,
                min: Swift.min(minCenterX, maxCenterX),
                max: Swift.max(minCenterX, maxCenterX)
            )
            translation.x = clampedCenterX - bounds.center.x

            let minCenterY = worldBounds.minimum.y + halfExtents.y
            let maxCenterY = worldBounds.maximum.y - halfExtents.y
            let clampedCenterY = SimMath.clamp(
                bounds.center.y,
                min: Swift.min(minCenterY, maxCenterY),
                max: Swift.max(minCenterY, maxCenterY)
            )
            translation.y = clampedCenterY - bounds.center.y

            let minCenterZ = worldBounds.minimum.z + halfExtents.z
            let maxCenterZ = worldBounds.maximum.z - halfExtents.z
            let clampedCenterZ = SimMath.clamp(
                bounds.center.z,
                min: Swift.min(minCenterZ, maxCenterZ),
                max: Swift.max(minCenterZ, maxCenterZ)
            )
            translation.z = clampedCenterZ - bounds.center.z

            if abs(translation.x) > tolerance || abs(translation.y) > tolerance || abs(translation.z) > tolerance {
                motions[index].translate(by: translation)
                cancelVelocity(&motions[index].state.kinematics.linearVelocity, translation: translation)
                bounds = motions[index].bounds ?? bounds
                resolved = true
            }
        }

        return resolved
    }

    func resolveStaticSolids(_ motions: inout [Motion], solids: [AxisAlignedBounds]) -> Bool {
        var resolved = false
        for index in motions.indices {
            guard motions[index].bounds != nil else { continue }
            for solid in solids {
                while let separation = motions[index].bounds?.separationVector(from: solid) {
                    motions[index].translate(by: separation)
                    cancelVelocity(&motions[index].state.kinematics.linearVelocity, translation: separation)
                    resolved = true
                }
            }
        }
        return resolved
    }

    func resolveDynamicPairs(_ motions: inout [Motion]) -> Bool {
        var resolved = false
        guard motions.count > 1 else { return resolved }

        for lhsIndex in motions.indices {
            guard motions[lhsIndex].bounds != nil else { continue }
            for rhsIndex in (lhsIndex + 1)..<motions.count {
                guard let lhsBounds = motions[lhsIndex].bounds,
                      let rhsBounds = motions[rhsIndex].bounds,
                      let separation = lhsBounds.separationVector(from: rhsBounds) else {
                    continue
                }

                let halfSeparation = separation * 0.5
                motions[lhsIndex].translate(by: halfSeparation)
                motions[rhsIndex].translate(by: halfSeparation * -1)
                cancelVelocity(&motions[lhsIndex].state.kinematics.linearVelocity, translation: halfSeparation)
                cancelVelocity(&motions[rhsIndex].state.kinematics.linearVelocity, translation: halfSeparation)
                resolved = true
            }
        }

        return resolved
    }

    func cancelVelocity(_ velocity: inout SimVec3, translation: SimVec3) {
        let tolerance = SimMath.defaultTolerance
        if abs(translation.x) > tolerance { velocity.x = 0 }
        if abs(translation.y) > tolerance { velocity.y = 0 }
        if abs(translation.z) > tolerance { velocity.z = 0 }
    }
}

private struct Motion {
    let entityID: EntityID
    var state: EntityState
    var bounds: AxisAlignedBounds?

    init(entityID: EntityID, state: EntityState) {
        self.entityID = entityID
        self.state = state
        self.bounds = nil
        refreshBounds()
    }

    mutating func translate(by delta: SimVec3) {
        state.transform.position = state.transform.position + delta
        refreshBounds()
    }

    mutating func refreshBounds() {
        if let collision = state.collision {
            let center = state.transform.position + collision.offset
            bounds = AxisAlignedBounds(center: center, halfExtents: collision.halfExtents)
        } else {
            bounds = nil
        }
    }
}
