import Foundation
import NumenCore
import NumenSimulation

/// Converts DSL `JointDescriptor` to NumenSimulation `Constraint` objects.
public struct JointDescriptorConverter {

    public init() {}

    /// Convert a DSL joint descriptor to a simulation constraint.
    /// Returns nil if the joint type is not supported or misconfigured.
    public func convert(_ descriptor: JointDescriptor) -> AnyConstraint? {
        let bodyA = descriptor.bodyA?.id
        let bodyB = descriptor.bodyB
        let anchorA = descriptor.anchorA
        let anchorB = descriptor.anchorB
        let breakSettings = BreakSettings(
            breakForce: descriptor.breakForce,
            breakTorque: descriptor.breakTorque
        )
        let isEnabled = descriptor.isEnabled

        switch descriptor.jointType {
        case .hinge(let axis, let limits):
            let joint = HingeJoint(
                bodyA: bodyA,
                bodyB: bodyB,
                anchorA: anchorA,
                anchorB: anchorB,
                axisA: axis,
                axisB: axis,
                limits: limits,
                motor: nil,
                breakSettings: breakSettings,
                isEnabled: isEnabled
            )
            return AnyConstraint(joint)

        case .ball(let swingLimit, let twistLimits):
            let joint = BallJoint(
                bodyA: bodyA,
                bodyB: bodyB,
                anchorA: anchorA,
                anchorB: anchorB,
                swingLimit: swingLimit,
                twistLimits: twistLimits,
                breakSettings: breakSettings,
                isEnabled: isEnabled
            )
            return AnyConstraint(joint)

        case .slider(let axis, let limits):
            let joint = SliderJoint(
                bodyA: bodyA,
                bodyB: bodyB,
                anchorA: anchorA,
                anchorB: anchorB,
                axis: axis,
                limits: limits,
                motor: nil,
                breakSettings: breakSettings,
                isEnabled: isEnabled
            )
            return AnyConstraint(joint)

        case .distance(let distance, let minDistance, let maxDistance):
            let joint = DistanceJoint(
                bodyA: bodyA,
                bodyB: bodyB,
                anchorA: anchorA,
                anchorB: anchorB,
                distance: distance,
                minDistance: minDistance,
                maxDistance: maxDistance,
                breakSettings: breakSettings,
                isEnabled: isEnabled
            )
            return AnyConstraint(joint)

        case .spring(let stiffness, let damping, let restLength):
            let joint = SpringJoint(
                bodyA: bodyA,
                bodyB: bodyB,
                anchorA: anchorA,
                anchorB: anchorB,
                restLength: restLength,
                stiffness: stiffness,
                damping: damping,
                breakSettings: breakSettings,
                isEnabled: isEnabled
            )
            return AnyConstraint(joint)

        case .fixed:
            let joint = FixedJoint(
                bodyA: bodyA,
                bodyB: bodyB,
                anchorA: anchorA,
                anchorB: anchorB,
                breakSettings: breakSettings,
                isEnabled: isEnabled
            )
            return AnyConstraint(joint)
        }
    }

    /// Convert all joint descriptors from a compiled scene.
    public func convertAll(from scene: CompiledScene) -> [AnyConstraint] {
        scene.joints.compactMap { convert($0) }
    }
}
