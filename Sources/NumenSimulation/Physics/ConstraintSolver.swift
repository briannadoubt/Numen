import Foundation
import NumenCore

// MARK: - Solver Body

/// Temporary body state for the solver.
/// Allows modification without changing the original entity state.
public struct SolverBody: Sendable {
    public let entityID: EntityID
    public var transform: SimTransform
    public var velocity: SimVec3
    public var angularVelocity: SimVec3
    public let inverseMass: Float
    public let inverseInertia: Float
    public let isKinematic: Bool

    public init(
        entityID: EntityID,
        transform: SimTransform,
        velocity: SimVec3,
        angularVelocity: SimVec3,
        inverseMass: Float,
        inverseInertia: Float,
        isKinematic: Bool
    ) {
        self.entityID = entityID
        self.transform = transform
        self.velocity = velocity
        self.angularVelocity = angularVelocity
        self.inverseMass = isKinematic ? 0 : inverseMass
        self.inverseInertia = isKinematic ? 0 : inverseInertia
        self.isKinematic = isKinematic
    }
}

// MARK: - Constraint Solver

/// Sequential impulse constraint solver.
///
/// Iteratively resolves collisions and joints for stable simulation.
/// Supports warm starting and shock propagation.
public struct ConstraintSolver: Sendable {
    /// Solver configuration.
    public var configuration: SolverConfiguration

    /// Contact cache for warm starting.
    public var contactCache: ContactCache

    /// Statistics from the last solve.
    public private(set) var lastSolveStats: SolverStats

    public init(configuration: SolverConfiguration = .default) {
        self.configuration = configuration
        self.contactCache = ContactCache()
        self.lastSolveStats = SolverStats()
    }

    // MARK: - Main Solve

    /// Solves all constraints for a physics step.
    ///
    /// - Parameters:
    ///   - bodies: Dictionary of solver bodies by entity ID.
    ///   - contactConstraints: Contact constraints from collision detection.
    ///   - jointConstraints: Joint constraints connecting bodies.
    ///   - deltaTime: Time step in seconds.
    /// - Returns: Updated solver bodies.
    public mutating func solve(
        bodies: inout [EntityID: SolverBody],
        contactConstraints: inout [ContactConstraint],
        jointConstraints: [any Constraint],
        deltaTime: Float
    ) {
        // Only collect timing stats when explicitly enabled to avoid non-deterministic calls
        // in the simulation hot path (wall-clock reads vary between runs)
        let startTime: ContinuousClock.Instant? = configuration.collectTimingStats ? ContinuousClock.now : nil

        // Order constraints for shock propagation
        if configuration.shockPropagation {
            sortContactsByHeight(&contactConstraints, bodies: bodies)
        }

        // Warm start contacts
        if configuration.warmStarting {
            warmStartContacts(&contactConstraints, bodies: &bodies)
        }

        // Pre-solve: compute effective masses and biases
        preSolveContacts(&contactConstraints, bodies: bodies, deltaTime: deltaTime)

        // Velocity iterations
        for _ in 0..<configuration.velocityIterations {
            // Solve joint constraints first (bilateral)
            solveJointVelocities(jointConstraints, bodies: &bodies, deltaTime: deltaTime)

            // Solve contact constraints (unilateral)
            solveContactVelocities(&contactConstraints, bodies: &bodies)
        }

        // Integrate positions (done externally, but we track for stats)

        // Position correction iterations
        var maxPenetration: Float = 0
        for _ in 0..<configuration.positionIterations {
            let penetration = solveContactPositions(&contactConstraints, bodies: &bodies)
            maxPenetration = max(maxPenetration, penetration)
        }

        // Cache contacts for next frame
        cacheContacts(contactConstraints)

        // Update stats (timing is zero if collection disabled)
        let solveTimeMs: Float
        if let startTime {
            let elapsed = (ContinuousClock.now - startTime).components
            solveTimeMs = Float(Double(elapsed.seconds) * 1000 + Double(elapsed.attoseconds) / 1e15)
        } else {
            solveTimeMs = 0
        }
        lastSolveStats = SolverStats(
            contactCount: contactConstraints.count,
            jointCount: jointConstraints.count,
            velocityIterations: configuration.velocityIterations,
            positionIterations: configuration.positionIterations,
            maxPenetration: maxPenetration,
            solveTimeMs: solveTimeMs
        )
    }

    // MARK: - Shock Propagation

    /// Sorts contacts by height for shock propagation.
    /// Lower contacts are processed first to build up from ground.
    private func sortContactsByHeight(
        _ contacts: inout [ContactConstraint],
        bodies: [EntityID: SolverBody]
    ) {
        contacts.sort { a, b in
            // Get minimum Y of bodies involved in each contact
            let aMinY = min(
                bodies[a.bodyA]?.transform.position.y ?? 0,
                bodies[a.bodyB]?.transform.position.y ?? 0
            )
            let bMinY = min(
                bodies[b.bodyA]?.transform.position.y ?? 0,
                bodies[b.bodyB]?.transform.position.y ?? 0
            )
            return aMinY < bMinY
        }
    }

    // MARK: - Warm Starting

    /// Applies cached impulses to contacts for warm starting.
    private mutating func warmStartContacts(
        _ contacts: inout [ContactConstraint],
        bodies: inout [EntityID: SolverBody]
    ) {
        for i in contacts.indices {
            // Look up cached impulse
            if let cached = contactCache.retrieve(for: contacts[i].contactID) {
                // Restore accumulated impulses
                contacts[i].accumulatedNormalImpulse = cached.normalImpulse
                contacts[i].accumulatedTangentImpulse1 = cached.tangent1Impulse
                contacts[i].accumulatedTangentImpulse2 = cached.tangent2Impulse
                contacts[i].isNew = false

                // Apply warm start
                guard var bodyA = bodies[contacts[i].bodyA],
                      var bodyB = bodies[contacts[i].bodyB] else { continue }

                contacts[i].applyWarmStart(
                    transformA: bodyA.transform,
                    transformB: bodyB.transform,
                    velocityA: &bodyA.velocity,
                    angularVelocityA: &bodyA.angularVelocity,
                    velocityB: &bodyB.velocity,
                    angularVelocityB: &bodyB.angularVelocity,
                    inverseMassA: bodyA.inverseMass,
                    inverseInertiaA: bodyA.inverseInertia,
                    inverseMassB: bodyB.inverseMass,
                    inverseInertiaB: bodyB.inverseInertia,
                    scale: configuration.warmStartScale
                )

                bodies[contacts[i].bodyA] = bodyA
                bodies[contacts[i].bodyB] = bodyB
            }
        }
    }

    /// Caches contact impulses for next frame.
    private mutating func cacheContacts(_ contacts: [ContactConstraint]) {
        contactCache.ageAndPrune()
        for contact in contacts {
            contactCache.store(contact)
        }
    }

    // MARK: - Pre-Solve

    /// Pre-computes effective masses and biases for contacts.
    private func preSolveContacts(
        _ contacts: inout [ContactConstraint],
        bodies: [EntityID: SolverBody],
        deltaTime: Float
    ) {
        for i in contacts.indices {
            guard let bodyA = bodies[contacts[i].bodyA],
                  let bodyB = bodies[contacts[i].bodyB] else { continue }

            contacts[i].preSolve(
                transformA: bodyA.transform,
                transformB: bodyB.transform,
                velocityA: bodyA.velocity,
                angularVelocityA: bodyA.angularVelocity,
                velocityB: bodyB.velocity,
                angularVelocityB: bodyB.angularVelocity,
                inverseMassA: bodyA.inverseMass,
                inverseInertiaA: bodyA.inverseInertia,
                inverseMassB: bodyB.inverseMass,
                inverseInertiaB: bodyB.inverseInertia,
                config: configuration,
                deltaTime: deltaTime
            )
        }
    }

    // MARK: - Velocity Solving

    /// Solves joint velocity constraints.
    private func solveJointVelocities(
        _ joints: [any Constraint],
        bodies: inout [EntityID: SolverBody],
        deltaTime: Float
    ) {
        for joint in joints {
            guard joint.isEnabled else { continue }

            // Get body A (or world transform if nil)
            let transformA: SimTransform
            var velocityA: SimVec3
            var angularVelocityA: SimVec3
            let inverseMassA: Float
            let inverseInertiaA: Float

            if let bodyAID = joint.bodyA, let bodyA = bodies[bodyAID] {
                transformA = bodyA.transform
                velocityA = bodyA.velocity
                angularVelocityA = bodyA.angularVelocity
                inverseMassA = bodyA.inverseMass
                inverseInertiaA = bodyA.inverseInertia
            } else {
                // World anchor
                transformA = SimTransform.identity
                velocityA = .zero
                angularVelocityA = .zero
                inverseMassA = 0
                inverseInertiaA = 0
            }

            // Get body B
            guard var bodyB = bodies[joint.bodyB] else { continue }

            // Compute error and Jacobian
            let error = joint.computeError(stateA: transformA, stateB: bodyB.transform)
            let jacobian = joint.computeJacobian(stateA: transformA, stateB: bodyB.transform)

            // Compute impulse
            let impulse = joint.computeImpulse(
                error: error,
                jacobian: jacobian,
                velocityA: velocityA,
                angularVelocityA: angularVelocityA,
                velocityB: bodyB.velocity,
                angularVelocityB: bodyB.angularVelocity,
                inverseMassA: inverseMassA,
                inverseInertiaA: inverseInertiaA,
                inverseMassB: bodyB.inverseMass,
                inverseInertiaB: bodyB.inverseInertia,
                deltaTime: deltaTime
            )

            // Apply impulse to body A if it exists
            if let bodyAID = joint.bodyA, var bodyA = bodies[bodyAID] {
                bodyA.velocity = bodyA.velocity + impulse.linearA * bodyA.inverseMass
                bodyA.angularVelocity = bodyA.angularVelocity + impulse.angularA * bodyA.inverseInertia
                bodies[bodyAID] = bodyA
            }

            // Apply impulse to body B
            bodyB.velocity = bodyB.velocity + impulse.linearB * bodyB.inverseMass
            bodyB.angularVelocity = bodyB.angularVelocity + impulse.angularB * bodyB.inverseInertia
            bodies[joint.bodyB] = bodyB
        }
    }

    /// Solves contact velocity constraints.
    private func solveContactVelocities(
        _ contacts: inout [ContactConstraint],
        bodies: inout [EntityID: SolverBody]
    ) {
        for i in contacts.indices {
            guard var bodyA = bodies[contacts[i].bodyA],
                  var bodyB = bodies[contacts[i].bodyB] else { continue }

            contacts[i].solveVelocity(
                transformA: bodyA.transform,
                transformB: bodyB.transform,
                velocityA: &bodyA.velocity,
                angularVelocityA: &bodyA.angularVelocity,
                velocityB: &bodyB.velocity,
                angularVelocityB: &bodyB.angularVelocity,
                inverseMassA: bodyA.inverseMass,
                inverseInertiaA: bodyA.inverseInertia,
                inverseMassB: bodyB.inverseMass,
                inverseInertiaB: bodyB.inverseInertia,
                config: configuration
            )

            bodies[contacts[i].bodyA] = bodyA
            bodies[contacts[i].bodyB] = bodyB
        }
    }

    // MARK: - Position Solving

    /// Solves contact position constraints.
    /// - Returns: Maximum remaining penetration.
    private func solveContactPositions(
        _ contacts: inout [ContactConstraint],
        bodies: inout [EntityID: SolverBody]
    ) -> Float {
        var maxPenetration: Float = 0

        for i in contacts.indices {
            guard var bodyA = bodies[contacts[i].bodyA],
                  var bodyB = bodies[contacts[i].bodyB] else { continue }

            let penetration = contacts[i].solvePosition(
                transformA: &bodyA.transform,
                transformB: &bodyB.transform,
                inverseMassA: bodyA.inverseMass,
                inverseMassB: bodyB.inverseMass,
                config: configuration
            )

            maxPenetration = max(maxPenetration, penetration)

            bodies[contacts[i].bodyA] = bodyA
            bodies[contacts[i].bodyB] = bodyB
        }

        return maxPenetration
    }

    // MARK: - Utilities

    /// Clears cached contact impulses.
    public mutating func clearCache() {
        contactCache.clear()
    }
}

// MARK: - Solver Stats

/// Statistics from a solver run.
public struct SolverStats: Sendable {
    /// Number of contact constraints.
    public let contactCount: Int

    /// Number of joint constraints.
    public let jointCount: Int

    /// Number of velocity iterations performed.
    public let velocityIterations: Int

    /// Number of position iterations performed.
    public let positionIterations: Int

    /// Maximum remaining penetration after solving.
    public let maxPenetration: Float

    /// Time to solve in milliseconds.
    public let solveTimeMs: Float

    public init(
        contactCount: Int = 0,
        jointCount: Int = 0,
        velocityIterations: Int = 0,
        positionIterations: Int = 0,
        maxPenetration: Float = 0,
        solveTimeMs: Float = 0
    ) {
        self.contactCount = contactCount
        self.jointCount = jointCount
        self.velocityIterations = velocityIterations
        self.positionIterations = positionIterations
        self.maxPenetration = maxPenetration
        self.solveTimeMs = solveTimeMs
    }
}

// MARK: - Solver Body Factory

public extension SolverBody {
    /// Creates a solver body from entity state.
    static func from(
        entityID: EntityID,
        transform: SimTransform,
        velocity: SimVec3,
        rigidBody: RigidBody,
        orientation: SimQuaternion = .identity
    ) -> SolverBody {
        // Use scalar inverse inertia (average of diagonal)
        let avgInverseInertia = (
            rigidBody.inertiaTensor.inverseDiagonal.x +
            rigidBody.inertiaTensor.inverseDiagonal.y +
            rigidBody.inertiaTensor.inverseDiagonal.z
        ) / 3.0

        return SolverBody(
            entityID: entityID,
            transform: transform,
            velocity: velocity,
            angularVelocity: rigidBody.angularVelocity,
            inverseMass: rigidBody.inverseMass,
            inverseInertia: avgInverseInertia,
            isKinematic: rigidBody.isKinematic
        )
    }
}

// MARK: - Island

/// A group of connected bodies that can be solved together.
/// Islands allow parallel solving of independent object groups.
public struct Island: Sendable {
    /// Entity IDs of bodies in this island.
    public var bodies: [EntityID]

    /// Indices of contact constraints involving this island.
    public var contactIndices: [Int]

    /// Indices of joint constraints involving this island.
    public var jointIndices: [Int]

    /// Whether all bodies in this island are sleeping.
    public var isSleeping: Bool

    public init() {
        self.bodies = []
        self.contactIndices = []
        self.jointIndices = []
        self.isSleeping = false
    }
}

// MARK: - Island Builder

/// Builds islands from constraints for parallel solving.
public struct IslandBuilder: Sendable {
    public init() {}

    /// Builds islands from contacts and joints.
    public func build(
        contacts: [ContactConstraint],
        joints: [any Constraint],
        bodies: Set<EntityID>
    ) -> [Island] {
        // Union-find to group connected bodies
        var parent: [EntityID: EntityID] = [:]

        // Initialize each body as its own parent
        for body in bodies {
            parent[body] = body
        }

        func find(_ x: EntityID) -> EntityID {
            var current = x
            while let currentParent = parent[current], currentParent != current {
                // Path compression - safely get grandparent
                guard let grandparent = parent[currentParent] else {
                    // Invariant violated - parent chain broken, return current as root
                    return current
                }
                parent[current] = grandparent
                current = grandparent
            }
            return current
        }

        func union(_ a: EntityID, _ b: EntityID) {
            let rootA = find(a)
            let rootB = find(b)
            if rootA != rootB {
                parent[rootA] = rootB
            }
        }

        // Union bodies connected by contacts
        for contact in contacts {
            union(contact.bodyA, contact.bodyB)
        }

        // Union bodies connected by joints
        for joint in joints {
            if let bodyA = joint.bodyA {
                union(bodyA, joint.bodyB)
            }
        }

        // Group bodies by root
        var islandBodies: [EntityID: [EntityID]] = [:]
        for body in bodies {
            let root = find(body)
            islandBodies[root, default: []].append(body)
        }

        // Build islands
        var islands: [Island] = []
        var bodyToIsland: [EntityID: Int] = [:]

        for (_, islandBodyList) in islandBodies {
            var island = Island()
            island.bodies = islandBodyList

            let islandIndex = islands.count
            for body in islandBodyList {
                bodyToIsland[body] = islandIndex
            }

            islands.append(island)
        }

        // Assign contacts to islands
        for (i, contact) in contacts.enumerated() {
            if let islandIndex = bodyToIsland[contact.bodyA] {
                islands[islandIndex].contactIndices.append(i)
            }
        }

        // Assign joints to islands
        for (i, joint) in joints.enumerated() {
            if let islandIndex = bodyToIsland[joint.bodyB] {
                islands[islandIndex].jointIndices.append(i)
            }
        }

        return islands
    }
}
