import Foundation
import NumenCore

/// Deterministic movement integration and collision resolution for dynamic entities living inside a
/// `WorldState`. Supports continuous collision detection (CCD) for fast-moving objects to prevent
/// tunneling through thin geometry.
public struct MovementSystem: Sendable {
    public var maxCollisionResolutionPasses: Int

    /// Whether continuous collision detection is enabled globally.
    public var ccdEnabled: Bool

    /// Constraint solver for physics joints.
    public var constraintSolver: ConstraintSolver

    // MARK: - Reusable buffers (reduce per-tick allocations)

    /// Reusable motion array - cleared and reused each tick to avoid allocations.
    private var motionBuffer: [Motion] = []
    /// Reusable collision pairs set - cleared and reused each tick.
    private var pairBuffer: Set<WorldState.CollisionPair> = []
    /// Reusable collision details dictionary - cleared and reused each tick.
    private var detailBuffer: [WorldState.CollisionPair: CollisionDetail] = [:]
    /// Reusable ground contacts dictionary - cleared and reused each tick.
    private var groundBuffer: [EntityID: GroundContact] = [:]
    /// Reusable buffer for sweep-and-prune broad phase - stores (motionIndex, minX, maxX).
    private var sweepBuffer: [(index: Int, minX: Float, maxX: Float)] = []
    /// Reusable active list for sweep-and-prune.
    private var sweepActiveIndices: [Int] = []

    public init(maxCollisionResolutionPasses: Int = 3, ccdEnabled: Bool = true) {
        self.maxCollisionResolutionPasses = max(1, maxCollisionResolutionPasses)
        self.ccdEnabled = ccdEnabled
        self.constraintSolver = ConstraintSolver()
    }

    /// Advances all dynamic entities by one fixed simulation step, clamping velocity against the
    /// configured profile and reconciling collisions against the world's collision space.
    public mutating func step(world: inout WorldState, deltaTime overrideDelta: SimTime? = nil) {
        let stepDelta = overrideDelta ?? world.parameters.fixedTimeStep
        let deltaSeconds = Float(stepDelta.seconds)
        guard deltaSeconds > 0 else { return }

        // Apply attribute regeneration for all entities
        applyAttributeRegeneration(world: &world, deltaSeconds: deltaSeconds)

        let movementParameters = world.parameters.input
        let gravity = world.parameters.gravity
        let groundThreshold = world.parameters.groundThresholdCosine

        // Swap buffers to local variables, work on locals, then swap back.
        // This avoids per-tick allocations while satisfying Swift's exclusivity rules.
        var motions = motionBuffer
        motions.removeAll(keepingCapacity: true)
        motions.reserveCapacity(world.entityCount)

        for entity in world.orderedEntities {
            var state = entity.entityState
            guard state.flags.contains(.isDynamic) else { continue }
            // Store previous ground state before clearing
            let wasGrounded = state.kinematics.isGrounded
            let previousGroundNormal = state.kinematics.groundNormal
            let previousGroundEntityID = state.kinematics.groundEntityID
            // Clear ground state - will be recomputed after collision resolution
            state.kinematics.isGrounded = false
            state.kinematics.groundNormal = nil
            state.kinematics.groundEntityID = nil
            integrate(&state, deltaSeconds: deltaSeconds, gravity: gravity, parameters: movementParameters)
            motions.append(Motion(
                entityID: entity.id,
                state: state,
                wasGrounded: wasGrounded,
                previousGroundNormal: previousGroundNormal,
                previousGroundEntityID: previousGroundEntityID,
                preCollisionVelocity: state.kinematics.linearVelocity
            ))
        }

        guard !motions.isEmpty else {
            motionBuffer = motions // preserve capacity
            return
        }

        // Solve physics constraints (joints)
        if !world.constraints.isEmpty {
            solveConstraints(for: &motions, constraints: world.constraints, deltaTime: deltaSeconds)
        }

        // Perform CCD for fast-moving rigid bodies
        if ccdEnabled {
            performContinuousCollisionDetection(
                for: &motions,
                in: world.collisionSpace,
                deltaTime: deltaSeconds
            )
        }

        // Swap collision buffers to local variables
        var currentPairs = pairBuffer
        var collisionDetails = detailBuffer
        var groundContacts = groundBuffer
        currentPairs.removeAll(keepingCapacity: true)
        collisionDetails.removeAll(keepingCapacity: true)
        groundContacts.removeAll(keepingCapacity: true)

        // Resolve collisions and collect current collision pairs + ground contacts
        resolveCollisions(
            for: &motions,
            in: world.collisionSpace,
            groundThreshold: groundThreshold,
            currentPairs: &currentPairs,
            collisionDetails: &collisionDetails,
            groundContacts: &groundContacts
        )

        // Apply ground state to motions and update character controller state
        for index in motions.indices {
            let isGrounded: Bool
            let groundNormal: SimVec3?

            if let contact = groundContacts[motions[index].entityID] {
                motions[index].state.kinematics.isGrounded = true
                motions[index].state.kinematics.groundNormal = contact.normal
                motions[index].state.kinematics.groundEntityID = contact.entityID
                isGrounded = true
                groundNormal = contact.normal
            } else {
                isGrounded = false
                groundNormal = nil
            }

            // Update character controller movement state based on ground detection
            if motions[index].state.characterController != nil {
                motions[index].state.characterController?.updateState(
                    isGrounded: isGrounded,
                    groundNormal: groundNormal
                )
            }
        }

        // Write back entity states and generate ground events
        for motion in motions {
            world.modifyEntity(withID: motion.entityID) { entity in
                entity.entityState = motion.state
            }

            // Generate grounded/airborne events based on state transition
            let isGroundedNow = motion.state.kinematics.isGrounded
            if isGroundedNow && !motion.wasGrounded {
                // Transitioned to grounded
                let event = WorldState.GroundedEvent(
                    entity: motion.entityID,
                    groundNormal: motion.state.kinematics.groundNormal ?? SimVec3(x: 0, y: 1, z: 0),
                    groundEntityID: motion.state.kinematics.groundEntityID,
                    impactVelocity: motion.preCollisionVelocity
                )
                world.enqueueEvent(.grounded(event))
            } else if !isGroundedNow && motion.wasGrounded {
                // Transitioned to airborne
                let event = WorldState.AirborneEvent(
                    entity: motion.entityID,
                    lastGroundNormal: motion.previousGroundNormal ?? SimVec3(x: 0, y: 1, z: 0),
                    lastGroundEntityID: motion.previousGroundEntityID
                )
                world.enqueueEvent(.airborne(event))
            }
        }

        // Generate collision events by comparing with previous tick's pairs
        generateCollisionEvents(
            world: &world,
            previousPairs: world.activeCollisionPairs,
            currentPairs: currentPairs,
            details: collisionDetails
        )

        // Update active pairs for next tick
        world.activeCollisionPairs = currentPairs

        // Swap buffers back to preserve capacity for next tick
        motionBuffer = motions
        pairBuffer = currentPairs
        detailBuffer = collisionDetails
        groundBuffer = groundContacts
    }
}

/// Stores ground contact information for an entity.
struct GroundContact {
    let normal: SimVec3
    let entityID: EntityID?
}

/// Stores collision contact information for event generation.
struct CollisionDetail {
    let contactPoint: SimVec3
    let contactNormal: SimVec3
    let relativeVelocity: SimVec3
    let isTrigger: Bool
}

private extension MovementSystem {
    /// Key for per-entity gravity scale attribute.
    static let gravityScaleKey = EntityState.AttributeKey(rawValue: "physics.gravityScale")

    /// Applies regeneration to all entity attributes based on their regenPerSecond value.
    /// This is called once per tick to deterministically update attribute values.
    func applyAttributeRegeneration(world: inout WorldState, deltaSeconds: Float) {
        guard deltaSeconds > 0 else { return }

        for entity in world.orderedEntities {
            var state = entity.entityState
            var modified = false

            for entry in state.attributes {
                let regen = entry.value.regenPerSecond
                guard regen != 0 else { continue }

                let delta = regen * deltaSeconds
                let newValue = entry.value.current + delta
                // Clamping is handled by upsertValue
                state.attributes.modifyValue(for: entry.key) { attr in
                    attr.current = newValue
                }
                modified = true
            }

            if modified {
                world.modifyEntity(withID: entity.id) { mutableEntity in
                    mutableEntity.entityState = state
                }
            }
        }
    }

    /// Solves physics constraints (joints) between entities.
    mutating func solveConstraints(
        for motions: inout [Motion],
        constraints: [AnyConstraint],
        deltaTime: Float
    ) {
        guard !constraints.isEmpty else { return }

        // Build solver bodies from motions
        var solverBodies: [EntityID: SolverBody] = [:]
        for motion in motions {
            let rigidBody = motion.state.rigidBody ?? RigidBody(mass: 1.0)
            let solverBody = SolverBody.from(
                entityID: motion.entityID,
                transform: motion.state.transform,
                velocity: motion.state.kinematics.linearVelocity,
                rigidBody: rigidBody,
                orientation: motion.state.orientation ?? .identity
            )
            solverBodies[motion.entityID] = solverBody
        }

        // Convert AnyConstraint to [any Constraint] for the solver
        let jointConstraints: [any Constraint] = constraints

        // Empty contact constraints (collisions handled separately)
        var contactConstraints: [ContactConstraint] = []

        // Solve constraints
        constraintSolver.solve(
            bodies: &solverBodies,
            contactConstraints: &contactConstraints,
            jointConstraints: jointConstraints,
            deltaTime: deltaTime
        )

        // Apply solver results back to motions
        for index in motions.indices {
            if let solverBody = solverBodies[motions[index].entityID] {
                motions[index].state.transform = solverBody.transform
                motions[index].state.kinematics.linearVelocity = solverBody.velocity
                if motions[index].state.rigidBody != nil {
                    motions[index].state.rigidBody?.angularVelocity = solverBody.angularVelocity
                }
                motions[index].refreshBounds()
            }
        }
    }

    func integrate(
        _ state: inout EntityState,
        deltaSeconds: Float,
        gravity: SimVec3,
        parameters: InputApplication.Parameters
    ) {
        // Use character controller integration if present
        if state.characterController != nil {
            integrateCharacterController(&state, deltaSeconds: deltaSeconds, gravity: gravity, parameters: parameters)
            return
        }

        // Use rigid body integration if present
        if state.rigidBody != nil {
            integrateRigidBody(&state, deltaSeconds: deltaSeconds, gravity: gravity, parameters: parameters)
            return
        }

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
            // Using exponential decay: v = v * e^(-k * dt)
            // We use exp(-damping * dt) for framerate-independent decay
            // damping=1 means ~63% reduction per second, damping=5 means ~99% reduction per second
            let dampingFactor = Foundation.exp(Double(-damping * deltaSeconds))
            velocity = velocity * Float(dampingFactor)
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

    /// Integrates movement for entities with a rigid body component.
    /// Uses force accumulation with F = ma for linear, τ = Iα for angular.
    func integrateRigidBody(
        _ state: inout EntityState,
        deltaSeconds: Float,
        gravity: SimVec3,
        parameters: InputApplication.Parameters
    ) {
        guard var rigidBody = state.rigidBody else { return }
        var kinematics = state.kinematics

        // Sleeping bodies skip integration entirely
        if rigidBody.isSleeping {
            // Clear any accumulated forces (shouldn't have any, but be safe)
            rigidBody.clearAll()
            state.rigidBody = rigidBody
            return
        }

        // Kinematic bodies don't respond to forces
        if rigidBody.isKinematic {
            // Just apply user-defined acceleration directly
            var velocity = kinematics.linearVelocity + kinematics.linearAcceleration * deltaSeconds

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
            rigidBody.clearAll()
            state.rigidBody = rigidBody
            return
        }

        // ==================== LINEAR DYNAMICS ====================

        // Add gravity as a force (F = m * g)
        if rigidBody.useGravity {
            let gravityForce = gravity * rigidBody.mass * rigidBody.gravityScale
            rigidBody.addForce(gravityForce)
        }

        // Add drag force based on current velocity
        let dragForce = rigidBody.calculateDragForce(velocity: kinematics.linearVelocity)
        rigidBody.addForce(dragForce)

        // Compute acceleration from accumulated forces: a = F / m
        let acceleration = rigidBody.computeAcceleration()

        // Apply acceleration to velocity: v += a * dt
        var velocity = kinematics.linearVelocity + acceleration * deltaSeconds

        // Apply user-defined acceleration (from Kinematics)
        velocity = velocity + kinematics.linearAcceleration * deltaSeconds

        // Apply pending impulses: v += impulse / m
        let impulseVelocityDelta = rigidBody.computeImpulseVelocityDelta()
        velocity = velocity + impulseVelocityDelta

        // Apply kinematics damping if set (exponential decay for framerate independence)
        let damping = SimMath.clamp(kinematics.damping, min: 0, max: 1)
        if damping > 0 {
            // Use exponential decay: v = v * e^(-k * dt) for framerate-independent damping
            let dampingFactor = Float(Foundation.exp(Double(-damping * deltaSeconds)))
            velocity = velocity * dampingFactor
        }

        // Clamp planar speed
        let maxSpeed = kinematics.maxSpeedOverride ?? parameters.maxSpeed
        if maxSpeed > 0 {
            let planar = SimVec3(x: velocity.x, y: 0, z: velocity.z)
                .clampedMagnitude(maxLength: maxSpeed)
            velocity = SimVec3(x: planar.x, y: velocity.y, z: planar.z)
        }

        // Update linear state
        kinematics.linearVelocity = velocity
        kinematics.linearAcceleration = .zero
        state.transform.position = state.transform.position + velocity * deltaSeconds

        // ==================== ANGULAR DYNAMICS ====================

        // Add angular drag torque
        let angularDragTorque = rigidBody.calculateAngularDragTorque(angularVelocity: rigidBody.angularVelocity)
        rigidBody.addTorque(angularDragTorque)

        // Compute angular acceleration from accumulated torque: α = τ / I
        let angularAcceleration = rigidBody.computeAngularAcceleration()

        // Apply angular acceleration: ω += α * dt
        var angularVelocity = rigidBody.angularVelocity + angularAcceleration * deltaSeconds

        // Apply pending angular impulses: ω += L / I
        let angularImpulseVelocityDelta = rigidBody.computeAngularImpulseVelocityDelta()
        angularVelocity = angularVelocity + angularImpulseVelocityDelta

        // Apply freeze rotation constraints
        angularVelocity = rigidBody.applyFreezeConstraints(to: angularVelocity)

        // Update angular velocity in rigid body
        rigidBody.angularVelocity = angularVelocity

        // Integrate orientation using quaternion math
        if angularVelocity.x != 0 || angularVelocity.y != 0 || angularVelocity.z != 0 {
            // Get or initialize orientation
            let currentOrientation = state.orientation ?? SimQuaternion(simAngle: state.transform.rotation)
            let newOrientation = currentOrientation.integrated(angularVelocity: angularVelocity, deltaTime: deltaSeconds)
            state.orientation = newOrientation

            // Sync yaw back to transform.rotation for compatibility
            let euler = newOrientation.eulerAngles
            state.transform.rotation = SimAngle(radians: euler.y)
        }

        // Update state
        state.kinematics = kinematics

        // Clear forces and impulses after integration
        rigidBody.clearAll()
        state.rigidBody = rigidBody
    }

    /// Key for per-entity friction attribute.
    static let frictionKey = EntityState.AttributeKey(rawValue: "physics.friction")

    /// Integrate movement for entities with a character controller.
    /// Uses acceleration-based movement toward target velocity.
    func integrateCharacterController(
        _ state: inout EntityState,
        deltaSeconds: Float,
        gravity: SimVec3,
        parameters: InputApplication.Parameters
    ) {
        guard var controller = state.characterController else { return }
        var kinematics = state.kinematics

        // Update character controller's target velocity from input
        controller.updateTargetVelocity()

        // Get per-entity gravity scale (default 1.0 if not set)
        let gravityScale = state.attributes.value(for: Self.gravityScaleKey)?.current ?? 1.0
        let gravityMagnitude = abs(gravity.y)

        // Process jump input before movement
        controller.processJump(
            deltaTime: deltaSeconds,
            gravityMagnitude: gravityMagnitude,
            currentVerticalVelocity: kinematics.linearVelocity.y
        )

        // Apply gravity to vertical velocity with fall multiplier
        var velocity = kinematics.linearVelocity

        // Handle sliding state - apply slide velocity instead of normal gravity
        if controller.state == .sliding {
            let friction = state.attributes.value(for: Self.frictionKey)?.current ?? 0.5
            let slideVelocity = controller.calculateSlideVelocity(
                gravity: gravity * gravityScale,
                friction: friction,
                deltaTime: deltaSeconds
            )
            velocity = velocity + slideVelocity

            // Limit control input when sliding
            // (handled by controlMultiplier in effectiveAcceleration)
        } else {
            // Normal gravity application
            let fallMultiplier = controller.getGravityMultiplier(currentVerticalVelocity: velocity.y)
            velocity.y += gravity.y * gravityScale * fallMultiplier * deltaSeconds
        }

        // Apply jump velocity if a jump was executed
        if controller.jumpExecutedThisFrame {
            // Jump replaces vertical velocity (don't add to it)
            velocity.y = controller.jumpVelocity.y
            // Apply horizontal component for wall jumps
            if controller.jumpVelocity.x != 0 || controller.jumpVelocity.z != 0 {
                velocity.x += controller.jumpVelocity.x
                velocity.z += controller.jumpVelocity.z
            }
        } else if controller.jumpVelocity.y != 0 {
            // Variable jump cut - add the delta
            velocity.y += controller.jumpVelocity.y
        }

        // Handle wall sliding velocity cap
        if controller.state == .wallSliding && velocity.y < controller.wallSlideMaxFallSpeed {
            velocity.y = controller.wallSlideMaxFallSpeed
        }

        // Get current horizontal velocity
        let currentHorizontal = SimVec3(x: velocity.x, y: 0, z: velocity.z)
        let targetHorizontal = controller.targetVelocity

        // Calculate horizontal velocity change using acceleration/deceleration
        var newHorizontal: SimVec3
        if targetHorizontal.x == 0 && targetHorizontal.z == 0 {
            // Decelerating to stop
            let decel = controller.effectiveDeceleration * deltaSeconds
            let currentSpeed = currentHorizontal.length
            if currentSpeed <= decel {
                newHorizontal = .zero
            } else {
                let direction = currentHorizontal * (1.0 / currentSpeed)
                newHorizontal = direction * (currentSpeed - decel)
            }
        } else {
            // Accelerating toward target
            let delta = targetHorizontal - currentHorizontal
            let deltaLength = delta.length
            let maxChange = controller.effectiveAcceleration * deltaSeconds

            if deltaLength <= maxChange {
                newHorizontal = targetHorizontal
            } else {
                let direction = delta * (1.0 / deltaLength)
                newHorizontal = currentHorizontal + direction * maxChange
            }
        }

        // Project horizontal movement onto slope when grounded on a slope
        if controller.state == .grounded, let groundNormal = controller.groundNormal {
            let projected = controller.projectVelocityOntoSlope(newHorizontal, groundNormal: groundNormal)
            // Use the projected velocity (includes Y component for slope movement)
            velocity = SimVec3(x: projected.x, y: velocity.y + projected.y, z: projected.z)
        } else {
            // Combine horizontal and current vertical velocity
            velocity = SimVec3(x: newHorizontal.x, y: velocity.y, z: newHorizontal.z)
        }

        // Clamp horizontal speed to configured max
        let maxSpeed = controller.isSprinting
            ? controller.parameters.runSpeed
            : controller.parameters.walkSpeed
        let planar = SimVec3(x: velocity.x, y: 0, z: velocity.z)
            .clampedMagnitude(maxLength: maxSpeed)
        velocity = SimVec3(x: planar.x, y: velocity.y, z: planar.z)

        // Update entity rotation to face movement direction
        if controller.parameters.turnSpeed > 0 && (controller.targetVelocity.x != 0 || controller.targetVelocity.z != 0) {
            let currentYaw = state.transform.rotation.radians
            let targetYaw = controller.targetYaw
            let maxTurn = controller.parameters.turnSpeed * deltaSeconds
            let newYaw = SimMath.moveTowardAngle(currentYaw, targetYaw, maxDelta: maxTurn)
            state.transform.rotation = SimAngle(radians: newYaw)
        }

        // Update ground snap state for collision resolution
        controller.updateGroundSnapState(verticalVelocity: velocity.y)

        // Update kinematics
        kinematics.linearVelocity = velocity
        kinematics.linearAcceleration = .zero
        state.transform.position = state.transform.position + velocity * deltaSeconds
        state.kinematics = kinematics
        state.characterController = controller
    }

    // MARK: - Continuous Collision Detection

    /// Performs continuous collision detection for fast-moving rigid bodies.
    /// This prevents tunneling through thin geometry by detecting collisions
    /// along the motion path and adjusting positions accordingly.
    func performContinuousCollisionDetection(
        for motions: inout [Motion],
        in space: CollisionSpace,
        deltaTime: Float
    ) {
        for index in motions.indices {
            guard let rigidBody = motions[index].state.rigidBody,
                  rigidBody.ccd.mode != .none,
                  let bounds = motions[index].bounds else {
                continue
            }

            let velocity = motions[index].state.kinematics.linearVelocity
            let boundingRadius = max(bounds.halfExtents.x, max(bounds.halfExtents.y, bounds.halfExtents.z))

            // Check if this entity needs CCD
            guard ContinuousCollision.needsCCD(
                velocity: velocity,
                config: rigidBody.ccd,
                boundingRadius: boundingRadius,
                deltaTime: deltaTime
            ) else {
                continue
            }

            // Use substepping for speculative mode, simple sweep for sweep mode
            switch rigidBody.ccd.mode {
            case .none:
                continue

            case .sweep:
                // Simple sweep: find earliest collision and stop there
                if let collision = ContinuousCollision.sweepAgainstSolids(
                    bounds: bounds,
                    velocity: velocity,
                    entityID: motions[index].entityID,
                    solids: space.staticSolids,
                    deltaTime: deltaTime
                ) {
                    // Move to collision point
                    let safeTime = max(0, collision.timeOfImpact * deltaTime - rigidBody.ccd.skinWidth / max(velocity.length, 0.001))

                    // Reset position to pre-integration, then move to safe position
                    // Since integration already moved us, we need to correct
                    let displacement = velocity * deltaTime
                    let safeDisplacement = velocity * safeTime
                    let correction = safeDisplacement - displacement
                    motions[index].translate(by: correction)

                    // Reflect velocity
                    let normalVelocity = velocity.dot(collision.normal) * collision.normal
                    let tangentVelocity = velocity - normalVelocity
                    let restitution = motions[index].restitution
                    motions[index].state.kinematics.linearVelocity = tangentVelocity - normalVelocity * restitution
                }

            case .speculative:
                // Full substepping with multiple collision handling
                let restitution = motions[index].restitution

                // We need to work with pre-integration position for substepping
                // Since integration already happened, we compute backward
                let postIntegrationPosition = motions[index].state.transform.position
                let preIntegrationPosition = postIntegrationPosition - velocity * deltaTime
                let preIntegrationBounds = AxisAlignedBounds(
                    center: preIntegrationPosition + (motions[index].state.collision?.offset ?? .zero),
                    halfExtents: bounds.halfExtents
                )

                let result = ContinuousCollision.performSubstepping(
                    position: preIntegrationPosition,
                    velocity: velocity,
                    bounds: preIntegrationBounds,
                    entityID: motions[index].entityID,
                    solids: space.staticSolids,
                    config: rigidBody.ccd,
                    deltaTime: deltaTime,
                    restitution: restitution
                )

                // Apply result
                motions[index].state.transform.position = result.position
                motions[index].state.kinematics.linearVelocity = result.velocity
                motions[index].refreshBounds()
            }
        }
    }

    mutating func resolveCollisions(
        for motions: inout [Motion],
        in space: CollisionSpace,
        groundThreshold: Float,
        currentPairs: inout Set<WorldState.CollisionPair>,
        collisionDetails: inout [WorldState.CollisionPair: CollisionDetail],
        groundContacts: inout [EntityID: GroundContact]
    ) {
        let hasAnyBounds = motions.contains { $0.bounds != nil }
        guard hasAnyBounds else { return }

        for _ in 0..<maxCollisionResolutionPasses {
            var resolvedAny = false
            if let worldBounds = space.worldBounds {
                resolvedAny = clampToWorldBounds(
                    &motions,
                    worldBounds: worldBounds,
                    boundsRestitution: space.worldBoundsRestitution,
                    boundsFriction: space.worldBoundsFriction,
                    groundThreshold: groundThreshold,
                    groundContacts: &groundContacts
                ) || resolvedAny
            }
            if !space.staticSolids.isEmpty {
                resolvedAny = resolveStaticSolids(
                    &motions,
                    solids: space.staticSolids,
                    groundThreshold: groundThreshold,
                    groundContacts: &groundContacts
                ) || resolvedAny
            }
            resolvedAny = resolveDynamicPairs(
                &motions,
                groundThreshold: groundThreshold,
                currentPairs: &currentPairs,
                collisionDetails: &collisionDetails,
                groundContacts: &groundContacts
            ) || resolvedAny
            if !resolvedAny { break }
        }

        // Apply ground snapping for entities that need it
        applyGroundSnapping(
            for: &motions,
            in: space,
            groundThreshold: groundThreshold,
            groundContacts: &groundContacts
        )
    }

    /// Apply ground snapping for entities that were grounded and have a small gap below.
    /// This prevents bobbing on uneven terrain.
    func applyGroundSnapping(
        for motions: inout [Motion],
        in space: CollisionSpace,
        groundThreshold: Float,
        groundContacts: inout [EntityID: GroundContact]
    ) {
        let tolerance = SimMath.defaultTolerance

        for index in motions.indices {
            // Only snap if entity has ground snap enabled and was grounded
            guard motions[index].shouldApplyGroundSnap,
                  motions[index].groundSnapDistance > 0,
                  motions[index].wasGrounded,
                  let bounds = motions[index].bounds else {
                continue
            }

            // Skip if already touching ground
            if groundContacts[motions[index].entityID] != nil {
                continue
            }

            let snapDistance = motions[index].groundSnapDistance

            // Create a probe bounds below the entity to check for ground
            let probeCenter = SimVec3(
                x: bounds.center.x,
                y: bounds.center.y - snapDistance * 0.5,
                z: bounds.center.z
            )
            let probeHalfExtents = SimVec3(
                x: bounds.halfExtents.x * 0.9, // Slightly smaller to avoid edge catching
                y: snapDistance * 0.5 + tolerance,
                z: bounds.halfExtents.z * 0.9
            )
            let probeBounds = AxisAlignedBounds(center: probeCenter, halfExtents: probeHalfExtents)

            // Check against world floor
            if let worldBounds = space.worldBounds {
                let floorY = worldBounds.minimum.y + bounds.halfExtents.y
                let currentY = bounds.center.y
                let gap = currentY - floorY

                if gap > tolerance && gap <= snapDistance {
                    // Snap down to floor
                    let snapDelta = SimVec3(x: 0, y: -gap, z: 0)
                    motions[index].translate(by: snapDelta)

                    // Record ground contact
                    let normal = SimVec3(x: 0, y: 1, z: 0)
                    groundContacts[motions[index].entityID] = GroundContact(normal: normal, entityID: nil)
                    continue
                }
            }

            // Check against static solids
            for solid in space.staticSolids {
                if probeBounds.intersects(solid.bounds) {
                    // Calculate the snap distance to this solid
                    let solidTopY = solid.bounds.maximum.y
                    let entityBottomY = bounds.center.y - bounds.halfExtents.y
                    let gap = entityBottomY - solidTopY

                    if gap > tolerance && gap <= snapDistance {
                        // Snap down to solid surface
                        let snapDelta = SimVec3(x: 0, y: -gap, z: 0)
                        motions[index].translate(by: snapDelta)

                        // Record ground contact with upward normal
                        let normal = SimVec3(x: 0, y: 1, z: 0)
                        groundContacts[motions[index].entityID] = GroundContact(normal: normal, entityID: nil)
                        break
                    }
                }
            }
        }
    }

    func generateCollisionEvents(
        world: inout WorldState,
        previousPairs: Set<WorldState.CollisionPair>,
        currentPairs: Set<WorldState.CollisionPair>,
        details: [WorldState.CollisionPair: CollisionDetail]
    ) {
        // Sort current pairs once for deterministic event ordering
        // Use Array to avoid repeated sorting - O(n log n) once instead of twice
        let sortedCurrentPairs = currentPairs.sorted { lhs, rhs in
            if lhs.entityA != rhs.entityA {
                return lhs.entityA < rhs.entityA
            }
            return lhs.entityB < rhs.entityB
        }

        // Single pass: emit enter and stay events together
        // O(n) iteration with O(1) set lookup
        for pair in sortedCurrentPairs {
            guard let detail = details[pair] else { continue }
            let phase: WorldState.CollisionEvent.Phase = previousPairs.contains(pair) ? .stay : .enter
            let event = WorldState.CollisionEvent(
                entityA: pair.entityA,
                entityB: pair.entityB,
                phase: phase,
                contactPoint: detail.contactPoint,
                contactNormal: detail.contactNormal,
                relativeVelocity: detail.relativeVelocity,
                isTrigger: detail.isTrigger
            )
            world.enqueueEvent(.collision(event))
        }

        // Exit events: pairs in previous but not in current
        // Use set subtraction then sort for deterministic ordering
        // This is more efficient than sorting all previous pairs
        let exitedPairs = previousPairs.subtracting(currentPairs)
        let sortedExitedPairs = exitedPairs.sorted { lhs, rhs in
            if lhs.entityA != rhs.entityA {
                return lhs.entityA < rhs.entityA
            }
            return lhs.entityB < rhs.entityB
        }

        for pair in sortedExitedPairs {
            // For exit events, we don't have current contact details
            // Use zero vectors since contact no longer exists
            let event = WorldState.CollisionEvent(
                entityA: pair.entityA,
                entityB: pair.entityB,
                phase: .exit,
                contactPoint: .zero,
                contactNormal: .zero,
                relativeVelocity: .zero,
                isTrigger: false
            )
            world.enqueueEvent(.collision(event))
        }
    }

    func clampToWorldBounds(
        _ motions: inout [Motion],
        worldBounds: AxisAlignedBounds,
        boundsRestitution: Float,
        boundsFriction: Float,
        groundThreshold: Float,
        groundContacts: inout [EntityID: GroundContact]
    ) -> Bool {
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
                let entityRestitution = motions[index].restitution
                let entityFriction = motions[index].friction
                let combinedRestitution = combineCoefficent(entityRestitution, boundsRestitution)
                let combinedFriction = combineCoefficent(entityFriction, boundsFriction)
                resolveCollisionVelocity(
                    &motions[index].state.kinematics.linearVelocity,
                    separation: translation,
                    restitution: combinedRestitution,
                    friction: combinedFriction
                )
                bounds = motions[index].bounds ?? bounds
                resolved = true

                // Check for ground contact (pushed up from floor = normal.y > threshold)
                let separationLength = translation.length
                if separationLength > tolerance {
                    let normal = translation * (1.0 / separationLength)
                    if normal.y >= groundThreshold {
                        let entityID = motions[index].entityID
                        // World bounds are static, so no groundEntityID
                        groundContacts[entityID] = GroundContact(normal: normal, entityID: nil)
                    }
                }
            }
        }

        return resolved
    }

    func resolveStaticSolids(
        _ motions: inout [Motion],
        solids: [StaticSolid],
        groundThreshold: Float,
        groundContacts: inout [EntityID: GroundContact]
    ) -> Bool {
        let tolerance = SimMath.defaultTolerance
        var resolved = false
        for index in motions.indices {
            guard motions[index].bounds != nil else { continue }
            for solid in solids {
                while let separation = motions[index].bounds?.separationVector(from: solid.bounds) {
                    // Check if this is a horizontal collision and we can step up
                    let separationLength = separation.length
                    if separationLength > tolerance {
                        let normal = separation * (1.0 / separationLength)

                        // Check for step climbing: horizontal collision + grounded + step height within limits
                        if abs(normal.y) < 0.3 && motions[index].maxStepHeight > 0 {
                            let bounds = motions[index].bounds!
                            let solidTopY = solid.bounds.maximum.y
                            let entityBottomY = bounds.center.y - bounds.halfExtents.y
                            let stepHeight = solidTopY - entityBottomY

                            if stepHeight > tolerance && stepHeight <= motions[index].maxStepHeight {
                                // Check if there's room above the step
                                let stepUpBounds = AxisAlignedBounds(
                                    center: SimVec3(
                                        x: bounds.center.x,
                                        y: solidTopY + bounds.halfExtents.y + tolerance,
                                        z: bounds.center.z
                                    ),
                                    halfExtents: bounds.halfExtents
                                )

                                // Verify step-up position doesn't collide with anything
                                var canStepUp = true
                                for checkSolid in solids {
                                    if stepUpBounds.intersects(checkSolid.bounds) {
                                        canStepUp = false
                                        break
                                    }
                                }

                                if canStepUp {
                                    // Step up instead of sliding
                                    let stepUpDelta = SimVec3(x: 0, y: stepHeight + tolerance, z: 0)
                                    motions[index].translate(by: stepUpDelta)

                                    // Record ground contact on top of step
                                    let groundNormal = SimVec3(x: 0, y: 1, z: 0)
                                    groundContacts[motions[index].entityID] = GroundContact(normal: groundNormal, entityID: nil)
                                    resolved = true
                                    continue
                                }
                            }
                        }
                    }

                    // Normal collision resolution
                    motions[index].translate(by: separation)
                    let entityRestitution = motions[index].restitution
                    let entityFriction = motions[index].friction
                    let combinedRestitution = combineCoefficent(entityRestitution, solid.restitution)
                    let combinedFriction = combineCoefficent(entityFriction, solid.friction)
                    resolveCollisionVelocity(
                        &motions[index].state.kinematics.linearVelocity,
                        separation: separation,
                        restitution: combinedRestitution,
                        friction: combinedFriction
                    )
                    resolved = true

                    // Check for ground contact
                    if separationLength > tolerance {
                        let normal = separation * (1.0 / separationLength)
                        if normal.y >= groundThreshold {
                            let entityID = motions[index].entityID
                            // Static solids don't have entity IDs
                            groundContacts[entityID] = GroundContact(normal: normal, entityID: nil)
                        }
                    }
                }
            }
        }
        return resolved
    }

    mutating func resolveDynamicPairs(
        _ motions: inout [Motion],
        groundThreshold: Float,
        currentPairs: inout Set<WorldState.CollisionPair>,
        collisionDetails: inout [WorldState.CollisionPair: CollisionDetail],
        groundContacts: inout [EntityID: GroundContact]
    ) -> Bool {
        var resolved = false
        guard motions.count > 1 else { return resolved }

        // Sweep-and-prune broad phase: O(n log n) instead of O(n²)
        // 1. Build sorted list of (index, minX, maxX) for entities with bounds
        sweepBuffer.removeAll(keepingCapacity: true)
        for index in motions.indices {
            guard let bounds = motions[index].bounds else { continue }
            sweepBuffer.append((index: index, minX: bounds.minimum.x, maxX: bounds.maximum.x))
        }

        // Early exit if fewer than 2 bounded entities
        guard sweepBuffer.count > 1 else { return resolved }

        // 2. Sort by minX (O(n log n))
        sweepBuffer.sort { $0.minX < $1.minX }

        // 3. Sweep through, checking only pairs with overlapping X intervals
        // Use index-based pruning instead of removeAll to avoid O(n²)
        sweepActiveIndices.removeAll(keepingCapacity: true)
        var activeStartIdx = 0  // Track where valid active entries start

        for i in 0..<sweepBuffer.count {
            let current = sweepBuffer[i]
            let currentMinX = current.minX

            // Prune expired entries by advancing activeStartIdx (O(1) amortized)
            while activeStartIdx < sweepActiveIndices.count {
                let activeIdx = sweepActiveIndices[activeStartIdx]
                if sweepBuffer[activeIdx].maxX < currentMinX {
                    activeStartIdx += 1
                } else {
                    break
                }
            }

            // Check current against all still-active entries (from activeStartIdx onward)
            for j in activeStartIdx..<sweepActiveIndices.count {
                let activeIdx = sweepActiveIndices[j]
                let lhsIndex = sweepBuffer[activeIdx].index
                let rhsIndex = current.index

                // X intervals overlap (guaranteed by sweep). Now check full AABB intersection.
                guard let lhsBounds = motions[lhsIndex].bounds,
                      let rhsBounds = motions[rhsIndex].bounds,
                      lhsBounds.intersects(rhsBounds) else {
                    continue
                }

                // Process this collision pair
                resolved = processCollisionPair(
                    motions: &motions,
                    lhsIndex: lhsIndex,
                    rhsIndex: rhsIndex,
                    lhsBounds: lhsBounds,
                    rhsBounds: rhsBounds,
                    groundThreshold: groundThreshold,
                    currentPairs: &currentPairs,
                    collisionDetails: &collisionDetails,
                    groundContacts: &groundContacts
                ) || resolved
            }

            // Add current to active list
            sweepActiveIndices.append(i)
        }

        return resolved
    }

    /// Process a single collision pair - extracted for sweep-and-prune integration.
    private func processCollisionPair(
        motions: inout [Motion],
        lhsIndex: Int,
        rhsIndex: Int,
        lhsBounds: AxisAlignedBounds,
        rhsBounds: AxisAlignedBounds,
        groundThreshold: Float,
        currentPairs: inout Set<WorldState.CollisionPair>,
        collisionDetails: inout [WorldState.CollisionPair: CollisionDetail],
        groundContacts: inout [EntityID: GroundContact]
    ) -> Bool {
        var resolved = false

        let lhsID = motions[lhsIndex].entityID
        let rhsID = motions[rhsIndex].entityID
        let pair = WorldState.CollisionPair(lhsID, rhsID)

        // Check if either entity is a trigger
        let lhsIsTrigger = motions[lhsIndex].isTrigger
        let rhsIsTrigger = motions[rhsIndex].isTrigger
        let eitherIsTrigger = lhsIsTrigger || rhsIsTrigger

        // Calculate collision details
        let contactPoint = (lhsBounds.center + rhsBounds.center) * 0.5
        let separation = lhsBounds.separationVector(from: rhsBounds) ?? .zero
        let separationLength = separation.length
        let contactNormal = separationLength > SimMath.defaultTolerance
            ? separation * (1.0 / separationLength)
            : SimVec3(x: 0, y: 1, z: 0)
        let relativeVelocity = motions[lhsIndex].state.kinematics.linearVelocity -
            motions[rhsIndex].state.kinematics.linearVelocity

        // Track the collision pair and details
        currentPairs.insert(pair)
        collisionDetails[pair] = CollisionDetail(
            contactPoint: contactPoint,
            contactNormal: contactNormal,
            relativeVelocity: relativeVelocity,
            isTrigger: eitherIsTrigger
        )

        // Skip physical resolution for triggers
        if eitherIsTrigger {
            return resolved
        }

        // Wake sleeping bodies on collision with awake bodies
        let lhsSleeping = motions[lhsIndex].state.rigidBody?.isSleeping ?? false
        let rhsSleeping = motions[rhsIndex].state.rigidBody?.isSleeping ?? false

        if lhsSleeping || rhsSleeping {
            // Wake both bodies if either is sleeping
            if lhsSleeping {
                motions[lhsIndex].state.rigidBody?.wake()
            }
            if rhsSleeping {
                motions[rhsIndex].state.rigidBody?.wake()
            }
        }

        // Physical collision resolution
        guard let physicalSeparation = lhsBounds.separationVector(from: rhsBounds) else {
            return resolved
        }

        let halfSeparation = physicalSeparation * 0.5
        motions[lhsIndex].translate(by: halfSeparation)
        motions[rhsIndex].translate(by: halfSeparation * -1)

        let lhsRestitution = motions[lhsIndex].restitution
        let rhsRestitution = motions[rhsIndex].restitution
        let lhsFriction = motions[lhsIndex].friction
        let rhsFriction = motions[rhsIndex].friction
        let combinedRestitution = combineCoefficent(lhsRestitution, rhsRestitution)
        let combinedFriction = combineCoefficent(lhsFriction, rhsFriction)

        resolveCollisionVelocity(
            &motions[lhsIndex].state.kinematics.linearVelocity,
            separation: halfSeparation,
            restitution: combinedRestitution,
            friction: combinedFriction
        )
        resolveCollisionVelocity(
            &motions[rhsIndex].state.kinematics.linearVelocity,
            separation: halfSeparation * -1,
            restitution: combinedRestitution,
            friction: combinedFriction
        )
        resolved = true

        // Check for ground contacts between dynamic entities
        // lhs pushed up by rhs = lhs is grounded on rhs
        if halfSeparation.y >= groundThreshold * halfSeparation.length && halfSeparation.length > SimMath.defaultTolerance {
            let lhsNormal = halfSeparation * (1.0 / halfSeparation.length)
            if lhsNormal.y >= groundThreshold {
                groundContacts[lhsID] = GroundContact(normal: lhsNormal, entityID: rhsID)
            }
        }
        // rhs pushed up by lhs = rhs is grounded on lhs
        let rhsSeparation = halfSeparation * -1
        if rhsSeparation.y >= groundThreshold * rhsSeparation.length && rhsSeparation.length > SimMath.defaultTolerance {
            let rhsNormal = rhsSeparation * (1.0 / rhsSeparation.length)
            if rhsNormal.y >= groundThreshold {
                groundContacts[rhsID] = GroundContact(normal: rhsNormal, entityID: lhsID)
            }
        }

        return resolved
    }

    /// Combines two coefficient values using geometric mean: sqrt(a * b)
    func combineCoefficent(_ a: Float, _ b: Float) -> Float {
        Foundation.sqrt(a * b)
    }

    /// Resolves velocity during collision, applying restitution to normal component
    /// and friction to tangential component.
    /// The separation vector points in the direction we moved out of collision,
    /// which is the collision normal direction.
    func resolveCollisionVelocity(
        _ velocity: inout SimVec3,
        separation: SimVec3,
        restitution: Float,
        friction: Float
    ) {
        let tolerance = SimMath.defaultTolerance
        let separationLength = separation.length
        guard separationLength > tolerance else { return }

        // Collision normal is the normalized separation vector
        let normal = separation * (1.0 / separationLength)

        // Decompose velocity into normal and tangential components
        // v_normal = dot(v, n) * n
        let vDotN = velocity.x * normal.x + velocity.y * normal.y + velocity.z * normal.z

        let vNormal = normal * vDotN
        let vTangent = velocity - vNormal

        // Apply restitution to normal component if there's meaningful normal velocity
        let vNormalNew: SimVec3
        if abs(vDotN) > tolerance {
            // Reflect normal component: v_normal_new = -v_normal * restitution
            // This works for both cases:
            // - vDotN < 0: moving into surface -> reflects to positive (bounce away)
            // - vDotN > 0: tunneled through -> reflects to negative (corrects direction)
            vNormalNew = vNormal * -restitution
        } else {
            vNormalNew = vNormal
        }

        // Apply friction to tangential component
        // v_tangent_new = v_tangent * (1 - friction)
        let vTangentNew = vTangent * (1.0 - friction)

        // Result: v_new = v_normal_new + v_tangent_new
        velocity = vNormalNew + vTangentNew
    }
}

private struct Motion {
    /// Key for per-entity restitution (bounciness) attribute.
    private static let restitutionKey = EntityState.AttributeKey(rawValue: "physics.restitution")

    /// Key for per-entity friction attribute.
    private static let frictionKey = EntityState.AttributeKey(rawValue: "physics.friction")

    let entityID: EntityID
    var state: EntityState
    var bounds: AxisAlignedBounds?

    // Ground state from previous tick (for detecting transitions)
    let wasGrounded: Bool
    let previousGroundNormal: SimVec3?
    let previousGroundEntityID: EntityID?
    /// Velocity before collision resolution (for grounded event impact velocity).
    let preCollisionVelocity: SimVec3
    /// Whether to apply ground snapping for this entity.
    let shouldApplyGroundSnap: Bool
    /// Ground snap distance for this entity.
    let groundSnapDistance: Float
    /// Max step height for this entity.
    let maxStepHeight: Float

    /// Entity's restitution value (default 0.0 if not set).
    var restitution: Float {
        state.attributes.value(for: Self.restitutionKey)?.current ?? 0.0
    }

    /// Entity's friction value (default 0.5 if not set).
    /// Character controllers return 0 friction to avoid slowing movement on ground.
    var friction: Float {
        // Character controllers handle their own acceleration/deceleration,
        // so we don't apply collision friction to them
        if state.characterController != nil {
            return 0.0
        }
        return state.attributes.value(for: Self.frictionKey)?.current ?? 0.5
    }

    /// Whether this entity has a character controller.
    var hasCharacterController: Bool {
        state.characterController != nil
    }

    /// Whether this entity's collider is a trigger (detects but doesn't block).
    var isTrigger: Bool {
        state.collision?.isTrigger ?? false
    }

    init(
        entityID: EntityID,
        state: EntityState,
        wasGrounded: Bool = false,
        previousGroundNormal: SimVec3? = nil,
        previousGroundEntityID: EntityID? = nil,
        preCollisionVelocity: SimVec3 = .zero
    ) {
        self.entityID = entityID
        self.state = state
        self.wasGrounded = wasGrounded
        self.previousGroundNormal = previousGroundNormal
        self.previousGroundEntityID = previousGroundEntityID
        self.preCollisionVelocity = preCollisionVelocity

        // Extract character controller parameters for ground snap and step climbing
        if let controller = state.characterController {
            self.shouldApplyGroundSnap = controller.shouldApplyGroundSnap
            self.groundSnapDistance = controller.effectiveGroundSnapDistance
            self.maxStepHeight = controller.parameters.maxStepHeight
        } else {
            self.shouldApplyGroundSnap = false
            self.groundSnapDistance = 0
            self.maxStepHeight = 0
        }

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
