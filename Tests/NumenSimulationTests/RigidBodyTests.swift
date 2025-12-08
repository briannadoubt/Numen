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
    #expect(body.pendingAngularImpulse.z == 10)
}

// MARK: - Rotational Dynamics Tests

@Test func rigidBodyAngularVelocityInitializesToZero() {
    let body = RigidBody(mass: 1.0)
    #expect(body.angularVelocity == .zero)
}

@Test func rigidBodyAngularDragDefaultValue() {
    let body = RigidBody(mass: 1.0)
    #expect(body.angularDrag == 0.05)
}

@Test func rigidBodyAddTorqueAccumulates() {
    var body = RigidBody(mass: 1.0)

    body.addTorque(SimVec3(x: 10, y: 0, z: 0))
    body.addTorque(SimVec3(x: 0, y: 5, z: 0))

    #expect(body.accumulatedTorque.x == 10)
    #expect(body.accumulatedTorque.y == 5)
}

@Test func rigidBodyApplyAngularImpulse() {
    var body = RigidBody(mass: 1.0)

    body.applyAngularImpulse(SimVec3(x: 10, y: 0, z: 0))

    #expect(body.pendingAngularImpulse.x == 10)
}

@Test func rigidBodyComputeAngularAcceleration() {
    var body = RigidBody(mass: 1.0, inertiaTensor: .sphere(radius: 1.0, mass: 1.0))

    body.addTorque(SimVec3(x: 10, y: 0, z: 0))

    let angularAccel = body.computeAngularAcceleration()

    // For a unit sphere with mass 1: I = 0.4
    // α = τ / I = 10 / 0.4 = 25
    #expect(abs(angularAccel.x - 25) < 0.1)
}

@Test func rigidBodyComputeAngularImpulseVelocityDelta() {
    var body = RigidBody(mass: 1.0, inertiaTensor: .sphere(radius: 1.0, mass: 1.0))

    body.applyAngularImpulse(SimVec3(x: 10, y: 0, z: 0))

    let delta = body.computeAngularImpulseVelocityDelta()

    // For a unit sphere with mass 1: I = 0.4
    // Δω = L / I = 10 / 0.4 = 25
    #expect(abs(delta.x - 25) < 0.1)
}

@Test func rigidBodyFreezeRotationConstraints() {
    let body = RigidBody(mass: 1.0, freezeRotation: [.x, .z])

    let velocity = SimVec3(x: 5, y: 10, z: 3)
    let constrained = body.applyFreezeConstraints(to: velocity)

    #expect(constrained.x == 0)
    #expect(constrained.y == 10)
    #expect(constrained.z == 0)
}

@Test func rigidBodyCalculateAngularDragTorque() {
    let body = RigidBody(mass: 1.0, angularDrag: 0.5)

    let dragTorque = body.calculateAngularDragTorque(angularVelocity: SimVec3(x: 10, y: 0, z: 0))

    // τ = -c * ω = -0.5 * 10 = -5
    #expect(dragTorque.x == -5)
}

@Test func rigidBodyClearsAngularImpulses() {
    var body = RigidBody(mass: 1.0)
    body.applyAngularImpulse(SimVec3(x: 10, y: 20, z: 30))

    body.clearImpulses()

    #expect(body.pendingAngularImpulse == .zero)
}

@Test func kinematicBodyIgnoresTorque() {
    var body = RigidBody.kinematic()

    body.addTorque(SimVec3(x: 1000, y: 0, z: 0))

    #expect(body.accumulatedTorque == .zero)
}

@Test func kinematicBodyIgnoresAngularImpulse() {
    var body = RigidBody.kinematic()

    body.applyAngularImpulse(SimVec3(x: 1000, y: 0, z: 0))

    #expect(body.pendingAngularImpulse == .zero)
}

// MARK: - Inertia Tensor Tests

@Test func inertiaTensorSphere() {
    let tensor = InertiaTensor.sphere(radius: 1.0, mass: 1.0)

    // I = (2/5) * m * r² = 0.4
    let expected: Float = 0.4
    #expect(abs(tensor.diagonal.x - expected) < 0.001)
    #expect(abs(tensor.diagonal.y - expected) < 0.001)
    #expect(abs(tensor.diagonal.z - expected) < 0.001)
}

@Test func inertiaTensorBox() {
    let tensor = InertiaTensor.box(width: 2.0, height: 1.0, depth: 1.0, mass: 12.0)

    // Ixx = (1/12) * m * (h² + d²) = (1/12) * 12 * (1 + 1) = 2
    // Iyy = (1/12) * m * (w² + d²) = (1/12) * 12 * (4 + 1) = 5
    // Izz = (1/12) * m * (w² + h²) = (1/12) * 12 * (4 + 1) = 5
    #expect(abs(tensor.diagonal.x - 2) < 0.001)
    #expect(abs(tensor.diagonal.y - 5) < 0.001)
    #expect(abs(tensor.diagonal.z - 5) < 0.001)
}

@Test func inertiaTensorCylinder() {
    let tensor = InertiaTensor.cylinder(radius: 1.0, height: 2.0, mass: 12.0)

    // Iaxis (Y) = (1/2) * m * r² = 6
    #expect(abs(tensor.diagonal.y - 6) < 0.001)
    // Iperp (X, Z) should be larger
    #expect(tensor.diagonal.x > tensor.diagonal.y)
    #expect(tensor.diagonal.z > tensor.diagonal.y)
}

@Test func inertiaTensorApplyInverse() {
    let tensor = InertiaTensor(diagonal: SimVec3(x: 2, y: 4, z: 8))

    let torque = SimVec3(x: 10, y: 20, z: 40)
    let angularAccel = tensor.applyInverse(to: torque)

    #expect(angularAccel.x == 5)  // 10 / 2
    #expect(angularAccel.y == 5)  // 20 / 4
    #expect(angularAccel.z == 5)  // 40 / 8
}

// MARK: - Axis Mask Tests

@Test func axisMaskNone() {
    let mask = AxisMask.none
    #expect(!mask.contains(.x))
    #expect(!mask.contains(.y))
    #expect(!mask.contains(.z))
}

@Test func axisMaskAll() {
    let mask = AxisMask.all
    #expect(mask.contains(.x))
    #expect(mask.contains(.y))
    #expect(mask.contains(.z))
}

@Test func axisMaskHorizontal() {
    let mask = AxisMask.horizontal
    #expect(mask.contains(.x))
    #expect(!mask.contains(.y))
    #expect(mask.contains(.z))
}

// MARK: - Quaternion Integration Tests

@Test func quaternionIntegrationWithZeroVelocity() {
    let q = SimQuaternion.identity
    let result = q.integrated(angularVelocity: .zero, deltaTime: 1.0)

    #expect(abs(result.x) < 0.001)
    #expect(abs(result.y) < 0.001)
    #expect(abs(result.z) < 0.001)
    #expect(abs(result.w - 1.0) < 0.001)
}

@Test func quaternionIntegrationWithYawVelocity() {
    let q = SimQuaternion.identity
    // Rotate around Y axis at pi/2 rad/s for 1 second = 90 degrees
    let result = q.integrated(angularVelocity: SimVec3(x: 0, y: Float.pi / 2, z: 0), deltaTime: 1.0)

    // Should be approximately a 90-degree rotation around Y
    // For a Y-axis rotation of 90°, w ≈ cos(45°), y ≈ sin(45°)
    let expectedW = Float(cos(Double.pi / 4))
    let expectedY = Float(sin(Double.pi / 4))

    #expect(abs(result.w - expectedW) < 0.1)
    #expect(abs(result.y - expectedY) < 0.1)
}

@Test func quaternionEulerAnglesExtraction() {
    // Create a quaternion from known Euler angles
    let yaw: Float = 0.5
    let pitch: Float = 0.3
    let roll: Float = 0.2
    let q = SimQuaternion(yaw: yaw, pitch: pitch, roll: roll)

    let euler = q.eulerAngles

    // X = pitch, Y = yaw, Z = roll
    // Use slightly larger tolerance for floating-point precision
    #expect(abs(euler.x - pitch) < 0.02)
    #expect(abs(euler.y - yaw) < 0.02)
    #expect(abs(euler.z - roll) < 0.02)
}

// MARK: - Entity State Orientation Tests

@Test func entityStateOrientationDefaultNil() {
    let state = EntityState(id: 1)
    #expect(state.orientation == nil)
}

@Test func entityStateOrientationInterpolation() {
    var stateA = EntityState(id: 1)
    stateA.orientation = SimQuaternion.identity

    var stateB = EntityState(id: 1)
    stateB.orientation = SimQuaternion(yaw: Float.pi / 2, pitch: 0, roll: 0)

    let interpolated = stateA.interpolated(to: stateB, t: 0.5)

    // Should be roughly halfway between identity and 90° yaw
    #expect(interpolated.orientation != nil)
    let euler = interpolated.orientation!.eulerAngles
    #expect(abs(euler.y - Float.pi / 4) < 0.1)
}
