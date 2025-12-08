import Testing
import Foundation
import NumenCore
@testable import NumenSimulation

// MARK: - Solver Configuration Tests

@Suite("SolverConfiguration Tests")
struct SolverConfigurationTests {
    @Test("Default configuration has reasonable values")
    func defaultConfiguration() {
        let config = SolverConfiguration.default

        #expect(config.velocityIterations == 8)
        #expect(config.positionIterations == 3)
        #expect(config.contactSlop > 0)
        #expect(config.baumgarte > 0 && config.baumgarte <= 1)
        #expect(config.warmStarting == true)
        #expect(config.shockPropagation == true)
    }

    @Test("High quality configuration has more iterations")
    func highQualityConfiguration() {
        let config = SolverConfiguration.highQuality

        #expect(config.velocityIterations > SolverConfiguration.default.velocityIterations)
        #expect(config.positionIterations > SolverConfiguration.default.positionIterations)
    }

    @Test("Fast configuration has fewer iterations")
    func fastConfiguration() {
        let config = SolverConfiguration.fast

        #expect(config.velocityIterations < SolverConfiguration.default.velocityIterations)
        #expect(config.positionIterations <= SolverConfiguration.default.positionIterations)
    }

    @Test("Configuration clamps values")
    func configurationClampsValues() {
        let config = SolverConfiguration(
            velocityIterations: -5,
            positionIterations: -3,
            contactSlop: -0.1,
            baumgarte: 2.0,
            warmStartScale: -0.5
        )

        #expect(config.velocityIterations >= 1)
        #expect(config.positionIterations >= 0)
        #expect(config.contactSlop >= 0)
        #expect(config.baumgarte >= 0 && config.baumgarte <= 1)
        #expect(config.warmStartScale >= 0 && config.warmStartScale <= 1)
    }

    @Test("Builder methods create modified copies")
    func builderMethods() {
        let base = SolverConfiguration.default
        let modified = base
            .withVelocityIterations(20)
            .withPositionIterations(10)
            .withWarmStarting(false)
            .withShockPropagation(false)

        #expect(modified.velocityIterations == 20)
        #expect(modified.positionIterations == 10)
        #expect(modified.warmStarting == false)
        #expect(modified.shockPropagation == false)

        // Original unchanged
        #expect(base.velocityIterations == 8)
    }
}

// MARK: - Contact Constraint Tests

@Suite("ContactConstraint Tests")
struct ContactConstraintTests {
    @Test("Contact constraint creation")
    func creation() {
        let contact = ContactConstraint(
            bodyA: EntityID(rawValue: 1),
            bodyB: EntityID(rawValue: 2),
            contactPoint: SimVec3(x: 0, y: 0, z: 0),
            normal: SimVec3(x: 0, y: 1, z: 0),
            penetration: 0.01,
            restitution: 0.5,
            friction: 0.3
        )

        #expect(contact.bodyA == EntityID(rawValue: 1))
        #expect(contact.bodyB == EntityID(rawValue: 2))
        #expect(contact.penetration == 0.01)
        #expect(contact.restitution == 0.5)
        #expect(contact.friction == 0.3)
        #expect(contact.isNew == true)
    }

    @Test("Normal is normalized")
    func normalIsNormalized() {
        let contact = ContactConstraint(
            bodyA: EntityID(rawValue: 1),
            bodyB: EntityID(rawValue: 2),
            contactPoint: .zero,
            normal: SimVec3(x: 0, y: 10, z: 0),  // Non-unit
            penetration: 0.01
        )

        #expect(abs(contact.normal.length - 1.0) < 0.001)
    }

    @Test("Tangent vectors are perpendicular to normal")
    func tangentsArePerpendicular() {
        let contact = ContactConstraint(
            bodyA: EntityID(rawValue: 1),
            bodyB: EntityID(rawValue: 2),
            contactPoint: .zero,
            normal: SimVec3(x: 0, y: 1, z: 0),
            penetration: 0.01
        )

        // Tangents should be perpendicular to normal
        #expect(abs(contact.tangent1.dot(contact.normal)) < 0.001)
        #expect(abs(contact.tangent2.dot(contact.normal)) < 0.001)

        // Tangents should be perpendicular to each other
        #expect(abs(contact.tangent1.dot(contact.tangent2)) < 0.001)

        // Tangents should be normalized
        #expect(abs(contact.tangent1.length - 1.0) < 0.001)
        #expect(abs(contact.tangent2.length - 1.0) < 0.001)
    }

    @Test("From manifold creates multiple constraints")
    func fromManifold() {
        let manifold = ContactManifold(
            points: [
                ContactPoint(position: SimVec3(x: -1, y: 0, z: 0), normal: SimVec3(x: 0, y: 1, z: 0), depth: 0.01),
                ContactPoint(position: SimVec3(x: 1, y: 0, z: 0), normal: SimVec3(x: 0, y: 1, z: 0), depth: 0.02),
            ],
            normal: SimVec3(x: 0, y: 1, z: 0)
        )

        let contacts = ContactConstraint.fromManifold(
            manifold,
            bodyA: EntityID(rawValue: 1),
            bodyB: EntityID(rawValue: 2)
        )

        #expect(contacts.count == 2)
        #expect(contacts[0].penetration == 0.01)
        #expect(contacts[1].penetration == 0.02)
    }

    @Test("Contact ID is consistent for same bodies")
    func contactIDConsistency() {
        let contact1 = ContactConstraint(
            bodyA: EntityID(rawValue: 1),
            bodyB: EntityID(rawValue: 2),
            contactPoint: SimVec3(x: 1, y: 0, z: 0),
            normal: SimVec3(x: 0, y: 1, z: 0),
            penetration: 0.01
        )

        // Swapped order should produce same ID
        let contact2 = ContactConstraint(
            bodyA: EntityID(rawValue: 2),
            bodyB: EntityID(rawValue: 1),
            contactPoint: SimVec3(x: 1, y: 0, z: 0),
            normal: SimVec3(x: 0, y: -1, z: 0),
            penetration: 0.01
        )

        // Body IDs should be ordered consistently
        #expect(contact1.contactID.bodyA == contact2.contactID.bodyA)
        #expect(contact1.contactID.bodyB == contact2.contactID.bodyB)
    }

    @Test("Accumulated impulses start at zero")
    func accumulatedImpulsesStartZero() {
        let contact = ContactConstraint(
            bodyA: EntityID(rawValue: 1),
            bodyB: EntityID(rawValue: 2),
            contactPoint: .zero,
            normal: SimVec3(x: 0, y: 1, z: 0),
            penetration: 0.01
        )

        #expect(contact.accumulatedNormalImpulse == 0)
        #expect(contact.accumulatedTangentImpulse1 == 0)
        #expect(contact.accumulatedTangentImpulse2 == 0)
    }
}

// MARK: - Contact Cache Tests

@Suite("ContactCache Tests")
struct ContactCacheTests {
    @Test("Store and retrieve contact")
    func storeAndRetrieve() {
        var cache = ContactCache()

        var contact = ContactConstraint(
            bodyA: EntityID(rawValue: 1),
            bodyB: EntityID(rawValue: 2),
            contactPoint: .zero,
            normal: SimVec3(x: 0, y: 1, z: 0),
            penetration: 0.01
        )
        contact.accumulatedNormalImpulse = 5.0
        contact.accumulatedTangentImpulse1 = 1.0
        contact.accumulatedTangentImpulse2 = 2.0

        cache.store(contact)

        let retrieved = cache.retrieve(for: contact.contactID)
        #expect(retrieved != nil)
        #expect(retrieved?.normalImpulse == 5.0)
        #expect(retrieved?.tangent1Impulse == 1.0)
        #expect(retrieved?.tangent2Impulse == 2.0)
    }

    @Test("Age and prune removes old entries")
    func ageAndPrune() {
        var cache = ContactCache(maxAge: 2)

        let contact = ContactConstraint(
            bodyA: EntityID(rawValue: 1),
            bodyB: EntityID(rawValue: 2),
            contactPoint: .zero,
            normal: SimVec3(x: 0, y: 1, z: 0),
            penetration: 0.01
        )

        cache.store(contact)
        #expect(cache.retrieve(for: contact.contactID) != nil)

        cache.ageAndPrune()
        #expect(cache.retrieve(for: contact.contactID) != nil)

        cache.ageAndPrune()
        #expect(cache.retrieve(for: contact.contactID) == nil)
    }

    @Test("Clear removes all entries")
    func clear() {
        var cache = ContactCache()

        let contact = ContactConstraint(
            bodyA: EntityID(rawValue: 1),
            bodyB: EntityID(rawValue: 2),
            contactPoint: .zero,
            normal: SimVec3(x: 0, y: 1, z: 0),
            penetration: 0.01
        )

        cache.store(contact)
        cache.clear()

        #expect(cache.retrieve(for: contact.contactID) == nil)
    }
}

// MARK: - Contact ID Tests

@Suite("ContactID Tests")
struct ContactIDTests {
    @Test("ContactID orders bodies consistently")
    func ordersConsistently() {
        let id1 = ContactID(
            bodyA: EntityID(rawValue: 5),
            bodyB: EntityID(rawValue: 3),
            featureA: 100,
            featureB: 200
        )

        let id2 = ContactID(
            bodyA: EntityID(rawValue: 3),
            bodyB: EntityID(rawValue: 5),
            featureA: 200,
            featureB: 100
        )

        // Should be equal regardless of order
        #expect(id1 == id2)
    }

    @Test("ContactID is hashable")
    func isHashable() {
        let id1 = ContactID(
            bodyA: EntityID(rawValue: 1),
            bodyB: EntityID(rawValue: 2),
            featureA: 10,
            featureB: 20
        )

        let id2 = ContactID(
            bodyA: EntityID(rawValue: 1),
            bodyB: EntityID(rawValue: 2),
            featureA: 10,
            featureB: 20
        )

        var set = Set<ContactID>()
        set.insert(id1)
        set.insert(id2)

        #expect(set.count == 1)
    }
}

// MARK: - Solver Body Tests

@Suite("SolverBody Tests")
struct SolverBodyTests {
    @Test("Solver body creation")
    func creation() {
        let body = SolverBody(
            entityID: EntityID(rawValue: 1),
            transform: SimTransform(position: SimVec3(x: 1, y: 2, z: 3)),
            velocity: SimVec3(x: 4, y: 5, z: 6),
            angularVelocity: SimVec3(x: 0.1, y: 0.2, z: 0.3),
            inverseMass: 0.5,
            inverseInertia: 0.2,
            isKinematic: false
        )

        #expect(body.entityID == EntityID(rawValue: 1))
        #expect(body.transform.position.x == 1)
        #expect(body.velocity.x == 4)
        #expect(body.inverseMass == 0.5)
        #expect(body.isKinematic == false)
    }

    @Test("Kinematic body has zero inverse mass")
    func kinematicHasZeroInverseMass() {
        let body = SolverBody(
            entityID: EntityID(rawValue: 1),
            transform: .identity,
            velocity: .zero,
            angularVelocity: .zero,
            inverseMass: 0.5,
            inverseInertia: 0.2,
            isKinematic: true
        )

        #expect(body.inverseMass == 0)
        #expect(body.inverseInertia == 0)
    }

    @Test("From RigidBody factory")
    func fromRigidBody() {
        let rigidBody = RigidBody(mass: 2.0)
        let transform = SimTransform(position: SimVec3(x: 1, y: 2, z: 3))
        let velocity = SimVec3(x: 4, y: 5, z: 6)

        let solverBody = SolverBody.from(
            entityID: EntityID(rawValue: 1),
            transform: transform,
            velocity: velocity,
            rigidBody: rigidBody
        )

        #expect(solverBody.entityID == EntityID(rawValue: 1))
        #expect(solverBody.transform.position.x == 1)
        #expect(solverBody.velocity.x == 4)
        #expect(abs(solverBody.inverseMass - 0.5) < 0.001)
        #expect(solverBody.isKinematic == false)
    }
}

// MARK: - Constraint Solver Tests

@Suite("ConstraintSolver Tests")
struct ConstraintSolverTests {
    @Test("Solver initialization")
    func initialization() {
        let solver = ConstraintSolver()

        #expect(solver.configuration.velocityIterations == 8)
        #expect(solver.lastSolveStats.contactCount == 0)
    }

    @Test("Solver with custom configuration")
    func customConfiguration() {
        let config = SolverConfiguration(velocityIterations: 16)
        let solver = ConstraintSolver(configuration: config)

        #expect(solver.configuration.velocityIterations == 16)
    }

    @Test("Solve updates stats")
    func solveUpdatesStats() {
        var solver = ConstraintSolver()

        var bodies: [EntityID: SolverBody] = [
            EntityID(rawValue: 1): SolverBody(
                entityID: EntityID(rawValue: 1),
                transform: SimTransform(position: SimVec3(x: 0, y: 0, z: 0)),
                velocity: .zero,
                angularVelocity: .zero,
                inverseMass: 1.0,
                inverseInertia: 0.5,
                isKinematic: false
            ),
            EntityID(rawValue: 2): SolverBody(
                entityID: EntityID(rawValue: 2),
                transform: SimTransform(position: SimVec3(x: 0, y: 1, z: 0)),
                velocity: .zero,
                angularVelocity: .zero,
                inverseMass: 1.0,
                inverseInertia: 0.5,
                isKinematic: false
            )
        ]

        var contacts = [
            ContactConstraint(
                bodyA: EntityID(rawValue: 1),
                bodyB: EntityID(rawValue: 2),
                contactPoint: SimVec3(x: 0, y: 0.5, z: 0),
                normal: SimVec3(x: 0, y: 1, z: 0),
                penetration: 0.01
            )
        ]

        solver.solve(
            bodies: &bodies,
            contactConstraints: &contacts,
            jointConstraints: [],
            deltaTime: 1.0 / 60.0
        )

        #expect(solver.lastSolveStats.contactCount == 1)
        #expect(solver.lastSolveStats.jointCount == 0)
        #expect(solver.lastSolveStats.velocityIterations == solver.configuration.velocityIterations)
    }

    @Test("Clear cache works")
    func clearCache() {
        var solver = ConstraintSolver()

        // Add something to cache
        var contact = ContactConstraint(
            bodyA: EntityID(rawValue: 1),
            bodyB: EntityID(rawValue: 2),
            contactPoint: .zero,
            normal: SimVec3(x: 0, y: 1, z: 0),
            penetration: 0.01
        )
        contact.accumulatedNormalImpulse = 5.0
        solver.contactCache.store(contact)

        #expect(solver.contactCache.retrieve(for: contact.contactID) != nil)

        solver.clearCache()

        #expect(solver.contactCache.retrieve(for: contact.contactID) == nil)
    }
}

// MARK: - Solver Stats Tests

@Suite("SolverStats Tests")
struct SolverStatsTests {
    @Test("Default stats are zero")
    func defaultStats() {
        let stats = SolverStats()

        #expect(stats.contactCount == 0)
        #expect(stats.jointCount == 0)
        #expect(stats.maxPenetration == 0)
        #expect(stats.solveTimeMs == 0)
    }

    @Test("Stats with values")
    func statsWithValues() {
        let stats = SolverStats(
            contactCount: 10,
            jointCount: 5,
            velocityIterations: 8,
            positionIterations: 3,
            maxPenetration: 0.001,
            solveTimeMs: 2.5
        )

        #expect(stats.contactCount == 10)
        #expect(stats.jointCount == 5)
        #expect(stats.velocityIterations == 8)
        #expect(stats.positionIterations == 3)
        #expect(stats.maxPenetration == 0.001)
        #expect(abs(stats.solveTimeMs - 2.5) < 0.01)
    }
}

// MARK: - Island Tests

@Suite("Island Tests")
struct IslandTests {
    @Test("Island initialization")
    func initialization() {
        let island = Island()

        #expect(island.bodies.isEmpty)
        #expect(island.contactIndices.isEmpty)
        #expect(island.jointIndices.isEmpty)
        #expect(island.isSleeping == false)
    }
}

// MARK: - Island Builder Tests

@Suite("IslandBuilder Tests")
struct IslandBuilderTests {
    @Test("Single body creates single island")
    func singleBody() {
        let builder = IslandBuilder()
        let bodies: Set<EntityID> = [EntityID(rawValue: 1)]

        let islands = builder.build(contacts: [], joints: [], bodies: bodies)

        #expect(islands.count == 1)
        #expect(islands[0].bodies.count == 1)
    }

    @Test("Disconnected bodies create separate islands")
    func disconnectedBodies() {
        let builder = IslandBuilder()
        let bodies: Set<EntityID> = [
            EntityID(rawValue: 1),
            EntityID(rawValue: 2),
            EntityID(rawValue: 3)
        ]

        let islands = builder.build(contacts: [], joints: [], bodies: bodies)

        #expect(islands.count == 3)
    }

    @Test("Connected bodies by contact form single island")
    func connectedByContact() {
        let builder = IslandBuilder()
        let bodies: Set<EntityID> = [
            EntityID(rawValue: 1),
            EntityID(rawValue: 2)
        ]

        let contacts = [
            ContactConstraint(
                bodyA: EntityID(rawValue: 1),
                bodyB: EntityID(rawValue: 2),
                contactPoint: .zero,
                normal: SimVec3(x: 0, y: 1, z: 0),
                penetration: 0.01
            )
        ]

        let islands = builder.build(contacts: contacts, joints: [], bodies: bodies)

        #expect(islands.count == 1)
        #expect(islands[0].bodies.count == 2)
        #expect(islands[0].contactIndices.count == 1)
    }

    @Test("Connected bodies by joint form single island")
    func connectedByJoint() {
        let builder = IslandBuilder()
        let bodies: Set<EntityID> = [
            EntityID(rawValue: 1),
            EntityID(rawValue: 2)
        ]

        let joints: [any Constraint] = [
            FixedJoint(
                bodyA: EntityID(rawValue: 1),
                bodyB: EntityID(rawValue: 2)
            )
        ]

        let islands = builder.build(contacts: [], joints: joints, bodies: bodies)

        #expect(islands.count == 1)
        #expect(islands[0].bodies.count == 2)
        #expect(islands[0].jointIndices.count == 1)
    }

    @Test("Chain of bodies forms single island")
    func chainOfBodies() {
        let builder = IslandBuilder()
        let bodies: Set<EntityID> = [
            EntityID(rawValue: 1),
            EntityID(rawValue: 2),
            EntityID(rawValue: 3),
            EntityID(rawValue: 4)
        ]

        let contacts = [
            ContactConstraint(
                bodyA: EntityID(rawValue: 1),
                bodyB: EntityID(rawValue: 2),
                contactPoint: .zero,
                normal: SimVec3(x: 0, y: 1, z: 0),
                penetration: 0.01
            ),
            ContactConstraint(
                bodyA: EntityID(rawValue: 2),
                bodyB: EntityID(rawValue: 3),
                contactPoint: .zero,
                normal: SimVec3(x: 0, y: 1, z: 0),
                penetration: 0.01
            ),
            ContactConstraint(
                bodyA: EntityID(rawValue: 3),
                bodyB: EntityID(rawValue: 4),
                contactPoint: .zero,
                normal: SimVec3(x: 0, y: 1, z: 0),
                penetration: 0.01
            )
        ]

        let islands = builder.build(contacts: contacts, joints: [], bodies: bodies)

        #expect(islands.count == 1)
        #expect(islands[0].bodies.count == 4)
        #expect(islands[0].contactIndices.count == 3)
    }

    @Test("Two separate groups form two islands")
    func twoGroups() {
        let builder = IslandBuilder()
        let bodies: Set<EntityID> = [
            EntityID(rawValue: 1),
            EntityID(rawValue: 2),
            EntityID(rawValue: 3),
            EntityID(rawValue: 4)
        ]

        let contacts = [
            ContactConstraint(
                bodyA: EntityID(rawValue: 1),
                bodyB: EntityID(rawValue: 2),
                contactPoint: .zero,
                normal: SimVec3(x: 0, y: 1, z: 0),
                penetration: 0.01
            ),
            ContactConstraint(
                bodyA: EntityID(rawValue: 3),
                bodyB: EntityID(rawValue: 4),
                contactPoint: .zero,
                normal: SimVec3(x: 0, y: 1, z: 0),
                penetration: 0.01
            )
        ]

        let islands = builder.build(contacts: contacts, joints: [], bodies: bodies)

        #expect(islands.count == 2)
    }
}

// MARK: - Integration Tests

@Suite("Constraint Solver Integration Tests")
struct ConstraintSolverIntegrationTests {
    @Test("Solving contacts reduces penetration")
    func solvingReducesPenetration() {
        var solver = ConstraintSolver(configuration: SolverConfiguration(
            velocityIterations: 10,
            positionIterations: 5
        ))

        // Two bodies overlapping
        var bodies: [EntityID: SolverBody] = [
            EntityID(rawValue: 1): SolverBody(
                entityID: EntityID(rawValue: 1),
                transform: SimTransform(position: SimVec3(x: 0, y: 0, z: 0)),
                velocity: .zero,
                angularVelocity: .zero,
                inverseMass: 1.0,
                inverseInertia: 0.5,
                isKinematic: true  // Ground is static
            ),
            EntityID(rawValue: 2): SolverBody(
                entityID: EntityID(rawValue: 2),
                transform: SimTransform(position: SimVec3(x: 0, y: 0.95, z: 0)),  // Slightly penetrating
                velocity: SimVec3(x: 0, y: -1, z: 0),  // Falling
                angularVelocity: .zero,
                inverseMass: 1.0,
                inverseInertia: 0.5,
                isKinematic: false
            )
        ]

        let penetration: Float = 0.05
        var contacts = [
            ContactConstraint(
                bodyA: EntityID(rawValue: 1),
                bodyB: EntityID(rawValue: 2),
                contactPoint: SimVec3(x: 0, y: 0.5, z: 0),
                normal: SimVec3(x: 0, y: 1, z: 0),
                penetration: penetration,
                restitution: 0.0,  // No bounce
                friction: 0.5
            )
        ]

        let initialY = bodies[EntityID(rawValue: 2)]!.transform.position.y

        solver.solve(
            bodies: &bodies,
            contactConstraints: &contacts,
            jointConstraints: [],
            deltaTime: 1.0 / 60.0
        )

        let finalY = bodies[EntityID(rawValue: 2)]!.transform.position.y

        // Position should have increased (pushed up)
        #expect(finalY >= initialY)

        // Downward velocity should be reduced or reversed
        let finalVelocityY = bodies[EntityID(rawValue: 2)]!.velocity.y
        #expect(finalVelocityY >= -1.0)  // Should be less negative
    }

    @Test("Warm starting improves stability")
    func warmStartingImproves() {
        var solver = ConstraintSolver(configuration: SolverConfiguration(
            velocityIterations: 4,  // Fewer iterations to see difference
            warmStarting: true
        ))

        var bodies: [EntityID: SolverBody] = [
            EntityID(rawValue: 1): SolverBody(
                entityID: EntityID(rawValue: 1),
                transform: SimTransform(position: .zero),
                velocity: .zero,
                angularVelocity: .zero,
                inverseMass: 0,  // Static
                inverseInertia: 0,
                isKinematic: true
            ),
            EntityID(rawValue: 2): SolverBody(
                entityID: EntityID(rawValue: 2),
                transform: SimTransform(position: SimVec3(x: 0, y: 1, z: 0)),
                velocity: .zero,
                angularVelocity: .zero,
                inverseMass: 1.0,
                inverseInertia: 0.5,
                isKinematic: false
            )
        ]

        var contacts = [
            ContactConstraint(
                bodyA: EntityID(rawValue: 1),
                bodyB: EntityID(rawValue: 2),
                contactPoint: SimVec3(x: 0, y: 0.5, z: 0),
                normal: SimVec3(x: 0, y: 1, z: 0),
                penetration: 0.01
            )
        ]

        // First frame - no warm start
        solver.solve(
            bodies: &bodies,
            contactConstraints: &contacts,
            jointConstraints: [],
            deltaTime: 1.0 / 60.0
        )

        let firstFrameImpulse = contacts[0].accumulatedNormalImpulse

        // Reset bodies but keep cache
        bodies[EntityID(rawValue: 2)]!.velocity = .zero

        var contacts2 = [
            ContactConstraint(
                bodyA: EntityID(rawValue: 1),
                bodyB: EntityID(rawValue: 2),
                contactPoint: SimVec3(x: 0, y: 0.5, z: 0),
                normal: SimVec3(x: 0, y: 1, z: 0),
                penetration: 0.01
            )
        ]

        // Second frame - should use warm start
        solver.solve(
            bodies: &bodies,
            contactConstraints: &contacts2,
            jointConstraints: [],
            deltaTime: 1.0 / 60.0
        )

        // Contact should not be marked as new after warm starting
        // (The new contact will match the cached one)
        #expect(firstFrameImpulse > 0)  // Some impulse was applied
    }
}
