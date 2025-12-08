import Testing
import Foundation
@testable import NumenSimulation
import NumenCore

@Suite("Continuous Collision Detection Tests")
struct CCDTests {

    // MARK: - Time of Impact Tests

    @Suite("TimeOfImpact AABB Tests")
    struct TimeOfImpactAABBTests {

        @Test("AABB vs static AABB - head-on collision")
        func aabbVsStaticHeadOn() throws {
            let movingBounds = AxisAlignedBounds(
                center: SimVec3(x: 0, y: 0, z: 0),
                halfExtents: SimVec3(x: 0.5, y: 0.5, z: 0.5)
            )
            let velocity = SimVec3(x: 10, y: 0, z: 0)
            let staticBounds = AxisAlignedBounds(
                center: SimVec3(x: 5, y: 0, z: 0),
                halfExtents: SimVec3(x: 0.5, y: 0.5, z: 0.5)
            )

            let result = TimeOfImpact.aabbVsStaticAABB(
                movingBounds,
                velocity: velocity,
                staticBounds,
                maxTime: 1.0
            )

            #expect(result != nil, "Should detect collision")
            // Distance to travel: 5 - 0.5 - 0.5 = 4 units, velocity = 10, time = 0.4
            if let result {
                #expect(abs(result.time - 0.4) < 0.01, "TOI should be ~0.4")
                // Normal points in the direction of separation (X axis collision)
                #expect(abs(result.normal.x) > 0.9, "Normal should be along X axis")
            }
        }

        @Test("AABB vs static AABB - no collision (parallel miss)")
        func aabbVsStaticMiss() {
            let movingBounds = AxisAlignedBounds(
                center: SimVec3(x: 0, y: 0, z: 0),
                halfExtents: SimVec3(x: 0.5, y: 0.5, z: 0.5)
            )
            let velocity = SimVec3(x: 10, y: 0, z: 0)
            let staticBounds = AxisAlignedBounds(
                center: SimVec3(x: 5, y: 5, z: 0), // Offset in Y
                halfExtents: SimVec3(x: 0.5, y: 0.5, z: 0.5)
            )

            let result = TimeOfImpact.aabbVsStaticAABB(
                movingBounds,
                velocity: velocity,
                staticBounds,
                maxTime: 1.0
            )

            #expect(result == nil, "Should not detect collision")
        }

        @Test("AABB vs AABB - both moving toward each other")
        func aabbVsAabbBothMoving() throws {
            let boundsA = AxisAlignedBounds(
                center: SimVec3(x: 0, y: 0, z: 0),
                halfExtents: SimVec3(x: 0.5, y: 0.5, z: 0.5)
            )
            let velocityA = SimVec3(x: 5, y: 0, z: 0)

            let boundsB = AxisAlignedBounds(
                center: SimVec3(x: 5, y: 0, z: 0),
                halfExtents: SimVec3(x: 0.5, y: 0.5, z: 0.5)
            )
            let velocityB = SimVec3(x: -5, y: 0, z: 0)

            let result = TimeOfImpact.aabbVsAABB(
                boundsA,
                velocityA: velocityA,
                boundsB,
                velocityB: velocityB,
                maxTime: 1.0
            )

            #expect(result != nil, "Should detect collision")
            // Relative velocity = 10, distance = 4, time = 0.4
            if let result {
                #expect(abs(result.time - 0.4) < 0.01, "TOI should be ~0.4")
            }
        }

        @Test("AABB vs static AABB - already overlapping")
        func aabbVsStaticOverlapping() throws {
            let movingBounds = AxisAlignedBounds(
                center: SimVec3(x: 0, y: 0, z: 0),
                halfExtents: SimVec3(x: 1, y: 1, z: 1)
            )
            let velocity = SimVec3(x: 10, y: 0, z: 0)
            let staticBounds = AxisAlignedBounds(
                center: SimVec3(x: 0.5, y: 0, z: 0),
                halfExtents: SimVec3(x: 0.5, y: 0.5, z: 0.5)
            )

            let result = TimeOfImpact.aabbVsStaticAABB(
                movingBounds,
                velocity: velocity,
                staticBounds,
                maxTime: 1.0
            )

            #expect(result != nil, "Should detect overlap")
            if let result {
                #expect(result.time == 0, "TOI should be 0 for overlap")
            }
        }

        @Test("AABB vs static AABB - collision beyond maxTime")
        func aabbVsStaticBeyondMaxTime() {
            let movingBounds = AxisAlignedBounds(
                center: SimVec3(x: 0, y: 0, z: 0),
                halfExtents: SimVec3(x: 0.5, y: 0.5, z: 0.5)
            )
            let velocity = SimVec3(x: 10, y: 0, z: 0)
            let staticBounds = AxisAlignedBounds(
                center: SimVec3(x: 15, y: 0, z: 0), // Far away
                halfExtents: SimVec3(x: 0.5, y: 0.5, z: 0.5)
            )

            let result = TimeOfImpact.aabbVsStaticAABB(
                movingBounds,
                velocity: velocity,
                staticBounds,
                maxTime: 1.0
            )

            #expect(result == nil, "Should not detect collision beyond maxTime")
        }
    }

    @Suite("TimeOfImpact Sphere Tests")
    struct TimeOfImpactSphereTests {

        @Test("Sphere vs sphere - head-on collision")
        func sphereVsSphereHeadOn() throws {
            let result = TimeOfImpact.sphereVsSphere(
                centerA: SimVec3(x: 0, y: 0, z: 0),
                radiusA: 0.5,
                velocityA: SimVec3(x: 10, y: 0, z: 0),
                centerB: SimVec3(x: 5, y: 0, z: 0),
                radiusB: 0.5,
                velocityB: .zero,
                maxTime: 1.0
            )

            #expect(result != nil, "Should detect collision")
            // Distance = 5, combined radius = 1, time = 4/10 = 0.4
            if let result {
                #expect(abs(result.time - 0.4) < 0.01, "TOI should be ~0.4")
                #expect(result.normal.x < 0, "Normal should point from A to B")
            }
        }

        @Test("Sphere vs sphere - glancing collision")
        func sphereVsSphereGlancing() throws {
            let result = TimeOfImpact.sphereVsSphere(
                centerA: SimVec3(x: 0, y: 0, z: 0),
                radiusA: 0.5,
                velocityA: SimVec3(x: 10, y: 0, z: 0),
                centerB: SimVec3(x: 5, y: 0.8, z: 0), // Slightly offset
                radiusB: 0.5,
                velocityB: .zero,
                maxTime: 1.0
            )

            #expect(result != nil, "Should detect glancing collision")
        }

        @Test("Sphere vs sphere - miss")
        func sphereVsSphereMiss() {
            let result = TimeOfImpact.sphereVsSphere(
                centerA: SimVec3(x: 0, y: 0, z: 0),
                radiusA: 0.5,
                velocityA: SimVec3(x: 10, y: 0, z: 0),
                centerB: SimVec3(x: 5, y: 2, z: 0), // Too far offset
                radiusB: 0.5,
                velocityB: .zero,
                maxTime: 1.0
            )

            #expect(result == nil, "Should miss")
        }

        @Test("Sphere vs sphere - already overlapping")
        func sphereVsSphereOverlapping() throws {
            let result = TimeOfImpact.sphereVsSphere(
                centerA: SimVec3(x: 0, y: 0, z: 0),
                radiusA: 1.0,
                velocityA: SimVec3(x: 10, y: 0, z: 0),
                centerB: SimVec3(x: 0.5, y: 0, z: 0),
                radiusB: 1.0,
                velocityB: .zero,
                maxTime: 1.0
            )

            #expect(result != nil, "Should detect overlap")
            if let result {
                #expect(result.time == 0, "TOI should be 0 for overlap")
            }
        }
    }

    @Suite("TimeOfImpact Plane Tests")
    struct TimeOfImpactPlaneTests {

        @Test("Sphere vs plane - falling onto floor")
        func sphereVsPlane() throws {
            let result = TimeOfImpact.sphereVsPlane(
                center: SimVec3(x: 0, y: 5, z: 0),
                radius: 0.5,
                velocity: SimVec3(x: 0, y: -10, z: 0),
                planeNormal: SimVec3(x: 0, y: 1, z: 0),
                planeDistance: 0,
                maxTime: 1.0
            )

            #expect(result != nil, "Should detect collision with floor")
            // Height = 5, radius = 0.5, effective distance = 4.5, velocity = 10, time = 0.45
            if let result {
                #expect(abs(result.time - 0.45) < 0.01, "TOI should be ~0.45")
                #expect(result.normal.y > 0, "Normal should point up")
            }
        }

        @Test("Sphere vs plane - moving away")
        func sphereVsPlaneMovingAway() {
            let result = TimeOfImpact.sphereVsPlane(
                center: SimVec3(x: 0, y: 5, z: 0),
                radius: 0.5,
                velocity: SimVec3(x: 0, y: 10, z: 0), // Moving up
                planeNormal: SimVec3(x: 0, y: 1, z: 0),
                planeDistance: 0,
                maxTime: 1.0
            )

            #expect(result == nil, "Should not collide when moving away")
        }

        @Test("AABB vs plane")
        func aabbVsPlane() throws {
            let bounds = AxisAlignedBounds(
                center: SimVec3(x: 0, y: 5, z: 0),
                halfExtents: SimVec3(x: 1, y: 1, z: 1)
            )

            let result = TimeOfImpact.aabbVsPlane(
                bounds,
                velocity: SimVec3(x: 0, y: -10, z: 0),
                planeNormal: SimVec3(x: 0, y: 1, z: 0),
                planeDistance: 0,
                maxTime: 1.0
            )

            #expect(result != nil, "Should detect collision")
            // Effective radius for Y = 1, center height = 5, distance = 4, time = 0.4
            if let result {
                #expect(abs(result.time - 0.4) < 0.01, "TOI should be ~0.4")
            }
        }
    }

    @Suite("Swept Bounds Tests")
    struct SweptBoundsTests {

        @Test("Swept bounds expansion positive velocity")
        func sweptBoundsPositive() {
            let bounds = AxisAlignedBounds(
                center: SimVec3(x: 0, y: 0, z: 0),
                halfExtents: SimVec3(x: 1, y: 1, z: 1)
            )
            let velocity = SimVec3(x: 5, y: 3, z: 2)
            let deltaTime: Float = 1.0

            let swept = bounds.swept(velocity: velocity, deltaTime: deltaTime)

            // Original min: (-1, -1, -1), max: (1, 1, 1)
            // Displacement: (5, 3, 2)
            // Swept max: (6, 4, 3)
            #expect(swept.minimum.x == -1, "Min X should stay same")
            #expect(swept.minimum.y == -1, "Min Y should stay same")
            #expect(swept.minimum.z == -1, "Min Z should stay same")
            #expect(swept.maximum.x == 6, "Max X should expand")
            #expect(swept.maximum.y == 4, "Max Y should expand")
            #expect(swept.maximum.z == 3, "Max Z should expand")
        }

        @Test("Swept bounds expansion negative velocity")
        func sweptBoundsNegative() {
            let bounds = AxisAlignedBounds(
                center: SimVec3(x: 0, y: 0, z: 0),
                halfExtents: SimVec3(x: 1, y: 1, z: 1)
            )
            let velocity = SimVec3(x: -5, y: -3, z: -2)
            let deltaTime: Float = 1.0

            let swept = bounds.swept(velocity: velocity, deltaTime: deltaTime)

            #expect(swept.minimum.x == -6, "Min X should expand")
            #expect(swept.minimum.y == -4, "Min Y should expand")
            #expect(swept.minimum.z == -3, "Min Z should expand")
            #expect(swept.maximum.x == 1, "Max X should stay same")
            #expect(swept.maximum.y == 1, "Max Y should stay same")
            #expect(swept.maximum.z == 1, "Max Z should stay same")
        }
    }

    // MARK: - CCD Configuration Tests

    @Suite("CCDConfiguration Tests")
    struct CCDConfigurationTests {

        @Test("Default configuration is disabled")
        func defaultDisabled() {
            let config = CCDConfiguration()
            #expect(config.mode == .none)
        }

        @Test("Standard preset")
        func standardPreset() {
            let config = CCDConfiguration.standard
            #expect(config.mode == .sweep)
            #expect(config.velocityThreshold == 5.0)
            #expect(config.maxSubsteps == 4)
        }

        @Test("Projectile preset")
        func projectilePreset() {
            let config = CCDConfiguration.projectile
            #expect(config.mode == .speculative)
            #expect(config.velocityThreshold == 2.0)
            #expect(config.maxSubsteps == 8)
        }
    }

    // MARK: - NeedsCCD Tests

    @Suite("NeedsCCD Detection Tests")
    struct NeedsCCDTests {

        @Test("Needs CCD when velocity exceeds threshold and displacement exceeds radius")
        func needsCCDHighVelocity() {
            let config = CCDConfiguration.standard
            let velocity = SimVec3(x: 10, y: 0, z: 0) // Speed = 10 > threshold 5

            // Use larger deltaTime so displacement (10 * 0.1 = 1.0) > radius * 0.5 (0.5)
            let needs = ContinuousCollision.needsCCD(
                velocity: velocity,
                config: config,
                boundingRadius: 1.0,
                deltaTime: 0.1
            )

            #expect(needs == true)
        }

        @Test("Does not need CCD when velocity below threshold")
        func needsCCDLowVelocity() {
            let config = CCDConfiguration.standard
            let velocity = SimVec3(x: 2, y: 0, z: 0) // Speed = 2 < threshold 5

            let needs = ContinuousCollision.needsCCD(
                velocity: velocity,
                config: config,
                boundingRadius: 1.0,
                deltaTime: 1.0 / 60.0
            )

            #expect(needs == false)
        }

        @Test("Does not need CCD when mode is none")
        func needsCCDModeNone() {
            let config = CCDConfiguration.disabled
            let velocity = SimVec3(x: 100, y: 0, z: 0) // Very fast

            let needs = ContinuousCollision.needsCCD(
                velocity: velocity,
                config: config,
                boundingRadius: 1.0,
                deltaTime: 1.0 / 60.0
            )

            #expect(needs == false)
        }
    }

    // MARK: - Continuous Collision Sweep Tests

    @Suite("ContinuousCollision Sweep Tests")
    struct SweepTests {

        @Test("Sweep against solids finds collision")
        func sweepAgainstSolids() throws {
            let bounds = AxisAlignedBounds(
                center: SimVec3(x: 0, y: 0, z: 0),
                halfExtents: SimVec3(x: 0.5, y: 0.5, z: 0.5)
            )
            let velocity = SimVec3(x: 20, y: 0, z: 0)
            let entityID = EntityID(rawValue: 1)

            let solids = [
                StaticSolid(
                    bounds: AxisAlignedBounds(
                        center: SimVec3(x: 5, y: 0, z: 0),
                        halfExtents: SimVec3(x: 0.5, y: 2, z: 2)
                    )
                )
            ]

            let result = ContinuousCollision.sweepAgainstSolids(
                bounds: bounds,
                velocity: velocity,
                entityID: entityID,
                solids: solids,
                deltaTime: 1.0
            )

            #expect(result != nil, "Should find collision")
            if let result {
                #expect(result.entityID == entityID)
                #expect(result.solidIndex == 0)
                #expect(result.timeOfImpact > 0 && result.timeOfImpact < 1)
            }
        }

        @Test("Sweep against solids misses when no collision")
        func sweepAgainstSolidsMiss() {
            let bounds = AxisAlignedBounds(
                center: SimVec3(x: 0, y: 0, z: 0),
                halfExtents: SimVec3(x: 0.5, y: 0.5, z: 0.5)
            )
            let velocity = SimVec3(x: 20, y: 0, z: 0)
            let entityID = EntityID(rawValue: 1)

            let solids = [
                StaticSolid(
                    bounds: AxisAlignedBounds(
                        center: SimVec3(x: 5, y: 10, z: 0), // Offset in Y
                        halfExtents: SimVec3(x: 0.5, y: 2, z: 2)
                    )
                )
            ]

            let result = ContinuousCollision.sweepAgainstSolids(
                bounds: bounds,
                velocity: velocity,
                entityID: entityID,
                solids: solids,
                deltaTime: 1.0
            )

            #expect(result == nil, "Should not find collision")
        }

        @Test("Sweep finds earliest collision among multiple solids")
        func sweepFindsEarliest() throws {
            let bounds = AxisAlignedBounds(
                center: SimVec3(x: 0, y: 0, z: 0),
                halfExtents: SimVec3(x: 0.5, y: 0.5, z: 0.5)
            )
            let velocity = SimVec3(x: 20, y: 0, z: 0)
            let entityID = EntityID(rawValue: 1)

            let solids = [
                StaticSolid(
                    bounds: AxisAlignedBounds(
                        center: SimVec3(x: 10, y: 0, z: 0), // Farther
                        halfExtents: SimVec3(x: 0.5, y: 2, z: 2)
                    )
                ),
                StaticSolid(
                    bounds: AxisAlignedBounds(
                        center: SimVec3(x: 5, y: 0, z: 0), // Closer
                        halfExtents: SimVec3(x: 0.5, y: 2, z: 2)
                    )
                )
            ]

            let result = ContinuousCollision.sweepAgainstSolids(
                bounds: bounds,
                velocity: velocity,
                entityID: entityID,
                solids: solids,
                deltaTime: 1.0
            )

            #expect(result != nil, "Should find collision")
            if let result {
                #expect(result.solidIndex == 1, "Should hit closer solid (index 1)")
            }
        }
    }

    // MARK: - Entity vs Entity Tests

    @Suite("Entity vs Entity CCD Tests")
    struct EntityVsEntityTests {

        @Test("Two entities moving toward each other")
        func entitiesCollide() throws {
            let boundsA = AxisAlignedBounds(
                center: SimVec3(x: 0, y: 0, z: 0),
                halfExtents: SimVec3(x: 0.5, y: 0.5, z: 0.5)
            )
            let velocityA = SimVec3(x: 10, y: 0, z: 0)
            let entityA = EntityID(rawValue: 1)

            let boundsB = AxisAlignedBounds(
                center: SimVec3(x: 10, y: 0, z: 0),
                halfExtents: SimVec3(x: 0.5, y: 0.5, z: 0.5)
            )
            let velocityB = SimVec3(x: -10, y: 0, z: 0)
            let entityB = EntityID(rawValue: 2)

            let result = ContinuousCollision.sweepEntityVsEntity(
                boundsA: boundsA,
                velocityA: velocityA,
                entityA: entityA,
                boundsB: boundsB,
                velocityB: velocityB,
                entityB: entityB,
                deltaTime: 1.0
            )

            #expect(result != nil, "Should detect collision")
            if let result {
                #expect(result.entityID == entityA)
                #expect(result.otherEntityID == entityB)
                // Relative velocity = 20, distance = 9, time = 9/20 = 0.45
                #expect(result.timeOfImpact > 0 && result.timeOfImpact < 1)
            }
        }
    }

    // MARK: - Substepping Tests

    @Suite("Substepping Tests")
    struct SubsteppingTests {

        @Test("Substepping handles single collision")
        func substeppingSingleCollision() throws {
            let position = SimVec3(x: 0, y: 0, z: 0)
            let velocity = SimVec3(x: 20, y: 0, z: 0)
            let bounds = AxisAlignedBounds(
                center: position,
                halfExtents: SimVec3(x: 0.5, y: 0.5, z: 0.5)
            )
            let entityID = EntityID(rawValue: 1)
            let config = CCDConfiguration.standard

            let solids = [
                StaticSolid(
                    bounds: AxisAlignedBounds(
                        center: SimVec3(x: 5, y: 0, z: 0),
                        halfExtents: SimVec3(x: 0.5, y: 2, z: 2)
                    )
                )
            ]

            let result = ContinuousCollision.performSubstepping(
                position: position,
                velocity: velocity,
                bounds: bounds,
                entityID: entityID,
                solids: solids,
                config: config,
                deltaTime: 1.0,
                restitution: 0.0
            )

            #expect(!result.collisions.isEmpty, "Should have recorded collision")
            #expect(result.position.x < 5, "Should stop before solid")
            #expect(result.velocity.x <= 0, "Velocity should be stopped or reversed")
        }

        @Test("Substepping with no collision moves full distance")
        func substeppingNoCollision() throws {
            let position = SimVec3(x: 0, y: 0, z: 0)
            let velocity = SimVec3(x: 10, y: 0, z: 0)
            let bounds = AxisAlignedBounds(
                center: position,
                halfExtents: SimVec3(x: 0.5, y: 0.5, z: 0.5)
            )
            let entityID = EntityID(rawValue: 1)
            let config = CCDConfiguration.standard

            let solids: [StaticSolid] = []

            let result = ContinuousCollision.performSubstepping(
                position: position,
                velocity: velocity,
                bounds: bounds,
                entityID: entityID,
                solids: solids,
                config: config,
                deltaTime: 1.0,
                restitution: 0.0
            )

            #expect(result.collisions.isEmpty, "Should have no collisions")
            #expect(abs(result.position.x - 10) < 0.01, "Should move full distance")
            #expect(result.velocity == velocity, "Velocity should be unchanged")
        }
    }

    // MARK: - RigidBody CCD Integration Tests

    @Suite("RigidBody CCD Integration Tests")
    struct RigidBodyCCDTests {

        @Test("RigidBody has CCD configuration")
        func rigidBodyHasCCD() {
            var rb = RigidBody(mass: 1.0)
            #expect(rb.ccd.mode == .none, "Default should be none")

            rb.ccd = .standard
            #expect(rb.ccd.mode == .sweep)

            rb.ccd = .projectile
            #expect(rb.ccd.mode == .speculative)
        }

        @Test("RigidBody interpolation includes CCD")
        func rigidBodyInterpolation() {
            var rb1 = RigidBody(mass: 1.0)
            rb1.ccd = .disabled

            var rb2 = RigidBody(mass: 1.0)
            rb2.ccd = .projectile

            // At t < 0.5, should keep rb1's CCD
            let interpolatedLow = rb1.interpolated(to: rb2, t: 0.3)
            #expect(interpolatedLow.ccd.mode == .none)

            // At t >= 0.5, should use rb2's CCD
            let interpolatedHigh = rb1.interpolated(to: rb2, t: 0.7)
            #expect(interpolatedHigh.ccd.mode == .speculative)
        }
    }
}
