import Foundation
import Testing
@testable import NumenCore
@testable import NumenSimulation

// MARK: - RigidBody Component Tests

@Test func rigidBodyInitializesWithMass() {
    let body = RigidBody(mass: 5.0)

    #expect(body.mass == 5.0)
    #expect(abs(body.inverseMass - 0.2) < 0.0001)
    #expect(body.isKinematic == false)
}

@Test func rigidBodyKinematicHasZeroInverseMass() {
    let body = RigidBody.kinematic()

    #expect(body.isKinematic == true)
    #expect(body.inverseMass == 0)
}

@Test func rigidBodyDynamicCreation() {
    let body = RigidBody.dynamic(mass: 10.0, drag: 0.5)

    #expect(body.mass == 10.0)
    #expect(body.isKinematic == false)
    #expect(body.linearDrag == 0.5)
}

// MARK: - Force Accumulation Tests

@Test func rigidBodyAccumulatesForce() {
    var body = RigidBody(mass: 2.0)

    body.addForce(SimVec3(x: 10, y: 0, z: 0))
    body.addForce(SimVec3(x: 0, y: 5, z: 0))

    #expect(body.accumulatedForce.x == 10)
    #expect(body.accumulatedForce.y == 5)
}

@Test func rigidBodyForceModeAccelerationIgnoresMass() {
    var body = RigidBody(mass: 10.0)

    // Acceleration mode: F = m * a, so stored force = 10 * 5 = 50
    body.addForce(SimVec3(x: 5, y: 0, z: 0), mode: .acceleration)

    #expect(body.accumulatedForce.x == 50)
}

@Test func rigidBodyComputesAccelerationFromForce() {
    var body = RigidBody(mass: 2.0)
    body.addForce(SimVec3(x: 10, y: 0, z: 0))

    let acceleration = body.computeAcceleration()

    // a = F/m = 10/2 = 5
    #expect(acceleration.x == 5)
}

@Test func rigidBodyClearsForces() {
    var body = RigidBody(mass: 1.0)
    body.addForce(SimVec3(x: 10, y: 20, z: 30))

    body.clearForces()

    #expect(body.accumulatedForce == .zero)
}

// MARK: - Impulse Tests

@Test func rigidBodyAppliesImpulse() {
    var body = RigidBody(mass: 2.0)

    body.applyImpulse(SimVec3(x: 10, y: 0, z: 0))

    #expect(body.pendingImpulse.x == 10)
}

@Test func rigidBodyComputesImpulseVelocityDelta() {
    var body = RigidBody(mass: 2.0)
    body.applyImpulse(SimVec3(x: 10, y: 0, z: 0))

    let velocityDelta = body.computeImpulseVelocityDelta()

    // Δv = impulse/m = 10/2 = 5
    #expect(velocityDelta.x == 5)
}

@Test func rigidBodyForceModeImpulseAccumulatesImpulse() {
    var body = RigidBody(mass: 4.0)

    body.addForce(SimVec3(x: 8, y: 0, z: 0), mode: .impulse)

    #expect(body.pendingImpulse.x == 8)
    #expect(body.accumulatedForce == .zero)
}

@Test func rigidBodyForceModeVelocityChangeScalesByMass() {
    var body = RigidBody(mass: 4.0)

    // Velocity change mode: impulse = force * mass
    body.addForce(SimVec3(x: 2, y: 0, z: 0), mode: .velocityChange)

    // Impulse should be 2 * 4 = 8
    #expect(body.pendingImpulse.x == 8)
}

@Test func rigidBodyClearsImpulses() {
    var body = RigidBody(mass: 1.0)
    body.applyImpulse(SimVec3(x: 10, y: 20, z: 30))

    body.clearImpulses()

    #expect(body.pendingImpulse == .zero)
}

// MARK: - Drag Force Tests

@Test func rigidBodyCalculatesDragForce() {
    let body = RigidBody(mass: 1.0, linearDrag: 0.5)
    let velocity = SimVec3(x: 10, y: 0, z: 0)

    let dragForce = body.calculateDragForce(velocity: velocity)

    // F = -drag * v * |v| = -0.5 * 10 * 10 = -50
    #expect(dragForce.x == -50)
    #expect(dragForce.y == 0)
    #expect(dragForce.z == 0)
}

@Test func rigidBodyDragForceZeroWithNoDrag() {
    let body = RigidBody(mass: 1.0, linearDrag: 0)
    let velocity = SimVec3(x: 10, y: 0, z: 0)

    let dragForce = body.calculateDragForce(velocity: velocity)

    #expect(dragForce == .zero)
}

@Test func rigidBodyDragForceZeroAtZeroVelocity() {
    let body = RigidBody(mass: 1.0, linearDrag: 0.5)

    let dragForce = body.calculateDragForce(velocity: .zero)

    #expect(dragForce == .zero)
}

// MARK: - Kinematic Body Tests

@Test func kinematicBodyIgnoresForces() {
    var body = RigidBody.kinematic()

    body.addForce(SimVec3(x: 1000, y: 0, z: 0))

    // Forces are ignored for kinematic bodies
    #expect(body.accumulatedForce == .zero)
}

@Test func kinematicBodyIgnoresImpulses() {
    var body = RigidBody.kinematic()

    body.applyImpulse(SimVec3(x: 1000, y: 0, z: 0))

    // Impulses are ignored for kinematic bodies
    #expect(body.pendingImpulse == .zero)
}

@Test func kinematicBodyComputeAccelerationReturnsZero() {
    var body = RigidBody.kinematic()
    body.accumulatedForce = SimVec3(x: 100, y: 0, z: 0) // Force set manually

    let acceleration = body.computeAcceleration()

    #expect(acceleration == .zero)
}

// MARK: - Force Generator Tests

@Test func dragForceGeneratorCalculatesForce() {
    let generator = DragForceGenerator(coefficient: 0.5)
    let velocity = SimVec3(x: 4, y: 0, z: 0)

    let force = generator.calculateForce(position: .zero, velocity: velocity, mass: 1.0)

    // F = -coefficient * v * |v| = -0.5 * 4 * 4 = -8
    #expect(force.x == -8)
}

@Test func springForceGeneratorAtRest() {
    let generator = SpringForceGenerator(
        anchor: SimVec3(x: 10, y: 0, z: 0),
        stiffness: 5.0,
        damping: 0,
        restLength: 0
    )

    let force = generator.calculateForce(
        position: SimVec3(x: 10, y: 0, z: 0),
        velocity: .zero,
        mass: 1.0
    )

    // At anchor point, displacement = 0, so force should be ~0
    #expect(abs(force.x) < 0.001)
    #expect(abs(force.y) < 0.001)
    #expect(abs(force.z) < 0.001)
}

@Test func springForceGeneratorPullsTowardAnchor() {
    let generator = SpringForceGenerator(
        anchor: SimVec3(x: 10, y: 0, z: 0),
        stiffness: 5.0,
        damping: 0,
        restLength: 0
    )

    let force = generator.calculateForce(
        position: SimVec3(x: 0, y: 0, z: 0),
        velocity: .zero,
        mass: 1.0
    )

    // Displacement = 10, force = stiffness * displacement = 5 * 10 = 50 toward +X
    #expect(force.x == 50)
}

@Test func springForceGeneratorWithRestLength() {
    let generator = SpringForceGenerator(
        anchor: SimVec3(x: 10, y: 0, z: 0),
        stiffness: 5.0,
        damping: 0,
        restLength: 5.0
    )

    let force = generator.calculateForce(
        position: SimVec3(x: 0, y: 0, z: 0),
        velocity: .zero,
        mass: 1.0
    )

    // Distance = 10, rest = 5, displacement = 5
    // Force = 5 * 5 = 25 toward +X
    #expect(force.x == 25)
}

@Test func springForceGeneratorWithDamping() {
    let generator = SpringForceGenerator(
        anchor: SimVec3(x: 10, y: 0, z: 0),
        stiffness: 0,
        damping: 2.0,
        restLength: 0
    )

    // Moving toward anchor at velocity 5
    let force = generator.calculateForce(
        position: SimVec3(x: 0, y: 0, z: 0),
        velocity: SimVec3(x: 5, y: 0, z: 0),
        mass: 1.0
    )

    // Damping opposes velocity along spring direction
    // F_damp = -damping * velocityAlongSpring * direction
    // Direction = (1, 0, 0), velocityAlongSpring = 5
    // F = -2 * 5 * (1, 0, 0) = (-10, 0, 0)
    #expect(force.x == -10)
}

@Test func explosionForceGeneratorAtRadius() {
    let generator = ExplosionForceGenerator(
        epicenter: .zero,
        maxForce: 100,
        radius: 10,
        falloff: 1.0
    )

    let force = generator.calculateForce(
        position: SimVec3(x: 10, y: 0, z: 0),
        velocity: .zero,
        mass: 1.0
    )

    // At exact radius, force should be zero (1 - 1)^1 = 0
    #expect(abs(force.x) < 0.001)
}

@Test func explosionForceGeneratorBeyondRadius() {
    let generator = ExplosionForceGenerator(
        epicenter: .zero,
        maxForce: 100,
        radius: 10
    )

    let force = generator.calculateForce(
        position: SimVec3(x: 20, y: 0, z: 0),
        velocity: .zero,
        mass: 1.0
    )

    // Beyond radius, no force
    #expect(force == .zero)
}

@Test func explosionForceGeneratorAtHalfRadius() {
    let generator = ExplosionForceGenerator(
        epicenter: .zero,
        maxForce: 100,
        radius: 10,
        falloff: 1.0,
        upwardLift: 0
    )

    let force = generator.calculateForce(
        position: SimVec3(x: 5, y: 0, z: 0),
        velocity: .zero,
        mass: 1.0
    )

    // At half radius with linear falloff: (1 - 0.5)^1 = 0.5
    // Force = 100 * 0.5 = 50 in +X direction
    #expect(force.x == 50)
}

@Test func constantForceGeneratorAppliesConstantForce() {
    let generator = ConstantForceGenerator(force: SimVec3(x: 10, y: 5, z: 0))

    let force = generator.calculateForce(
        position: SimVec3(x: 100, y: 200, z: 300),
        velocity: SimVec3(x: 1, y: 2, z: 3),
        mass: 50.0
    )

    // Force is constant regardless of position, velocity, mass
    #expect(force.x == 10)
    #expect(force.y == 5)
    #expect(force.z == 0)
}

@Test func buoyancyForceAboveSurface() {
    let generator = BuoyancyForceGenerator(
        surfaceY: 0,
        fluidDensity: 1000,
        objectVolume: 1.0,
        objectHalfHeight: 0.5,
        gravityMagnitude: 10.0
    )

    let force = generator.calculateForce(
        position: SimVec3(x: 0, y: 2, z: 0), // Well above surface
        velocity: .zero,
        mass: 1.0
    )

    // Above surface, no buoyancy
    #expect(force == .zero)
}

@Test func buoyancyForceFullySubmerged() {
    let generator = BuoyancyForceGenerator(
        surfaceY: 10,
        fluidDensity: 1000,
        objectVolume: 1.0,
        objectHalfHeight: 0.5,
        gravityMagnitude: 10.0
    )

    let force = generator.calculateForce(
        position: SimVec3(x: 0, y: 0, z: 0), // Well below surface
        velocity: .zero,
        mass: 1.0
    )

    // Fully submerged: F = density * volume * gravity = 1000 * 1.0 * 10 = 10000
    #expect(force.y == 10000)
}

// MARK: - RigidBody Interpolation Tests

@Test func rigidBodyInterpolation() {
    let a = RigidBody(mass: 1.0, linearDrag: 0.0)
    let b = RigidBody(mass: 3.0, linearDrag: 0.4)

    let interpolated = a.interpolated(to: b, t: 0.5)

    #expect(interpolated.mass == 2.0)
    #expect(interpolated.linearDrag == 0.2)
}

// MARK: - EntityState RigidBody Tests

@Test func entityStateIncludesRigidBody() {
    var state = EntityState(id: 1)
    state.rigidBody = RigidBody(mass: 5.0)

    #expect(state.rigidBody != nil)
    #expect(state.rigidBody?.mass == 5.0)
}

@Test func entityStateInterpolatesRigidBody() {
    var stateA = EntityState(id: 1)
    stateA.rigidBody = RigidBody(mass: 2.0)

    var stateB = EntityState(id: 1)
    stateB.rigidBody = RigidBody(mass: 4.0)

    let interpolated = stateA.interpolated(to: stateB, t: 0.5)

    #expect(interpolated.rigidBody?.mass == 3.0)
}

// MARK: - Force at Point (Torque) Tests

@Test func rigidBodyAddForceAtPointGeneratesTorque() {
    var body = RigidBody(mass: 1.0)

    // Force applied 1 unit to the right of center
    body.addForceAtPoint(
        SimVec3(x: 0, y: 10, z: 0), // Force in +Y
        at: SimVec3(x: 1, y: 0, z: 0), // Point at +X
        centerOfMass: .zero
    )

    // Linear force should be accumulated
    #expect(body.accumulatedForce.y == 10)

    // Torque = r × F = (1,0,0) × (0,10,0) = (0,0,10)
    #expect(body.accumulatedTorque.z == 10)
}

@Test func rigidBodyImpulseAtPointGeneratesAngularImpulse() {
    var body = RigidBody(mass: 1.0)

    body.applyImpulseAtPoint(
        SimVec3(x: 0, y: 10, z: 0), // Impulse in +Y
        at: SimVec3(x: 1, y: 0, z: 0), // Point at +X
        centerOfMass: .zero
    )

    // Linear impulse should be accumulated
    #expect(body.pendingImpulse.y == 10)

    // Angular impulse = r × p = (1,0,0) × (0,10,0) = (0,0,10)
    #expect(body.accumulatedTorque.z == 10)
}
