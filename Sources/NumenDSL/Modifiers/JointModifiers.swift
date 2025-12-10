import Foundation
import NumenCore
import NumenSimulation

// MARK: - Joint Reference

/// A reference to an entity for joint connections.
/// Used in the DSL to specify which entity a joint connects to.
public struct EntityRef: Sendable, Hashable {
    /// The ID of the referenced entity.
    public let id: EntityID

    public init(id: EntityID) {
        self.id = id
    }
}

// MARK: - Joint Type

/// The type of physics joint to create between entities.
public enum JointType: Sendable, Equatable {
    /// A hinge joint that rotates around a single axis.
    /// - Parameters:
    ///   - axis: The rotation axis in local space
    ///   - limits: Optional angle limits in radians
    case hinge(axis: SimVec3, limits: JointLimits? = nil)

    /// A ball joint that allows rotation around a point.
    /// - Parameters:
    ///   - swingLimit: Optional maximum swing angle in radians
    ///   - twistLimits: Optional twist limits
    case ball(swingLimit: Float? = nil, twistLimits: JointLimits? = nil)

    /// A slider joint that allows translation along an axis.
    /// - Parameters:
    ///   - axis: The slide axis in local space
    ///   - limits: Optional position limits
    case slider(axis: SimVec3, limits: JointLimits? = nil)

    /// A distance joint that maintains a fixed distance between anchors.
    /// - Parameters:
    ///   - distance: The target distance
    ///   - minDistance: Optional minimum distance
    ///   - maxDistance: Optional maximum distance
    case distance(distance: Float, minDistance: Float? = nil, maxDistance: Float? = nil)

    /// A spring joint that applies spring forces.
    /// - Parameters:
    ///   - stiffness: Spring stiffness (force per unit extension)
    ///   - damping: Damping coefficient
    ///   - restLength: Natural length of the spring
    case spring(stiffness: Float, damping: Float, restLength: Float)

    /// A fixed joint that rigidly connects two bodies.
    case fixed
}

// MARK: - Joint Descriptor

/// Describes a physics joint to be created between entities.
public struct JointDescriptor: Sendable, Equatable {
    /// The entity this joint is attached to (body B in the constraint).
    public var bodyB: EntityID

    /// The entity this joint connects to (body A in the constraint).
    /// If nil, the joint connects to a world anchor.
    public var bodyA: EntityRef?

    /// The type of joint.
    public var jointType: JointType

    /// Anchor point on body A in local space.
    public var anchorA: SimVec3

    /// Anchor point on body B in local space.
    public var anchorB: SimVec3

    /// Break force threshold. If nil, the joint is unbreakable.
    public var breakForce: Float?

    /// Break torque threshold. If nil, the joint is unbreakable.
    public var breakTorque: Float?

    /// Whether the joint is enabled.
    public var isEnabled: Bool

    public init(
        bodyB: EntityID,
        bodyA: EntityRef? = nil,
        jointType: JointType,
        anchorA: SimVec3 = .zero,
        anchorB: SimVec3 = .zero,
        breakForce: Float? = nil,
        breakTorque: Float? = nil,
        isEnabled: Bool = true
    ) {
        self.bodyB = bodyB
        self.bodyA = bodyA
        self.jointType = jointType
        self.anchorA = anchorA
        self.anchorB = anchorB
        self.breakForce = breakForce
        self.breakTorque = breakTorque
        self.isEnabled = isEnabled
    }
}

// MARK: - Joint Modifiers Storage

/// Storage for joint modifiers on an entity.
public struct JointModifiers: Sendable, Equatable {
    /// The joint descriptors attached to this entity.
    public var joints: [JointDescriptor]

    /// Optional reference binding for other entities to connect to.
    public var refID: EntityRef?

    public init(joints: [JointDescriptor] = [], refID: EntityRef? = nil) {
        self.joints = joints
        self.refID = refID
    }
}

// MARK: - Entity Joint Modifiers

extension EntityModifiable {

    // MARK: - Entity Reference

    /// Assigns a reference to this entity for other entities to connect to.
    ///
    /// Usage:
    /// ```swift
    /// Box(size: 1)
    ///     .ref($anchor)
    ///
    /// Sphere(radius: 0.3)
    ///     .springJoint(to: $anchor, stiffness: 100, damping: 5, restLength: 2)
    /// ```
    public func ref(_ binding: EntityRefBinding) -> Self {
        withDescriptor { descriptor in
            let ref = EntityRef(id: descriptor.id)
            binding.wrappedValue = ref
            ensureJointModifiers(&descriptor)
            descriptor.modifiers.joints?.refID = ref
        }
    }

    // MARK: - Generic Joint

    /// Connects this entity to another with a generic joint.
    ///
    /// Usage:
    /// ```swift
    /// Box(size: 1)
    ///     .joint(to: $otherEntity, type: .hinge(axis: .init(x: 0, y: 1, z: 0)))
    /// ```
    public func joint(
        to target: EntityRef?,
        type: JointType,
        anchorA: SimVec3 = .zero,
        anchorB: SimVec3 = .zero
    ) -> Self {
        withDescriptor { descriptor in
            ensureSimulation(&descriptor)
            ensureJointModifiers(&descriptor)
            let joint = JointDescriptor(
                bodyB: descriptor.id,
                bodyA: target,
                jointType: type,
                anchorA: anchorA,
                anchorB: anchorB
            )
            descriptor.modifiers.joints?.joints.append(joint)
        }
    }

    // MARK: - Hinge Joint

    /// Connects this entity to another with a hinge joint.
    ///
    /// A hinge joint allows rotation around a single axis, like a door hinge.
    ///
    /// Usage:
    /// ```swift
    /// Box(size: 1)
    ///     .hingeJoint(to: $doorFrame, axis: .y)
    ///     .hingeJoint(to: $doorFrame, axis: .y, limits: .degrees(min: 0, max: 90))
    /// ```
    public func hingeJoint(
        to target: EntityRef?,
        axis: SimAxis = .y,
        limits: JointLimits? = nil,
        anchorA: SimVec3 = .zero,
        anchorB: SimVec3 = .zero
    ) -> Self {
        joint(
            to: target,
            type: .hinge(axis: axis.vector, limits: limits),
            anchorA: anchorA,
            anchorB: anchorB
        )
    }

    /// Connects this entity to another with a hinge joint using a custom axis.
    public func hingeJoint(
        to target: EntityRef?,
        axis: SimVec3,
        limits: JointLimits? = nil,
        anchorA: SimVec3 = .zero,
        anchorB: SimVec3 = .zero
    ) -> Self {
        joint(
            to: target,
            type: .hinge(axis: axis, limits: limits),
            anchorA: anchorA,
            anchorB: anchorB
        )
    }

    // MARK: - Ball Joint

    /// Connects this entity to another with a ball joint.
    ///
    /// A ball joint allows rotation around a point, like a shoulder joint.
    ///
    /// Usage:
    /// ```swift
    /// Sphere(radius: 0.3)
    ///     .ballJoint(to: $anchor)
    ///     .ballJoint(to: $anchor, swingLimit: .pi / 2)
    /// ```
    public func ballJoint(
        to target: EntityRef?,
        swingLimit: Float? = nil,
        twistLimits: JointLimits? = nil,
        anchorA: SimVec3 = .zero,
        anchorB: SimVec3 = .zero
    ) -> Self {
        joint(
            to: target,
            type: .ball(swingLimit: swingLimit, twistLimits: twistLimits),
            anchorA: anchorA,
            anchorB: anchorB
        )
    }

    /// Connects this entity to another with a ball joint with swing limit in degrees.
    public func ballJoint(
        to target: EntityRef?,
        swingLimitDegrees: Float,
        anchorA: SimVec3 = .zero,
        anchorB: SimVec3 = .zero
    ) -> Self {
        ballJoint(
            to: target,
            swingLimit: swingLimitDegrees * Float.pi / 180,
            anchorA: anchorA,
            anchorB: anchorB
        )
    }

    // MARK: - Slider Joint

    /// Connects this entity to another with a slider joint.
    ///
    /// A slider joint allows translation along an axis, like a piston.
    ///
    /// Usage:
    /// ```swift
    /// Box(size: 1)
    ///     .sliderJoint(to: $rail, axis: .x)
    ///     .sliderJoint(to: $rail, axis: .x, limits: .init(min: 0, max: 2))
    /// ```
    public func sliderJoint(
        to target: EntityRef?,
        axis: SimAxis = .x,
        limits: JointLimits? = nil,
        anchorA: SimVec3 = .zero,
        anchorB: SimVec3 = .zero
    ) -> Self {
        joint(
            to: target,
            type: .slider(axis: axis.vector, limits: limits),
            anchorA: anchorA,
            anchorB: anchorB
        )
    }

    /// Connects this entity to another with a slider joint using a custom axis.
    public func sliderJoint(
        to target: EntityRef?,
        axis: SimVec3,
        limits: JointLimits? = nil,
        anchorA: SimVec3 = .zero,
        anchorB: SimVec3 = .zero
    ) -> Self {
        joint(
            to: target,
            type: .slider(axis: axis, limits: limits),
            anchorA: anchorA,
            anchorB: anchorB
        )
    }

    // MARK: - Distance Joint

    /// Connects this entity to another with a distance joint.
    ///
    /// A distance joint maintains a fixed distance between anchor points.
    ///
    /// Usage:
    /// ```swift
    /// Sphere(radius: 0.3)
    ///     .distanceJoint(to: $anchor, distance: 2)
    ///     .distanceJoint(to: $anchor, minDistance: 1, maxDistance: 3)
    /// ```
    public func distanceJoint(
        to target: EntityRef?,
        distance: Float,
        anchorA: SimVec3 = .zero,
        anchorB: SimVec3 = .zero
    ) -> Self {
        joint(
            to: target,
            type: .distance(distance: distance),
            anchorA: anchorA,
            anchorB: anchorB
        )
    }

    /// Connects this entity to another with a distance joint with min/max range.
    public func distanceJoint(
        to target: EntityRef?,
        minDistance: Float,
        maxDistance: Float,
        anchorA: SimVec3 = .zero,
        anchorB: SimVec3 = .zero
    ) -> Self {
        joint(
            to: target,
            type: .distance(
                distance: (minDistance + maxDistance) / 2,
                minDistance: minDistance,
                maxDistance: maxDistance
            ),
            anchorA: anchorA,
            anchorB: anchorB
        )
    }

    // MARK: - Spring Joint

    /// Connects this entity to another with a spring joint.
    ///
    /// A spring joint applies spring forces to maintain a rest length.
    ///
    /// Usage:
    /// ```swift
    /// Sphere(radius: 0.3)
    ///     .springJoint(to: $anchor, stiffness: 100, damping: 5, restLength: 2)
    /// ```
    public func springJoint(
        to target: EntityRef?,
        stiffness: Float,
        damping: Float,
        restLength: Float,
        anchorA: SimVec3 = .zero,
        anchorB: SimVec3 = .zero
    ) -> Self {
        joint(
            to: target,
            type: .spring(stiffness: stiffness, damping: damping, restLength: restLength),
            anchorA: anchorA,
            anchorB: anchorB
        )
    }

    // MARK: - Fixed Joint

    /// Connects this entity to another with a fixed joint.
    ///
    /// A fixed joint rigidly connects two bodies so they move together.
    ///
    /// Usage:
    /// ```swift
    /// Box(size: 0.5)
    ///     .fixedJoint(to: $parent)
    /// ```
    public func fixedJoint(
        to target: EntityRef?,
        anchorA: SimVec3 = .zero,
        anchorB: SimVec3 = .zero
    ) -> Self {
        joint(
            to: target,
            type: .fixed,
            anchorA: anchorA,
            anchorB: anchorB
        )
    }

    // MARK: - Joint Modifiers

    /// Makes the last added joint breakable.
    ///
    /// Usage:
    /// ```swift
    /// Box(size: 1)
    ///     .hingeJoint(to: $doorFrame, axis: .y)
    ///     .breakable(force: 1000)
    /// ```
    public func breakable(force: Float? = nil, torque: Float? = nil) -> Self {
        withDescriptor { descriptor in
            guard var joints = descriptor.modifiers.joints,
                  !joints.joints.isEmpty else { return }
            var lastJoint = joints.joints.removeLast()
            lastJoint.breakForce = force
            lastJoint.breakTorque = torque
            joints.joints.append(lastJoint)
            descriptor.modifiers.joints = joints
        }
    }
}

// MARK: - Axis Extension

/// Axis enum for simplified DSL usage.
public enum SimAxis: Sendable {
    case x
    case y
    case z

    /// The unit vector for this axis.
    public var vector: SimVec3 {
        switch self {
        case .x: return SimVec3(x: 1, y: 0, z: 0)
        case .y: return SimVec3(x: 0, y: 1, z: 0)
        case .z: return SimVec3(x: 0, y: 0, z: 1)
        }
    }
}

// MARK: - Entity Reference Binding

/// Property wrapper for entity reference bindings in the DSL.
@propertyWrapper
public final class EntityRefBinding: @unchecked Sendable {
    private var _value: EntityRef?
    private let lock = NSLock()

    public var wrappedValue: EntityRef? {
        get {
            lock.lock()
            defer { lock.unlock() }
            return _value
        }
        set {
            lock.lock()
            defer { lock.unlock() }
            _value = newValue
        }
    }

    /// Returns self so `.ref($binding)` passes the wrapper to receive the ID.
    public var projectedValue: EntityRefBinding {
        self
    }

    public init() {
        self._value = nil
    }

    public init(wrappedValue: EntityRef?) {
        self._value = wrappedValue
    }
}

// MARK: - Helpers

/// Ensures joint modifiers exist on the descriptor.
private func ensureJointModifiers(_ descriptor: inout EntityDescriptor) {
    if descriptor.modifiers.joints == nil {
        descriptor.modifiers.joints = JointModifiers()
    }
}

/// Re-export for use within this file.
private func ensureSimulation(_ descriptor: inout EntityDescriptor) {
    if descriptor.modifiers.simulation == nil {
        descriptor.modifiers.simulation = SimulationModifiers()
        descriptor.modifiers.simulation?.isSimulated = true
    }
}
