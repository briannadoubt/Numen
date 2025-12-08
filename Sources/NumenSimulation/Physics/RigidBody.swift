import Foundation
import NumenCore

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

    public init(
        mass: Float = 1.0,
        isKinematic: Bool = false,
        linearDrag: Float = 0.0,
        useGravity: Bool = true,
        gravityScale: Float = 1.0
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
    }

    /// Creates a kinematic rigid body (infinite mass, not affected by forces).
    public static func kinematic() -> RigidBody {
        RigidBody(mass: 1.0, isKinematic: true)
    }

    /// Creates a dynamic rigid body with the specified mass.
    public static func dynamic(mass: Float, drag: Float = 0.0) -> RigidBody {
        RigidBody(mass: mass, isKinematic: false, linearDrag: drag)
    }

    // MARK: - Force Application

    /// Adds a force to the accumulator.
    ///
    /// - Parameters:
    ///   - force: The force vector to apply.
    ///   - mode: How to interpret the force (default: .force).
    public mutating func addForce(_ force: SimVec3, mode: ForceMode = .force) {
        guard !isKinematic else { return }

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
        pendingImpulse = pendingImpulse + impulse

        // Angular impulse: L = r × p
        let r = point - centerOfMass
        let angularImpulse = r.cross(impulse)
        accumulatedTorque = accumulatedTorque + angularImpulse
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

    /// Clears accumulated forces after integration.
    public mutating func clearForces() {
        accumulatedForce = .zero
        accumulatedTorque = .zero
    }

    /// Clears pending impulses after application.
    public mutating func clearImpulses() {
        pendingImpulse = .zero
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

        // Discrete values snap at t = 0.5
        if clamped >= 0.5 {
            result.isKinematic = other.isKinematic
            result.useGravity = other.useGravity
        }

        // Forces/impulses are transient, use target values
        result.accumulatedForce = other.accumulatedForce
        result.accumulatedTorque = other.accumulatedTorque
        result.pendingImpulse = other.pendingImpulse

        return result
    }
}

