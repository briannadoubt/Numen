import Foundation
import NumenCore

// MARK: - Axis Mask

/// Bitmask for specifying which axes are affected by an operation.
@frozen
public struct AxisMask: OptionSet, Sendable, Codable, Hashable {
    public let rawValue: UInt8

    public init(rawValue: UInt8) {
        self.rawValue = rawValue
    }

    public static let x = AxisMask(rawValue: 1 << 0)
    public static let y = AxisMask(rawValue: 1 << 1)
    public static let z = AxisMask(rawValue: 1 << 2)

    public static let none: AxisMask = []
    public static let all: AxisMask = [.x, .y, .z]
    public static let horizontal: AxisMask = [.x, .z]
}

// MARK: - Inertia Tensor

/// Diagonal inertia tensor for rotational dynamics.
///
/// Stores the principal moments of inertia (Ixx, Iyy, Izz).
/// For symmetric objects, this is sufficient; asymmetric objects
/// would need a full 3x3 matrix.
@frozen
public struct InertiaTensor: Sendable, Codable, Hashable {
    /// Principal moments of inertia (Ixx, Iyy, Izz).
    public var diagonal: SimVec3

    /// Cached inverse moments (1/Ixx, 1/Iyy, 1/Izz).
    public private(set) var inverseDiagonal: SimVec3

    public init(diagonal: SimVec3) {
        self.diagonal = SimVec3(
            x: max(diagonal.x, 0.001),
            y: max(diagonal.y, 0.001),
            z: max(diagonal.z, 0.001)
        )
        self.inverseDiagonal = SimVec3(
            x: 1.0 / self.diagonal.x,
            y: 1.0 / self.diagonal.y,
            z: 1.0 / self.diagonal.z
        )
    }

    /// Default inertia tensor (uniform sphere of radius 1, mass 1).
    public static let `default` = InertiaTensor.sphere(radius: 1.0, mass: 1.0)

    /// Creates an inertia tensor for a solid sphere.
    /// I = (2/5) * m * r²
    public static func sphere(radius: Float, mass: Float) -> InertiaTensor {
        let i = (2.0 / 5.0) * mass * radius * radius
        return InertiaTensor(diagonal: SimVec3(x: i, y: i, z: i))
    }

    /// Creates an inertia tensor for a hollow sphere (thin shell).
    /// I = (2/3) * m * r²
    public static func hollowSphere(radius: Float, mass: Float) -> InertiaTensor {
        let i = (2.0 / 3.0) * mass * radius * radius
        return InertiaTensor(diagonal: SimVec3(x: i, y: i, z: i))
    }

    /// Creates an inertia tensor for a solid box.
    /// Ixx = (1/12) * m * (h² + d²)
    /// Iyy = (1/12) * m * (w² + d²)
    /// Izz = (1/12) * m * (w² + h²)
    public static func box(width: Float, height: Float, depth: Float, mass: Float) -> InertiaTensor {
        let w2 = width * width
        let h2 = height * height
        let d2 = depth * depth
        let factor = (1.0 / 12.0) * mass
        return InertiaTensor(diagonal: SimVec3(
            x: factor * (h2 + d2),
            y: factor * (w2 + d2),
            z: factor * (w2 + h2)
        ))
    }

    /// Creates an inertia tensor for a solid cylinder aligned along Y axis.
    /// Iaxis = (1/2) * m * r²
    /// Iperp = (1/12) * m * (3r² + h²)
    public static func cylinder(radius: Float, height: Float, mass: Float) -> InertiaTensor {
        let r2 = radius * radius
        let h2 = height * height
        let iAxis = 0.5 * mass * r2
        let iPerp = (1.0 / 12.0) * mass * (3.0 * r2 + h2)
        return InertiaTensor(diagonal: SimVec3(x: iPerp, y: iAxis, z: iPerp))
    }

    /// Creates an inertia tensor for a capsule aligned along Y axis.
    /// Approximation: cylinder + two hemispheres.
    public static func capsule(radius: Float, height: Float, mass: Float) -> InertiaTensor {
        // Total height includes hemispheres
        let cylinderHeight = max(0, height - 2.0 * radius)
        let sphereVolume = (4.0 / 3.0) * Float.pi * radius * radius * radius
        let cylinderVolume = Float.pi * radius * radius * cylinderHeight
        let totalVolume = sphereVolume + cylinderVolume

        let sphereMass = mass * (sphereVolume / totalVolume)
        let cylinderMass = mass * (cylinderVolume / totalVolume)

        // Cylinder contribution
        let cylR2 = radius * radius
        let cylH2 = cylinderHeight * cylinderHeight
        let cylIAxis = 0.5 * cylinderMass * cylR2
        let cylIPerp = (1.0 / 12.0) * cylinderMass * (3.0 * cylR2 + cylH2)

        // Sphere contribution (two hemispheres = one sphere, offset from center)
        let sphereI = (2.0 / 5.0) * sphereMass * cylR2
        let offset = cylinderHeight * 0.5 + radius * 0.5
        let sphereIPerp = sphereI + sphereMass * offset * offset // parallel axis theorem

        return InertiaTensor(diagonal: SimVec3(
            x: cylIPerp + sphereIPerp,
            y: cylIAxis + sphereI,
            z: cylIPerp + sphereIPerp
        ))
    }

    /// Applies the inverse inertia tensor to a torque to get angular acceleration.
    public func applyInverse(to torque: SimVec3) -> SimVec3 {
        SimVec3(
            x: torque.x * inverseDiagonal.x,
            y: torque.y * inverseDiagonal.y,
            z: torque.z * inverseDiagonal.z
        )
    }
}

// MARK: - Force Mode

/// Defines how a force is applied to a rigid body.
@frozen
public enum ForceMode: String, Sendable, Codable, Hashable {
    /// Apply a continuous force, using mass (F = ma, so a = F/m).
    case force

    /// Apply a continuous acceleration, ignoring mass (a = F).
    case acceleration

    /// Apply an instant change in velocity, using mass (Δv = impulse/m).
    case impulse

    /// Apply an instant change in velocity, ignoring mass (Δv = impulse).
    case velocityChange
}

// MARK: - Rigid Body

/// Component for physics-driven movement where mass affects acceleration.
///
/// RigidBody is distinct from Kinematics:
/// - Kinematics: Direct velocity control, no mass
/// - RigidBody: Force-based movement, F = ma
///
/// Forces accumulate each tick and are cleared after integration.
/// Impulses are applied immediately to velocity.
@frozen
public struct RigidBody: Sendable, Codable, Hashable {
    /// Mass in kilograms. Must be positive for dynamic bodies.
    public var mass: Float {
        didSet { updateInverseMass() }
    }

    /// Cached inverse mass (1/mass). Zero for infinite mass (kinematic).
    public private(set) var inverseMass: Float

    /// When true, the body is moved by code/animation, not physics forces.
    /// Kinematic bodies can push dynamic bodies but aren't pushed themselves.
    public var isKinematic: Bool

    /// Accumulated force to be applied this tick (cleared after integration).
    public var accumulatedForce: SimVec3

    /// Accumulated torque to be applied this tick (for future angular dynamics).
    public var accumulatedTorque: SimVec3

    /// Pending impulse to be applied to velocity (cleared after application).
    public var pendingImpulse: SimVec3

    /// Linear drag coefficient. Opposes velocity with F = -drag * v * |v|.
    public var linearDrag: Float

    /// Whether gravity affects this body.
    public var useGravity: Bool

    /// Gravity scale multiplier (1.0 = normal gravity).
    public var gravityScale: Float

    // MARK: - Angular Properties

    /// Angular velocity in radians per second (world space).
    public var angularVelocity: SimVec3

    /// Angular drag coefficient. Opposes angular velocity.
    public var angularDrag: Float

    /// Inertia tensor for rotational dynamics.
    public var inertiaTensor: InertiaTensor

    /// Pending angular impulse to be applied (cleared after application).
    public var pendingAngularImpulse: SimVec3

    /// Axes on which rotation is frozen.
    public var freezeRotation: AxisMask

    /// Continuous collision detection configuration.
    public var ccd: CCDConfiguration

    // MARK: - Sleep State

    /// Whether this body is currently sleeping (stationary optimization).
    public var isSleeping: Bool

    /// Whether this body can sleep. Set to false for player-controlled objects.
    public var canSleep: Bool

    /// Time the body has been below sleep thresholds (in seconds).
    public var sleepTimer: Float

    public init(
        mass: Float = 1.0,
        isKinematic: Bool = false,
        linearDrag: Float = 0.0,
        useGravity: Bool = true,
        gravityScale: Float = 1.0,
        angularDrag: Float = 0.05,
        inertiaTensor: InertiaTensor = .default,
        freezeRotation: AxisMask = .none,
        ccd: CCDConfiguration = .disabled,
        canSleep: Bool = true
    ) {
        precondition(mass > 0 || isKinematic, "Dynamic rigid body must have positive mass")
        self.mass = max(mass, 0.001) // Prevent division by zero
        self.inverseMass = isKinematic ? 0 : 1.0 / max(mass, 0.001)
        self.isKinematic = isKinematic
        self.accumulatedForce = .zero
        self.accumulatedTorque = .zero
        self.pendingImpulse = .zero
        self.linearDrag = max(0, linearDrag)
        self.useGravity = useGravity
        self.gravityScale = gravityScale
        self.angularVelocity = .zero
        self.angularDrag = max(0, angularDrag)
        self.inertiaTensor = inertiaTensor
        self.pendingAngularImpulse = .zero
        self.freezeRotation = freezeRotation
        self.ccd = ccd
        self.isSleeping = false
        self.canSleep = canSleep
        self.sleepTimer = 0
    }

    /// Creates a kinematic rigid body (infinite mass, not affected by forces).
    public static func kinematic() -> RigidBody {
        RigidBody(mass: 1.0, isKinematic: true)
    }

    /// Creates a dynamic rigid body with the specified mass.
    public static func dynamic(mass: Float, drag: Float = 0.0) -> RigidBody {
        RigidBody(mass: mass, isKinematic: false, linearDrag: drag)
    }

    // MARK: - Sleep Management

    /// Wakes up a sleeping body.
    ///
    /// Call this when an external event should activate the body
    /// (collision, force applied, user interaction, etc.).
    public mutating func wake() {
        guard isSleeping else { return }
        isSleeping = false
        sleepTimer = 0
    }

    /// Puts the body to sleep.
    ///
    /// Sleeping bodies skip force integration and most collision detection.
    /// Bodies will not sleep if `canSleep` is false.
    public mutating func sleep() {
        guard canSleep && !isKinematic else { return }
        isSleeping = true
        angularVelocity = .zero
        accumulatedForce = .zero
        accumulatedTorque = .zero
        pendingImpulse = .zero
        pendingAngularImpulse = .zero
    }

    /// Updates sleep timer and returns whether the body should sleep.
    ///
    /// - Parameters:
    ///   - linearVelocity: Current linear velocity.
    ///   - config: Sleep configuration with thresholds.
    ///   - deltaTime: Time step in seconds.
    /// - Returns: True if the body should transition to sleep.
    public mutating func updateSleepState(
        linearVelocity: SimVec3,
        config: SleepConfiguration,
        deltaTime: Float
    ) -> Bool {
        guard canSleep && !isKinematic && !isSleeping else { return false }

        let linearSpeed = linearVelocity.length
        let angularSpeed = angularVelocity.length

        // Check if below thresholds
        if linearSpeed < config.linearThreshold && angularSpeed < config.angularThreshold {
            sleepTimer += deltaTime
            if sleepTimer >= config.timeThreshold {
                return true
            }
        } else {
            // Reset timer if above thresholds
            sleepTimer = 0
        }

        return false
    }

    // MARK: - Force Application

    /// Adds a force to the accumulator.
    ///
    /// - Parameters:
    ///   - force: The force vector to apply.
    ///   - mode: How to interpret the force (default: .force).
    public mutating func addForce(_ force: SimVec3, mode: ForceMode = .force) {
        guard !isKinematic else { return }

        // Wake the body if force is significant
        if force.lengthSquared > SimMath.defaultTolerance {
            wake()
        }

        switch mode {
        case .force:
            // F = ma, accumulate as force
            accumulatedForce = accumulatedForce + force

        case .acceleration:
            // Treat as acceleration, convert to force: F = m * a
            accumulatedForce = accumulatedForce + force * mass

        case .impulse:
            // Instant velocity change: Δv = impulse / mass
            pendingImpulse = pendingImpulse + force

        case .velocityChange:
            // Instant velocity change ignoring mass: Δv = force
            pendingImpulse = pendingImpulse + force * mass
        }
    }

    /// Adds a force at a specific point, generating torque.
    ///
    /// - Parameters:
    ///   - force: The force vector to apply.
    ///   - point: World-space point where force is applied.
    ///   - centerOfMass: World-space center of mass.
    ///   - mode: How to interpret the force.
    public mutating func addForceAtPoint(
        _ force: SimVec3,
        at point: SimVec3,
        centerOfMass: SimVec3,
        mode: ForceMode = .force
    ) {
        guard !isKinematic else { return }

        // Add linear force
        addForce(force, mode: mode)

        // Calculate torque: τ = r × F
        let r = point - centerOfMass
        let torque = r.cross(force)
        accumulatedTorque = accumulatedTorque + torque
    }

    /// Applies an impulse for instant velocity change.
    ///
    /// - Parameter impulse: The impulse vector (kg⋅m/s).
    public mutating func applyImpulse(_ impulse: SimVec3) {
        guard !isKinematic else { return }

        // Wake the body if impulse is significant
        if impulse.lengthSquared > SimMath.defaultTolerance {
            wake()
        }

        pendingImpulse = pendingImpulse + impulse
    }

    /// Applies an impulse at a specific point, generating angular impulse.
    ///
    /// - Parameters:
    ///   - impulse: The impulse vector.
    ///   - point: World-space point where impulse is applied.
    ///   - centerOfMass: World-space center of mass.
    public mutating func applyImpulseAtPoint(
        _ impulse: SimVec3,
        at point: SimVec3,
        centerOfMass: SimVec3
    ) {
        guard !isKinematic else { return }

        // Wake the body if impulse is significant
        if impulse.lengthSquared > SimMath.defaultTolerance {
            wake()
        }

        pendingImpulse = pendingImpulse + impulse

        // Angular impulse: L = r × p
        let r = point - centerOfMass
        let angularImpulse = r.cross(impulse)
        pendingAngularImpulse = pendingAngularImpulse + angularImpulse
    }

    // MARK: - Torque Application

    /// Adds torque to the accumulator.
    ///
    /// - Parameter torque: The torque vector (N⋅m).
    public mutating func addTorque(_ torque: SimVec3) {
        guard !isKinematic else { return }

        // Wake the body if torque is significant
        if torque.lengthSquared > SimMath.defaultTolerance {
            wake()
        }

        accumulatedTorque = accumulatedTorque + torque
    }

    /// Applies an angular impulse for instant angular velocity change.
    ///
    /// - Parameter angularImpulse: The angular impulse vector (kg⋅m²/s).
    public mutating func applyAngularImpulse(_ angularImpulse: SimVec3) {
        guard !isKinematic else { return }

        // Wake the body if angular impulse is significant
        if angularImpulse.lengthSquared > SimMath.defaultTolerance {
            wake()
        }

        pendingAngularImpulse = pendingAngularImpulse + angularImpulse
    }

    // MARK: - Integration

    /// Computes acceleration from accumulated forces.
    ///
    /// - Returns: Acceleration vector (a = F/m).
    public func computeAcceleration() -> SimVec3 {
        guard !isKinematic && inverseMass > 0 else { return .zero }
        return accumulatedForce * inverseMass
    }

    /// Computes velocity change from pending impulse.
    ///
    /// - Returns: Velocity delta (Δv = impulse/m).
    public func computeImpulseVelocityDelta() -> SimVec3 {
        guard !isKinematic && inverseMass > 0 else { return .zero }
        return pendingImpulse * inverseMass
    }

    /// Computes angular acceleration from accumulated torque.
    ///
    /// - Returns: Angular acceleration vector (α = τ / I).
    public func computeAngularAcceleration() -> SimVec3 {
        guard !isKinematic else { return .zero }
        return inertiaTensor.applyInverse(to: accumulatedTorque)
    }

    /// Computes angular velocity change from pending angular impulse.
    ///
    /// - Returns: Angular velocity delta (Δω = L / I).
    public func computeAngularImpulseVelocityDelta() -> SimVec3 {
        guard !isKinematic else { return .zero }
        return inertiaTensor.applyInverse(to: pendingAngularImpulse)
    }

    /// Applies freeze rotation constraints to angular velocity.
    ///
    /// - Parameter angularVelocity: The angular velocity to constrain.
    /// - Returns: Constrained angular velocity with frozen axes zeroed.
    public func applyFreezeConstraints(to angularVelocity: SimVec3) -> SimVec3 {
        var result = angularVelocity
        if freezeRotation.contains(.x) { result.x = 0 }
        if freezeRotation.contains(.y) { result.y = 0 }
        if freezeRotation.contains(.z) { result.z = 0 }
        return result
    }

    /// Calculates angular drag torque based on current angular velocity.
    ///
    /// - Parameter angularVelocity: Current angular velocity.
    /// - Returns: Angular drag torque.
    public func calculateAngularDragTorque(angularVelocity: SimVec3) -> SimVec3 {
        guard angularDrag > 0 else { return .zero }
        // Simple linear angular drag: τ = -c * ω
        return angularVelocity * (-angularDrag)
    }

    /// Clears accumulated forces after integration.
    public mutating func clearForces() {
        accumulatedForce = .zero
        accumulatedTorque = .zero
    }

    /// Clears pending impulses after application.
    public mutating func clearImpulses() {
        pendingImpulse = .zero
        pendingAngularImpulse = .zero
    }

    /// Clears all forces and impulses.
    public mutating func clearAll() {
        clearForces()
        clearImpulses()
    }

    // MARK: - Drag Force

    /// Calculates drag force based on current velocity.
    ///
    /// Uses simplified drag formula: F = -drag * v * |v|
    ///
    /// - Parameter velocity: Current velocity.
    /// - Returns: Drag force vector.
    public func calculateDragForce(velocity: SimVec3) -> SimVec3 {
        guard linearDrag > 0 else { return .zero }
        let speed = velocity.length
        guard speed > SimMath.defaultTolerance else { return .zero }
        // F = -drag * v * |v| = -drag * speed² * direction
        return velocity * (-linearDrag * speed)
    }

    // MARK: - Private

    private mutating func updateInverseMass() {
        inverseMass = isKinematic ? 0 : 1.0 / max(mass, 0.001)
    }
}

// MARK: - Interpolation

extension RigidBody {
    /// Interpolates between two rigid body states.
    public func interpolated(to other: RigidBody, t: Float) -> RigidBody {
        let clamped = SimMath.clamp01(t)

        var result = self
        result.mass = mass + (other.mass - mass) * clamped
        result.linearDrag = linearDrag + (other.linearDrag - linearDrag) * clamped
        result.gravityScale = gravityScale + (other.gravityScale - gravityScale) * clamped
        result.angularDrag = angularDrag + (other.angularDrag - angularDrag) * clamped
        result.angularVelocity = angularVelocity.lerp(to: other.angularVelocity, t: clamped)

        // Discrete values snap at t = 0.5
        if clamped >= 0.5 {
            result.isKinematic = other.isKinematic
            result.useGravity = other.useGravity
            result.inertiaTensor = other.inertiaTensor
            result.freezeRotation = other.freezeRotation
            result.ccd = other.ccd
            result.isSleeping = other.isSleeping
            result.canSleep = other.canSleep
        }

        // Lerp sleep timer
        result.sleepTimer = sleepTimer + (other.sleepTimer - sleepTimer) * clamped

        // Forces/impulses are transient, use target values
        result.accumulatedForce = other.accumulatedForce
        result.accumulatedTorque = other.accumulatedTorque
        result.pendingImpulse = other.pendingImpulse
        result.pendingAngularImpulse = other.pendingAngularImpulse

        return result
    }
}

