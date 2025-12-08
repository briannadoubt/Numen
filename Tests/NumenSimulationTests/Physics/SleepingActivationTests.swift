import Foundation
import Testing
@testable import NumenSimulation
@testable import NumenCore

// MARK: - Sleep Configuration Tests

@Suite("SleepConfiguration Tests")
struct SleepConfigurationTests {
    @Test("Default configuration has reasonable values")
    func defaultConfiguration() {
        let config = SleepConfiguration.default

        #expect(config.linearThreshold == 0.1)
        #expect(config.angularThreshold == 0.1)
        #expect(config.timeThreshold == 0.5)
        #expect(config.useIslands == true)
    }

    @Test("Aggressive configuration sleeps faster")
    func aggressiveConfiguration() {
        let config = SleepConfiguration.aggressive

        #expect(config.linearThreshold > SleepConfiguration.default.linearThreshold)
        #expect(config.timeThreshold < SleepConfiguration.default.timeThreshold)
    }

    @Test("Conservative configuration is more strict")
    func conservativeConfiguration() {
        let config = SleepConfiguration.conservative

        #expect(config.linearThreshold < SleepConfiguration.default.linearThreshold)
        #expect(config.timeThreshold > SleepConfiguration.default.timeThreshold)
    }

    @Test("Disabled configuration prevents sleeping")
    func disabledConfiguration() {
        let config = SleepConfiguration.disabled

        #expect(config.timeThreshold == Float.infinity)
        #expect(config.useIslands == false)
    }

    @Test("Custom configuration")
    func customConfiguration() {
        let config = SleepConfiguration(
            linearThreshold: 0.5,
            angularThreshold: 0.3,
            timeThreshold: 2.0,
            useIslands: false
        )

        #expect(config.linearThreshold == 0.5)
        #expect(config.angularThreshold == 0.3)
        #expect(config.timeThreshold == 2.0)
        #expect(config.useIslands == false)
    }

    @Test("Negative values are clamped")
    func negativeValues() {
        let config = SleepConfiguration(
            linearThreshold: -1.0,
            angularThreshold: -1.0,
            timeThreshold: -1.0
        )

        #expect(config.linearThreshold == 0)
        #expect(config.angularThreshold == 0)
        #expect(config.timeThreshold == 0)
    }

    @Test("Configuration is codable")
    func codable() throws {
        let config = SleepConfiguration(
            linearThreshold: 0.2,
            angularThreshold: 0.15,
            timeThreshold: 1.0,
            useIslands: true
        )

        let encoded = try JSONEncoder().encode(config)
        let decoded = try JSONDecoder().decode(SleepConfiguration.self, from: encoded)

        #expect(decoded.linearThreshold == config.linearThreshold)
        #expect(decoded.angularThreshold == config.angularThreshold)
        #expect(decoded.timeThreshold == config.timeThreshold)
        #expect(decoded.useIslands == config.useIslands)
    }
}

// MARK: - RigidBody Sleep State Tests

@Suite("RigidBody Sleep State Tests")
struct RigidBodySleepStateTests {
    @Test("Body starts awake")
    func startsAwake() {
        let body = RigidBody(mass: 1.0)

        #expect(body.isSleeping == false)
        #expect(body.canSleep == true)
        #expect(body.sleepTimer == 0)
    }

    @Test("Body can be put to sleep")
    func canSleep() {
        var body = RigidBody(mass: 1.0)
        body.angularVelocity = SimVec3(x: 1, y: 0, z: 0)
        body.accumulatedForce = SimVec3(x: 10, y: 0, z: 0)

        body.sleep()

        #expect(body.isSleeping == true)
        #expect(body.angularVelocity == .zero)
        #expect(body.accumulatedForce == .zero)
    }

    @Test("Body can be woken")
    func canWake() {
        var body = RigidBody(mass: 1.0)
        body.sleep()
        body.sleepTimer = 1.0

        body.wake()

        #expect(body.isSleeping == false)
        #expect(body.sleepTimer == 0)
    }

    @Test("canSleep false prevents sleeping")
    func canSleepFalse() {
        var body = RigidBody(mass: 1.0, canSleep: false)

        body.sleep()

        #expect(body.isSleeping == false)
    }

    @Test("Kinematic body cannot sleep")
    func kinematicCannotSleep() {
        var body = RigidBody.kinematic()

        body.sleep()

        #expect(body.isSleeping == false)
    }

    @Test("Force application wakes body")
    func forceWakesBody() {
        var body = RigidBody(mass: 1.0)
        body.sleep()

        body.addForce(SimVec3(x: 10, y: 0, z: 0))

        #expect(body.isSleeping == false)
    }

    @Test("Impulse application wakes body")
    func impulseWakesBody() {
        var body = RigidBody(mass: 1.0)
        body.sleep()

        body.applyImpulse(SimVec3(x: 5, y: 0, z: 0))

        #expect(body.isSleeping == false)
    }

    @Test("Torque application wakes body")
    func torqueWakesBody() {
        var body = RigidBody(mass: 1.0)
        body.sleep()

        body.addTorque(SimVec3(x: 1, y: 0, z: 0))

        #expect(body.isSleeping == false)
    }

    @Test("Angular impulse wakes body")
    func angularImpulseWakesBody() {
        var body = RigidBody(mass: 1.0)
        body.sleep()

        body.applyAngularImpulse(SimVec3(x: 1, y: 0, z: 0))

        #expect(body.isSleeping == false)
    }

    @Test("Zero force does not wake body")
    func zeroForceDoesNotWake() {
        var body = RigidBody(mass: 1.0)
        body.sleep()

        body.addForce(.zero)

        #expect(body.isSleeping == true)
    }

    @Test("Sleep timer accumulates when below thresholds")
    func sleepTimerAccumulates() {
        var body = RigidBody(mass: 1.0)
        let config = SleepConfiguration(
            linearThreshold: 0.1,
            angularThreshold: 0.1,
            timeThreshold: 1.0
        )

        // First update - timer starts
        _ = body.updateSleepState(
            linearVelocity: SimVec3(x: 0.05, y: 0, z: 0),
            config: config,
            deltaTime: 0.1
        )

        #expect(body.sleepTimer > 0)
        #expect(body.sleepTimer < config.timeThreshold)
    }

    @Test("Sleep timer resets when above thresholds")
    func sleepTimerResets() {
        var body = RigidBody(mass: 1.0)
        body.sleepTimer = 0.5
        let config = SleepConfiguration.default

        // Velocity above threshold
        _ = body.updateSleepState(
            linearVelocity: SimVec3(x: 1.0, y: 0, z: 0),
            config: config,
            deltaTime: 0.1
        )

        #expect(body.sleepTimer == 0)
    }

    @Test("Body transitions to sleep when timer exceeds threshold")
    func transitionsToSleep() {
        var body = RigidBody(mass: 1.0)
        let config = SleepConfiguration(
            linearThreshold: 0.1,
            angularThreshold: 0.1,
            timeThreshold: 0.2
        )

        // Accumulate enough time
        for _ in 0..<5 {
            let shouldSleep = body.updateSleepState(
                linearVelocity: .zero,
                config: config,
                deltaTime: 0.1
            )
            if shouldSleep {
                body.sleep()
                break
            }
        }

        #expect(body.isSleeping == true)
    }
}

// MARK: - SleepManager Tests

@Suite("SleepManager Tests")
struct SleepManagerTests {
    @Test("Manager initializes with default configuration")
    func defaultInit() {
        let manager = SleepManager()

        #expect(manager.configuration.linearThreshold == SleepConfiguration.default.linearThreshold)
        #expect(manager.wokenThisFrame.isEmpty)
        #expect(manager.sleptThisFrame.isEmpty)
    }

    @Test("Individual body sleeping")
    func individualSleeping() {
        var manager = SleepManager(configuration: SleepConfiguration(
            linearThreshold: 0.1,
            angularThreshold: 0.1,
            timeThreshold: 0.2,
            useIslands: false
        ))

        let entityID = EntityID(rawValue: 1)
        var bodies: [EntityID: RigidBody] = [
            entityID: RigidBody(mass: 1.0)
        ]
        let velocities: [EntityID: SimVec3] = [
            entityID: .zero
        ]

        // Simulate frames until body sleeps
        var didSleep = false
        for _ in 0..<10 {
            manager.updateSleepStates(
                bodies: &bodies,
                velocities: velocities,
                islands: nil,
                deltaTime: 0.1
            )
            // Check if body slept this frame
            if manager.sleptThisFrame.contains(entityID) {
                didSleep = true
                break
            }
        }

        #expect(bodies[entityID]?.isSleeping == true)
        #expect(didSleep == true)
    }

    @Test("Wake on collision")
    func wakeOnCollision() {
        var manager = SleepManager()

        let entityA = EntityID(rawValue: 1)
        let entityB = EntityID(rawValue: 2)

        var bodyA = RigidBody(mass: 1.0)
        bodyA.sleep()

        var bodies: [EntityID: RigidBody] = [
            entityA: bodyA,
            entityB: RigidBody(mass: 1.0)
        ]

        manager.wakeOnCollision(bodyA: entityA, bodyB: entityB, bodies: &bodies)

        #expect(bodies[entityA]?.isSleeping == false)
        #expect(manager.wokenThisFrame.contains(entityA))
    }

    @Test("Counting sleeping bodies")
    func countSleeping() {
        var bodyA = RigidBody(mass: 1.0)
        bodyA.sleep()
        var bodyB = RigidBody(mass: 1.0)
        bodyB.sleep()
        let bodyC = RigidBody(mass: 1.0)

        let bodies: [EntityID: RigidBody] = [
            EntityID(rawValue: 1): bodyA,
            EntityID(rawValue: 2): bodyB,
            EntityID(rawValue: 3): bodyC
        ]

        let manager = SleepManager()

        #expect(manager.countSleeping(in: bodies) == 2)
        #expect(manager.countAwake(in: bodies) == 1)
    }

    @Test("Disabled configuration skips sleep updates")
    func disabledSkipsUpdates() {
        var manager = SleepManager(configuration: .disabled)

        let entityID = EntityID(rawValue: 1)
        var bodies: [EntityID: RigidBody] = [
            entityID: RigidBody(mass: 1.0)
        ]
        let velocities: [EntityID: SimVec3] = [
            entityID: .zero
        ]

        // Many frames with zero velocity
        for _ in 0..<100 {
            manager.updateSleepStates(
                bodies: &bodies,
                velocities: velocities,
                islands: nil,
                deltaTime: 0.1
            )
        }

        // Should still be awake because sleeping is disabled
        #expect(bodies[entityID]?.isSleeping == false)
    }

    @Test("canSleep false body does not sleep")
    func canSleepFalseDoesNotSleep() {
        var manager = SleepManager(configuration: SleepConfiguration(
            linearThreshold: 0.1,
            angularThreshold: 0.1,
            timeThreshold: 0.1,
            useIslands: false
        ))

        let entityID = EntityID(rawValue: 1)
        var bodies: [EntityID: RigidBody] = [
            entityID: RigidBody(mass: 1.0, canSleep: false)
        ]
        let velocities: [EntityID: SimVec3] = [
            entityID: .zero
        ]

        for _ in 0..<10 {
            manager.updateSleepStates(
                bodies: &bodies,
                velocities: velocities,
                islands: nil,
                deltaTime: 0.1
            )
        }

        #expect(bodies[entityID]?.isSleeping == false)
    }
}

// MARK: - Island Sleep Tests

@Suite("Island Sleep Tests")
struct IslandSleepTests {
    @Test("Island sleeps only when all bodies ready")
    func islandSleepsTogether() {
        var manager = SleepManager(configuration: SleepConfiguration(
            linearThreshold: 0.1,
            angularThreshold: 0.1,
            timeThreshold: 0.2,
            useIslands: true
        ))

        let entity1 = EntityID(rawValue: 1)
        let entity2 = EntityID(rawValue: 2)

        var bodies: [EntityID: RigidBody] = [
            entity1: RigidBody(mass: 1.0),
            entity2: RigidBody(mass: 1.0)
        ]

        // Both bodies at rest
        let velocities: [EntityID: SimVec3] = [
            entity1: .zero,
            entity2: .zero
        ]

        var island = Island()
        island.bodies = [entity1, entity2]
        let islands = [island]

        // Simulate until both sleep
        for _ in 0..<10 {
            manager.updateSleepStates(
                bodies: &bodies,
                velocities: velocities,
                islands: islands,
                deltaTime: 0.1
            )
        }

        // Both should be sleeping
        #expect(bodies[entity1]?.isSleeping == true)
        #expect(bodies[entity2]?.isSleeping == true)
    }

    @Test("Island does not sleep if one body is moving")
    func islandAwakeIfOneMoving() {
        var manager = SleepManager(configuration: SleepConfiguration(
            linearThreshold: 0.1,
            angularThreshold: 0.1,
            timeThreshold: 0.2,
            useIslands: true
        ))

        let entity1 = EntityID(rawValue: 1)
        let entity2 = EntityID(rawValue: 2)

        var bodies: [EntityID: RigidBody] = [
            entity1: RigidBody(mass: 1.0),
            entity2: RigidBody(mass: 1.0)
        ]

        // One body is moving
        let velocities: [EntityID: SimVec3] = [
            entity1: .zero,
            entity2: SimVec3(x: 1.0, y: 0, z: 0)
        ]

        var island = Island()
        island.bodies = [entity1, entity2]
        let islands = [island]

        for _ in 0..<10 {
            manager.updateSleepStates(
                bodies: &bodies,
                velocities: velocities,
                islands: islands,
                deltaTime: 0.1
            )
        }

        // Neither should be sleeping
        #expect(bodies[entity1]?.isSleeping == false)
        #expect(bodies[entity2]?.isSleeping == false)
    }

    @Test("Island does not sleep if one body cannot sleep")
    func islandAwakeIfOneCannotSleep() {
        var manager = SleepManager(configuration: SleepConfiguration(
            linearThreshold: 0.1,
            angularThreshold: 0.1,
            timeThreshold: 0.2,
            useIslands: true
        ))

        let entity1 = EntityID(rawValue: 1)
        let entity2 = EntityID(rawValue: 2)

        var bodies: [EntityID: RigidBody] = [
            entity1: RigidBody(mass: 1.0, canSleep: true),
            entity2: RigidBody(mass: 1.0, canSleep: false)
        ]

        let velocities: [EntityID: SimVec3] = [
            entity1: .zero,
            entity2: .zero
        ]

        var island = Island()
        island.bodies = [entity1, entity2]
        let islands = [island]

        for _ in 0..<10 {
            manager.updateSleepStates(
                bodies: &bodies,
                velocities: velocities,
                islands: islands,
                deltaTime: 0.1
            )
        }

        // Neither should sleep because entity2 cannot sleep
        #expect(bodies[entity1]?.isSleeping == false)
        #expect(bodies[entity2]?.isSleeping == false)
    }

    @Test("Wake propagates through island")
    func wakePropagatesThroughIsland() {
        var manager = SleepManager()

        let entity1 = EntityID(rawValue: 1)
        let entity2 = EntityID(rawValue: 2)
        let entity3 = EntityID(rawValue: 3)

        var body1 = RigidBody(mass: 1.0)
        body1.sleep()
        var body2 = RigidBody(mass: 1.0)
        body2.sleep()
        var body3 = RigidBody(mass: 1.0)
        body3.sleep()

        var bodies: [EntityID: RigidBody] = [
            entity1: body1,
            entity2: body2,
            entity3: body3
        ]

        var island = Island()
        island.bodies = [entity1, entity2, entity3]
        let islands = [island]

        // Wake entity1 externally
        let awakened: Set<EntityID> = [entity1]

        manager.propagateWakes(
            bodies: &bodies,
            islands: islands,
            awakenedBodies: awakened
        )

        // All should be awake now
        #expect(bodies[entity1]?.isSleeping == false)
        #expect(bodies[entity2]?.isSleeping == false)
        #expect(bodies[entity3]?.isSleeping == false)
    }
}

// MARK: - WakeReason Tests

@Suite("WakeReason Tests")
struct WakeReasonTests {
    @Test("All wake reasons exist")
    func allReasonsExist() {
        let reasons: [WakeReason] = [
            .forceApplied,
            .impulseApplied,
            .collision,
            .constraint,
            .manual,
            .islandPropagation
        ]

        #expect(reasons.count == 6)
    }

    @Test("WakeReason is codable")
    func codable() throws {
        let reason = WakeReason.collision

        let encoded = try JSONEncoder().encode(reason)
        let decoded = try JSONDecoder().decode(WakeReason.self, from: encoded)

        #expect(decoded == reason)
    }
}

// MARK: - Integration Tests

@Suite("Sleep Integration Tests")
struct SleepIntegrationTests {
    @Test("Sleeping body skips integration")
    func sleepingBodySkipsIntegration() {
        var body = RigidBody(mass: 1.0)
        body.addForce(SimVec3(x: 100, y: 0, z: 0))
        body.sleep()

        // Force should be cleared when sleeping
        #expect(body.accumulatedForce == .zero)
    }

    @Test("Rigid body interpolation includes sleep state")
    func interpolationIncludesSleep() {
        var bodyA = RigidBody(mass: 1.0)
        bodyA.sleepTimer = 0.5

        var bodyB = RigidBody(mass: 1.0)
        bodyB.sleep()
        bodyB.sleepTimer = 1.0

        let interpolated = bodyA.interpolated(to: bodyB, t: 0.5)

        // At t=0.5, discrete values snap to target
        #expect(interpolated.isSleeping == true)
        #expect(interpolated.sleepTimer == 0.75) // Lerped
    }
}
