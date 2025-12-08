import Foundation
import NumenCore

// MARK: - Force Generator Protocol

/// Protocol for objects that generate forces on rigid bodies.
///
/// Force generators are evaluated each tick before integration.
/// Examples: springs, drag, gravity fields, explosions.
public protocol ForceGenerator: Sendable {
    /// Calculates the force to apply based on current state.
    ///
    /// - Parameters:
    ///   - position: Current world position of the body.
    ///   - velocity: Current velocity of the body.
    ///   - mass: Mass of the body.
    /// - Returns: Force vector to apply.
    func calculateForce(
        position: SimVec3,
        velocity: SimVec3,
        mass: Float
    ) -> SimVec3
}

// MARK: - Drag Force Generator

/// Generates drag force that opposes velocity.
///
/// Uses simplified quadratic drag: F = -coefficient * v * |v|
@frozen
public struct DragForceGenerator: ForceGenerator, Sendable, Codable, Hashable {
    /// Drag coefficient. Higher values = more drag.
    public var coefficient: Float

    public init(coefficient: Float = 0.1) {
        self.coefficient = max(0, coefficient)
    }

    public func calculateForce(
        position: SimVec3,
        velocity: SimVec3,
        mass: Float
    ) -> SimVec3 {
        guard coefficient > 0 else { return .zero }
        let speed = velocity.length
        guard speed > SimMath.defaultTolerance else { return .zero }
        // F = -coefficient * v * |v|
        return velocity * (-coefficient * speed)
    }
}

// MARK: - Spring Force Generator

/// Generates spring force toward an anchor point.
///
/// Uses Hooke's law with damping: F = -k * displacement - c * velocity
@frozen
public struct SpringForceGenerator: ForceGenerator, Sendable, Codable, Hashable {
    /// Anchor point the spring is attached to (world space).
    public var anchor: SimVec3

    /// Spring stiffness constant (k). Higher = stiffer spring.
    public var stiffness: Float

    /// Damping constant (c). Reduces oscillation.
    public var damping: Float

    /// Rest length of the spring. Zero means spring at anchor.
    public var restLength: Float

    public init(
        anchor: SimVec3,
        stiffness: Float = 10.0,
        damping: Float = 1.0,
        restLength: Float = 0.0
    ) {
        self.anchor = anchor
        self.stiffness = max(0, stiffness)
        self.damping = max(0, damping)
        self.restLength = max(0, restLength)
    }

    public func calculateForce(
        position: SimVec3,
        velocity: SimVec3,
        mass: Float
    ) -> SimVec3 {
        // Vector from position to anchor
        let toAnchor = anchor - position
        let distance = toAnchor.length

        // Displacement from rest position
        let displacement = distance - restLength

        // Spring force: F_spring = k * displacement * direction
        var force = SimVec3.zero
        if distance > SimMath.defaultTolerance {
            let direction = toAnchor * (1.0 / distance)
            force = direction * (stiffness * displacement)
        }

        // Damping force: F_damp = -c * velocity
        // Project velocity onto spring direction for more stable damping
        if damping > 0 && distance > SimMath.defaultTolerance {
            let direction = toAnchor * (1.0 / distance)
            let velocityAlongSpring = velocity.dot(direction)
            force = force - direction * (damping * velocityAlongSpring)
        }

        return force
    }
}

// MARK: - Gravity Field Generator

/// Generates gravitational force toward a point (for planetary gravity).
///
/// Uses inverse square law: F = G * m1 * m2 / r²
@frozen
public struct GravityFieldGenerator: ForceGenerator, Sendable, Codable, Hashable {
    /// Center of the gravity field (world space).
    public var center: SimVec3

    /// Gravitational constant times central mass (G * M).
    /// Use negative for attraction, positive for repulsion.
    public var strength: Float

    /// Minimum distance to prevent infinite forces at center.
    public var minDistance: Float

    public init(
        center: SimVec3,
        strength: Float = -100.0,
        minDistance: Float = 0.5
    ) {
        self.center = center
        self.strength = strength
        self.minDistance = max(0.01, minDistance)
    }

    public func calculateForce(
        position: SimVec3,
        velocity: SimVec3,
        mass: Float
    ) -> SimVec3 {
        let toCenter = center - position
        var distance = toCenter.length
        distance = max(distance, minDistance)

        guard distance > SimMath.defaultTolerance else { return .zero }

        // F = G * M * m / r² in direction of center
        let direction = toCenter * (1.0 / distance)
        let forceMagnitude = strength * mass / (distance * distance)

        return direction * forceMagnitude
    }
}

// MARK: - Buoyancy Force Generator

/// Generates buoyancy force for objects in a fluid.
///
/// Simplified model: F = -fluid_density * submerged_volume * gravity
@frozen
public struct BuoyancyForceGenerator: ForceGenerator, Sendable, Codable, Hashable {
    /// Y-coordinate of the fluid surface.
    public var surfaceY: Float

    /// Fluid density (kg/m³). Water ≈ 1000.
    public var fluidDensity: Float

    /// Object volume (m³) for buoyancy calculation.
    public var objectVolume: Float

    /// Object half-height for calculating submerged fraction.
    public var objectHalfHeight: Float

    /// Gravity magnitude for force calculation.
    public var gravityMagnitude: Float

    public init(
        surfaceY: Float = 0.0,
        fluidDensity: Float = 1000.0,
        objectVolume: Float = 1.0,
        objectHalfHeight: Float = 0.5,
        gravityMagnitude: Float = 9.81
    ) {
        self.surfaceY = surfaceY
        self.fluidDensity = max(0, fluidDensity)
        self.objectVolume = max(0, objectVolume)
        self.objectHalfHeight = max(0.01, objectHalfHeight)
        self.gravityMagnitude = abs(gravityMagnitude)
    }

    public func calculateForce(
        position: SimVec3,
        velocity: SimVec3,
        mass: Float
    ) -> SimVec3 {
        let objectBottom = position.y - objectHalfHeight
        let objectTop = position.y + objectHalfHeight

        // Not submerged at all
        if objectBottom >= surfaceY {
            return .zero
        }

        // Fully submerged
        if objectTop <= surfaceY {
            let force = fluidDensity * objectVolume * gravityMagnitude
            return SimVec3(x: 0, y: force, z: 0)
        }

        // Partially submerged
        let submergedDepth = surfaceY - objectBottom
        let submergedFraction = submergedDepth / (objectHalfHeight * 2.0)
        let submergedVolume = objectVolume * submergedFraction
        let force = fluidDensity * submergedVolume * gravityMagnitude

        return SimVec3(x: 0, y: force, z: 0)
    }
}

// MARK: - Explosion Force Generator

/// Generates an impulse-like force from an explosion.
///
/// Force decreases with distance from epicenter.
@frozen
public struct ExplosionForceGenerator: ForceGenerator, Sendable, Codable, Hashable {
    /// Center of the explosion (world space).
    public var epicenter: SimVec3

    /// Maximum force at epicenter.
    public var maxForce: Float

    /// Radius of effect. Force is zero beyond this distance.
    public var radius: Float

    /// Falloff exponent. 1 = linear, 2 = inverse square.
    public var falloff: Float

    /// Whether to apply upward lift (for more dramatic explosions).
    public var upwardLift: Float

    public init(
        epicenter: SimVec3,
        maxForce: Float = 1000.0,
        radius: Float = 10.0,
        falloff: Float = 2.0,
        upwardLift: Float = 0.0
    ) {
        self.epicenter = epicenter
        self.maxForce = maxForce
        self.radius = max(0.1, radius)
        self.falloff = max(0, falloff)
        self.upwardLift = upwardLift
    }

    public func calculateForce(
        position: SimVec3,
        velocity: SimVec3,
        mass: Float
    ) -> SimVec3 {
        let fromEpicenter = position - epicenter
        let distance = fromEpicenter.length

        // Beyond radius
        if distance >= radius {
            return .zero
        }

        // At epicenter
        if distance < SimMath.defaultTolerance {
            // Push straight up if at exact center
            return SimVec3(x: 0, y: maxForce + upwardLift, z: 0)
        }

        // Calculate falloff: force = maxForce * (1 - (d/r)^falloff)
        let normalizedDistance = distance / radius
        let falloffMultiplier = pow(1.0 - normalizedDistance, falloff)
        let forceMagnitude = maxForce * falloffMultiplier

        // Direction away from epicenter
        let direction = fromEpicenter * (1.0 / distance)

        // Add upward component
        var force = direction * forceMagnitude
        force.y += upwardLift * falloffMultiplier

        return force
    }
}

// MARK: - Constant Force Generator

/// Applies a constant force (like wind or conveyor belt).
@frozen
public struct ConstantForceGenerator: ForceGenerator, Sendable, Codable, Hashable {
    /// The constant force vector.
    public var force: SimVec3

    public init(force: SimVec3) {
        self.force = force
    }

    public func calculateForce(
        position: SimVec3,
        velocity: SimVec3,
        mass: Float
    ) -> SimVec3 {
        force
    }
}

