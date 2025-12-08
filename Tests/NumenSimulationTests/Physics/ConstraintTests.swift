import Testing
import Foundation
import NumenCore
@testable import NumenSimulation

// MARK: - Joint Limits Tests

@Suite("JointLimits Tests")
struct JointLimitsTests {
    @Test("Limits contains value")
    func containsValue() {
        let limits = JointLimits(min: -1, max: 1)

        #expect(limits.contains(0))
        #expect(limits.contains(-1))
        #expect(limits.contains(1))
        #expect(!limits.contains(-2))
        #expect(!limits.contains(2))
    }

    @Test("Limits clamp value")
    func clampValue() {
        let limits = JointLimits(min: -1, max: 1)

        #expect(limits.clamp(0) == 0)
        #expect(limits.clamp(-2) == -1)
        #expect(limits.clamp(2) == 1)
    }

    @Test("Limits violation")
    func violation() {
        let limits = JointLimits(min: -1, max: 1)

        #expect(limits.violation(0) == 0)
        #expect(limits.violation(-2) == -1)  // Below min by 1
        #expect(limits.violation(2) == 1)    // Above max by 1
    }

    @Test("Limits from degrees")
    func fromDegrees() {
        let limits = JointLimits.degrees(min: -90, max: 90)

        #expect(abs(limits.min + Float.pi / 2) < 0.001)
        #expect(abs(limits.max - Float.pi / 2) < 0.001)
    }
}

// MARK: - Joint Motor Tests

@Suite("JointMotor Tests")
struct JointMotorTests {
    @Test("Motor initialization")
    func initialization() {
        let motor = JointMotor(targetVelocity: 2.0, maxForce: 100)

        #expect(motor.targetVelocity == 2.0)
        #expect(motor.maxForce == 100)
        #expect(motor.enabled)
    }

    @Test("Disabled motor")
    func disabledMotor() {
        let motor = JointMotor.disabled

        #expect(!motor.enabled)
        #expect(motor.targetVelocity == 0)
        #expect(motor.maxForce == 0)
    }
}

// MARK: - Break Settings Tests

@Suite("BreakSettings Tests")
struct BreakSettingsTests {
    @Test("Unbreakable settings")
    func unbreakable() {
        let settings = BreakSettings.unbreakable

        #expect(!settings.shouldBreak(force: 1000, torque: 1000))
    }

    @Test("Break by force")
    func breakByForce() {
        let settings = BreakSettings(breakForce: 100)

        #expect(!settings.shouldBreak(force: 50, torque: 0))
        #expect(settings.shouldBreak(force: 100, torque: 0))
        #expect(settings.shouldBreak(force: 150, torque: 0))
    }

    @Test("Break by torque")
    func breakByTorque() {
        let settings = BreakSettings(breakTorque: 50)

        #expect(!settings.shouldBreak(force: 0, torque: 25))
        #expect(settings.shouldBreak(force: 0, torque: 50))
        #expect(settings.shouldBreak(force: 0, torque: 100))
    }
}

// MARK: - Fixed Joint Tests

@Suite("FixedJoint Tests")
struct FixedJointTests {
    @Test("Fixed joint creation")
    func creation() {
        let joint = FixedJoint(
            bodyA: EntityID(rawValue: 1),
            bodyB: EntityID(rawValue: 2),
            anchorA: SimVec3(x: 1, y: 0, z: 0),
            anchorB: SimVec3(x: -1, y: 0, z: 0)
        )

        #expect(joint.constraintType == .fixed)
        #expect(joint.bodyA?.rawValue == 1)
        #expect(joint.bodyB.rawValue == 2)
        #expect(joint.isEnabled)
    }

    @Test("Fixed joint weld factory")
    func weldFactory() {
        let joint = FixedJoint.weld(
            EntityID(rawValue: 1),
            to: EntityID(rawValue: 2),
            breakForce: 100
        )

        #expect(joint.breakSettings.breakForce == 100)
    }

    @Test("Fixed joint computes position error")
    func positionError() {
        let joint = FixedJoint(
            bodyA: nil,
            bodyB: EntityID(rawValue: 1),
            anchorA: SimVec3.zero,
            anchorB: SimVec3.zero
        )

        let transformA = SimTransform.identity
        let transformB = SimTransform(position: SimVec3(x: 1, y: 0, z: 0))

        let error = joint.computeError(stateA: transformA, stateB: transformB)

        // Error is worldA - worldB = (0,0,0) - (1,0,0) = (-1,0,0)
        #expect(error.x == -1)
    }

    @Test("Fixed joint world anchor")
    func worldAnchor() {
        let joint = FixedJoint(
            bodyA: nil,
            bodyB: EntityID(rawValue: 1),
            anchorA: SimVec3(x: 1, y: 0, z: 0),
            anchorB: SimVec3.zero
        )

        let transform = SimTransform(position: SimVec3(x: 10, y: 0, z: 0))
        let worldAnchor = joint.worldAnchorA(transform: transform)

        #expect(worldAnchor.x == 11)
    }
}

// MARK: - Hinge Joint Tests

@Suite("HingeJoint Tests")
struct HingeJointTests {
    @Test("Hinge joint creation")
    func creation() {
        let joint = HingeJoint(
            bodyA: EntityID(rawValue: 1),
            bodyB: EntityID(rawValue: 2),
            axisA: SimVec3(x: 0, y: 1, z: 0)
        )

        #expect(joint.constraintType == .hinge)
        #expect(joint.axisA.y == 1)
    }

    @Test("Y-axis hinge factory")
    func yAxisFactory() {
        let joint = HingeJoint.yAxis(
            bodyA: nil,
            bodyB: EntityID(rawValue: 1)
        )

        #expect(joint.axisA.y == 1)
        #expect(joint.axisB.y == 1)
    }

    @Test("X-axis hinge factory")
    func xAxisFactory() {
        let joint = HingeJoint.xAxis(
            bodyA: nil,
            bodyB: EntityID(rawValue: 1)
        )

        #expect(joint.axisA.x == 1)
    }

    @Test("Hinge with limits")
    func withLimits() {
        let joint = HingeJoint(
            bodyA: nil,
            bodyB: EntityID(rawValue: 1)
        ).withLimits(minDegrees: 0, maxDegrees: 90)

        #expect(joint.limits != nil)
        #expect(abs(joint.limits!.max - Float.pi / 2) < 0.001)
    }

    @Test("Hinge with motor")
    func withMotor() {
        let joint = HingeJoint(
            bodyA: nil,
            bodyB: EntityID(rawValue: 1)
        ).withMotor(targetVelocity: 1.0, maxForce: 50)

        #expect(joint.motor != nil)
        #expect(joint.motor!.targetVelocity == 1.0)
    }

    @Test("Hinge current angle at identity")
    func currentAngleIdentity() {
        let joint = HingeJoint.yAxis(
            bodyA: nil,
            bodyB: EntityID(rawValue: 1)
        )

        let angle = joint.currentAngle(
            orientationA: .identity,
            orientationB: .identity
        )

        #expect(abs(angle) < 0.01)
    }
}

// MARK: - Ball Joint Tests

@Suite("BallJoint Tests")
struct BallJointTests {
    @Test("Ball joint creation")
    func creation() {
        let joint = BallJoint.simple(
            bodyA: EntityID(rawValue: 1),
            bodyB: EntityID(rawValue: 2)
        )

        #expect(joint.constraintType == .ball)
        #expect(joint.swingLimit == nil)
        #expect(joint.twistLimits == nil)
    }

    @Test("Ball joint shoulder preset")
    func shoulderPreset() {
        let joint = BallJoint.shoulder(
            bodyA: nil,
            bodyB: EntityID(rawValue: 1)
        )

        #expect(joint.swingLimit != nil)
        #expect(joint.twistLimits != nil)
    }

    @Test("Ball joint hip preset")
    func hipPreset() {
        let joint = BallJoint.hip(
            bodyA: nil,
            bodyB: EntityID(rawValue: 1)
        )

        #expect(joint.swingLimit != nil)
        #expect(joint.swingLimit! < Float.pi / 2)  // More limited than shoulder
    }

    @Test("Ball joint with swing limit")
    func withSwingLimit() {
        let joint = BallJoint.simple(
            bodyA: nil,
            bodyB: EntityID(rawValue: 1)
        ).withSwingLimit(degrees: 45)

        #expect(joint.swingLimit != nil)
        #expect(abs(joint.swingLimit! - Float.pi / 4) < 0.001)
    }

    @Test("Ball joint swing angle at identity")
    func swingAngleIdentity() {
        let joint = BallJoint.simple(
            bodyA: nil,
            bodyB: EntityID(rawValue: 1)
        )

        let angle = joint.swingAngle(
            orientationA: .identity,
            orientationB: .identity
        )

        #expect(abs(angle) < 0.01)
    }
}

// MARK: - Slider Joint Tests

@Suite("SliderJoint Tests")
struct SliderJointTests {
    @Test("Slider joint creation")
    func creation() {
        let joint = SliderJoint(
            bodyA: nil,
            bodyB: EntityID(rawValue: 1),
            axis: SimVec3(x: 1, y: 0, z: 0)
        )

        #expect(joint.constraintType == .slider)
        #expect(joint.axis.x == 1)
    }

    @Test("Horizontal slider factory")
    func horizontalFactory() {
        let joint = SliderJoint.horizontal(
            bodyA: nil,
            bodyB: EntityID(rawValue: 1)
        )

        #expect(joint.axis.x == 1)
    }

    @Test("Vertical slider factory")
    func verticalFactory() {
        let joint = SliderJoint.vertical(
            bodyA: nil,
            bodyB: EntityID(rawValue: 1)
        )

        #expect(joint.axis.y == 1)
    }

    @Test("Slider with limits")
    func withLimits() {
        let joint = SliderJoint(
            bodyA: nil,
            bodyB: EntityID(rawValue: 1)
        ).withLimits(min: -1, max: 1)

        #expect(joint.limits != nil)
        #expect(joint.limits!.min == -1)
        #expect(joint.limits!.max == 1)
    }

    @Test("Slider current position")
    func currentPosition() {
        let joint = SliderJoint.horizontal(
            bodyA: nil,
            bodyB: EntityID(rawValue: 1)
        )

        let transformA = SimTransform.identity
        let transformB = SimTransform(position: SimVec3(x: 2, y: 0, z: 0))

        let position = joint.currentPosition(stateA: transformA, stateB: transformB)

        #expect(abs(position - 2) < 0.001)
    }
}

// MARK: - Distance Joint Tests

@Suite("DistanceJoint Tests")
struct DistanceJointTests {
    @Test("Distance joint creation")
    func creation() {
        let joint = DistanceJoint(
            bodyA: nil,
            bodyB: EntityID(rawValue: 1),
            distance: 5.0
        )

        #expect(joint.constraintType == .distance)
        #expect(joint.distance == 5.0)
    }

    @Test("Rod factory")
    func rodFactory() {
        let joint = DistanceJoint.rod(
            bodyA: nil,
            bodyB: EntityID(rawValue: 1),
            length: 3.0
        )

        #expect(joint.distance == 3.0)
        #expect(joint.minDistance == nil)
        #expect(joint.maxDistance == nil)
    }

    @Test("Rope factory")
    func ropeFactory() {
        let joint = DistanceJoint.rope(
            bodyA: nil,
            bodyB: EntityID(rawValue: 1),
            maxLength: 5.0
        )

        #expect(joint.minDistance == 0)
        #expect(joint.maxDistance == 5.0)
    }

    @Test("Chain factory")
    func chainFactory() {
        let joint = DistanceJoint.chain(
            bodyA: nil,
            bodyB: EntityID(rawValue: 1),
            minLength: 2.0,
            maxLength: 4.0
        )

        #expect(joint.minDistance == 2.0)
        #expect(joint.maxDistance == 4.0)
    }

    @Test("Distance joint current distance")
    func currentDistance() {
        let joint = DistanceJoint.rod(
            bodyA: nil,
            bodyB: EntityID(rawValue: 1),
            length: 5.0
        )

        let transformA = SimTransform.identity
        let transformB = SimTransform(position: SimVec3(x: 3, y: 4, z: 0))

        let distance = joint.currentDistance(stateA: transformA, stateB: transformB)

        #expect(abs(distance - 5.0) < 0.001)  // 3-4-5 triangle
    }

    @Test("Distance joint error when too long")
    func errorWhenTooLong() {
        let joint = DistanceJoint.rod(
            bodyA: nil,
            bodyB: EntityID(rawValue: 1),
            length: 1.0
        )

        let transformA = SimTransform.identity
        let transformB = SimTransform(position: SimVec3(x: 2, y: 0, z: 0))

        let error = joint.computeError(stateA: transformA, stateB: transformB)

        // Should point toward A (to shorten)
        #expect(error.length > 0)
        #expect(error.x > 0)  // Error direction is toward shortening
    }
}

// MARK: - Spring Joint Tests

@Suite("SpringJoint Tests")
struct SpringJointTests {
    @Test("Spring joint creation")
    func creation() {
        let joint = SpringJoint(
            bodyA: nil,
            bodyB: EntityID(rawValue: 1),
            restLength: 1.0,
            stiffness: 100,
            damping: 10
        )

        #expect(joint.constraintType == .spring)
        #expect(joint.restLength == 1.0)
        #expect(joint.stiffness == 100)
        #expect(joint.damping == 10)
    }

    @Test("Soft spring factory")
    func softFactory() {
        let joint = SpringJoint.soft(
            bodyA: nil,
            bodyB: EntityID(rawValue: 1),
            restLength: 1.0
        )

        #expect(joint.stiffness == 50)
        #expect(joint.damping == 20)
    }

    @Test("Stiff spring factory")
    func stiffFactory() {
        let joint = SpringJoint.stiff(
            bodyA: nil,
            bodyB: EntityID(rawValue: 1),
            restLength: 1.0
        )

        #expect(joint.stiffness == 500)
    }

    @Test("Critically damped spring factory")
    func criticallyDampedFactory() {
        let joint = SpringJoint.criticallyDamped(
            bodyA: nil,
            bodyB: EntityID(rawValue: 1),
            restLength: 1.0,
            stiffness: 100
        )

        // Critical damping = 2 * sqrt(k)
        let expectedDamping = 2.0 * sqrt(Float(100))
        #expect(abs(joint.damping - expectedDamping) < 0.01)
    }

    @Test("Bungee factory")
    func bungeeFactory() {
        let joint = SpringJoint.bungee(
            bodyA: nil,
            bodyB: EntityID(rawValue: 1),
            restLength: 1.0
        )

        #expect(joint.minLength == 0)
        #expect(joint.maxLength == nil)
    }

    @Test("Spring current extension")
    func currentExtension() {
        let joint = SpringJoint(
            bodyA: nil,
            bodyB: EntityID(rawValue: 1),
            restLength: 1.0,
            stiffness: 100,
            damping: 10
        )

        let transformA = SimTransform.identity
        let transformB = SimTransform(position: SimVec3(x: 1.5, y: 0, z: 0))

        let ext = joint.currentExtension(stateA: transformA, stateB: transformB)

        #expect(abs(ext - 0.5) < 0.001)  // 1.5 - 1.0 = 0.5
    }

    @Test("Spring force when stretched")
    func forceWhenStretched() {
        let joint = SpringJoint(
            bodyA: nil,
            bodyB: EntityID(rawValue: 1),
            restLength: 1.0,
            stiffness: 100,
            damping: 0
        )

        let transformA = SimTransform.identity
        let transformB = SimTransform(position: SimVec3(x: 2.0, y: 0, z: 0))

        let force = joint.springForce(stateA: transformA, stateB: transformB)

        // Extension = 1.0, stiffness = 100, force = 100
        #expect(abs(force - 100) < 0.01)
    }

    @Test("Spring force at rest length")
    func forceAtRestLength() {
        let joint = SpringJoint(
            bodyA: nil,
            bodyB: EntityID(rawValue: 1),
            restLength: 1.0,
            stiffness: 100,
            damping: 0
        )

        let transformA = SimTransform.identity
        let transformB = SimTransform(position: SimVec3(x: 1.0, y: 0, z: 0))

        let force = joint.springForce(stateA: transformA, stateB: transformB)

        #expect(abs(force) < 0.01)
    }

    @Test("Spring with builder methods")
    func builderMethods() {
        let joint = SpringJoint(
            bodyA: nil,
            bodyB: EntityID(rawValue: 1),
            restLength: 1.0,
            stiffness: 100,
            damping: 10
        )
        .withStiffness(200)
        .withDamping(20)
        .withLimits(min: 0.5, max: 2.0)

        #expect(joint.stiffness == 200)
        #expect(joint.damping == 20)
        #expect(joint.minLength == 0.5)
        #expect(joint.maxLength == 2.0)
    }
}

// MARK: - Constraint State Tests

@Suite("ConstraintState Tests")
struct ConstraintStateTests {
    @Test("Initial state")
    func initialState() {
        let state = ConstraintState()

        #expect(state.accumulatedImpulse == .zero)
        #expect(state.accumulatedAngularImpulse == .zero)
        #expect(!state.isBroken)
        #expect(state.currentForce == 0)
        #expect(state.currentTorque == 0)
    }
}

// MARK: - Constraint Jacobian Tests

@Suite("ConstraintJacobian Tests")
struct ConstraintJacobianTests {
    @Test("Jacobian initialization")
    func initialization() {
        let jacobian = ConstraintJacobian(
            linearA: SimVec3(x: 1, y: 0, z: 0),
            angularA: SimVec3(x: 0, y: 1, z: 0),
            linearB: SimVec3(x: -1, y: 0, z: 0),
            angularB: SimVec3(x: 0, y: -1, z: 0)
        )

        #expect(jacobian.linearA.x == 1)
        #expect(jacobian.linearB.x == -1)
    }

    @Test("Default jacobian is zero")
    func defaultZero() {
        let jacobian = ConstraintJacobian()

        #expect(jacobian.linearA == .zero)
        #expect(jacobian.angularA == .zero)
        #expect(jacobian.linearB == .zero)
        #expect(jacobian.angularB == .zero)
    }
}

// MARK: - Constraint Impulse Tests

@Suite("ConstraintImpulse Tests")
struct ConstraintImpulseTests {
    @Test("Zero impulse")
    func zeroImpulse() {
        let impulse = ConstraintImpulse.zero

        #expect(impulse.linearA == .zero)
        #expect(impulse.angularA == .zero)
        #expect(impulse.linearB == .zero)
        #expect(impulse.angularB == .zero)
    }
}

// MARK: - SimQuaternion Rotate Extension Tests

@Suite("SimQuaternion Rotate Tests")
struct SimQuaternionRotateTests {
    @Test("Identity quaternion preserves vector")
    func identityPreservesVector() {
        let v = SimVec3(x: 1, y: 2, z: 3)
        let rotated = SimQuaternion.identity.rotate(v)

        #expect(abs(rotated.x - v.x) < 0.001)
        #expect(abs(rotated.y - v.y) < 0.001)
        #expect(abs(rotated.z - v.z) < 0.001)
    }

    @Test("90 degree Y rotation rotates X to -Z")
    func yRotation90() {
        // 90 degree rotation around Y (right-hand rule): X axis should become -Z axis
        let q = SimQuaternion(axis: SimVec3(x: 0, y: 1, z: 0), angle: Float.pi / 2)
        let v = SimVec3(x: 1, y: 0, z: 0)
        let rotated = q.rotate(v)

        #expect(abs(rotated.x) < 0.001)
        #expect(abs(rotated.y) < 0.001)
        #expect(abs(rotated.z + 1) < 0.001)  // Right-hand rule: +Y rotation takes X to -Z
    }

    @Test("180 degree Y rotation negates X")
    func yRotation180() {
        let q = SimQuaternion(axis: SimVec3(x: 0, y: 1, z: 0), angle: Float.pi)
        let v = SimVec3(x: 1, y: 0, z: 0)
        let rotated = q.rotate(v)

        #expect(abs(rotated.x + 1) < 0.001)  // Should be -1
        #expect(abs(rotated.y) < 0.001)
        #expect(abs(rotated.z) < 0.01)
    }
}

// MARK: - AnyConstraint Tests

@Suite("AnyConstraint Tests")
struct AnyConstraintTests {
    @Test("Wraps fixed joint")
    func wrapsFixedJoint() {
        let fixed = FixedJoint(
            bodyA: EntityID(rawValue: 1),
            bodyB: EntityID(rawValue: 2)
        )

        let any = AnyConstraint(fixed)

        #expect(any.constraintType == .fixed)
        #expect(any.bodyA?.rawValue == 1)
        #expect(any.bodyB.rawValue == 2)
    }

    @Test("Wraps distance joint")
    func wrapsDistanceJoint() {
        let distance = DistanceJoint.rod(
            bodyA: nil,
            bodyB: EntityID(rawValue: 1),
            length: 5.0
        )

        let any = AnyConstraint(distance)

        #expect(any.constraintType == .distance)
        #expect(any.bodyA == nil)
    }
}
