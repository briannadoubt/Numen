import Foundation
import NumenCore
import NumenSimulation

/// Defines how an entity participates in the physics system.
public enum DSLPhysicsMode: String, Sendable, Codable, Hashable {
    /// Entity is authoritative in NumenSimulation. Drives a RealityKit kinematic body.
    /// Physics is deterministic and affects gameplay.
    case simulated

    /// Entity uses RealityKit physics only for visual effects.
    /// Does not affect gameplay or authoritative simulation.
    case visualOnly

    /// Static geometry. No physics simulation, used as collision geometry only.
    case `static`
}

/// Sleep behavior configuration for an entity.
public struct SleepBehaviorConfiguration: Sendable, Equatable {
    /// Whether sleep is disabled (entity is always awake).
    public var preventSleep: Bool

    /// Velocity threshold below which the entity may sleep.
    public var threshold: Float?

    public init(preventSleep: Bool = false, threshold: Float? = nil) {
        self.preventSleep = preventSleep
        self.threshold = threshold
    }

    /// Configuration that prevents the entity from ever sleeping.
    public static let alwaysAwake = SleepBehaviorConfiguration(preventSleep: true)
}

/// Configuration for simulation behavior of an entity.
/// Applied via `.simulatable()` and related modifiers.
public struct SimulationModifiers: Sendable, Equatable {
    /// Whether this entity participates in the deterministic simulation.
    public var isSimulated: Bool = false

    /// Physics mode for hybrid RealityKit integration.
    /// Determines how the entity interacts with the physics system.
    public var physicsMode: DSLPhysicsMode = .simulated

    /// Initial velocity when spawned.
    public var initialVelocity: SimVec3 = .zero

    /// Initial impulse to apply at spawn (instant velocity change).
    public var initialImpulse: SimVec3?

    /// Initial force to apply at spawn (continuous push).
    public var initialForce: SimVec3?

    /// Initial angular impulse to apply at spawn (instant spin).
    public var initialAngularImpulse: SimVec3?

    /// Sleep configuration for this entity.
    public var sleepConfiguration: SleepBehaviorConfiguration?

    /// Mass affects physics interactions (future use).
    public var mass: Float = 1.0

    /// Collision shape for physics.
    public var collider: ColliderShape?

    /// Whether the collider is a trigger (no physics response, just events).
    public var isTrigger: Bool = false

    /// Maximum movement speed (overrides world default if set).
    public var maxSpeed: Float?

    /// Acceleration rate for movement.
    public var acceleration: Float?

    /// Velocity damping (0 = no damping, 1 = full damping per second).
    public var drag: Float = 0

    /// Bounciness (0 = no bounce, 1 = perfect bounce, > 1 = super-bouncy).
    public var restitution: Float = 0.0

    /// Surface friction (0 = frictionless, 1 = high friction).
    public var friction: Float = 0.5

    /// Gravity scale multiplier for this entity.
    /// 1.0 = normal gravity, 0 = floating/zero-g, negative = anti-gravity.
    public var gravityScale: Float = 1.0

    /// Per-entity tick callback identifier (for runtime to look up).
    /// The actual closure is stored separately due to Sendable constraints.
    public var tickCallbackID: TickCallbackID?

    /// Character controller configuration (if this entity uses a character controller).
    public var characterController: CharacterControllerConfiguration?

    /// Rigid body configuration (if this entity uses physics-based movement).
    public var rigidBody: RigidBodyConfiguration?

    public init() {}
}

/// Configuration for rigid body physics.
/// This is the DSL-side representation that gets converted to a RigidBody.
public struct RigidBodyConfiguration: Sendable, Equatable {
    /// Mass in kilograms. Must be positive for dynamic bodies.
    public var mass: Float

    /// Whether the body is kinematic (moved by code, not forces).
    public var isKinematic: Bool

    /// Linear drag coefficient. Opposes velocity.
    public var linearDrag: Float

    /// Whether gravity affects this body.
    public var useGravity: Bool

    /// Gravity scale multiplier (1.0 = normal gravity).
    public var gravityScale: Float

    /// Angular drag coefficient. Opposes angular velocity.
    public var angularDrag: Float

    /// Inertia tensor for rotational dynamics.
    public var inertiaTensor: InertiaTensor

    /// Axes on which rotation is frozen.
    public var freezeRotation: AxisMask

    /// Continuous collision detection configuration.
    public var ccd: CCDConfiguration

    public init(
        mass: Float = 1.0,
        isKinematic: Bool = false,
        linearDrag: Float = 0.0,
        useGravity: Bool = true,
        gravityScale: Float = 1.0,
        angularDrag: Float = 0.05,
        inertiaTensor: InertiaTensor = .default,
        freezeRotation: AxisMask = .none,
        ccd: CCDConfiguration = .disabled
    ) {
        self.mass = max(0.001, mass)
        self.isKinematic = isKinematic
        self.linearDrag = max(0, linearDrag)
        self.useGravity = useGravity
        self.gravityScale = gravityScale
        self.angularDrag = max(0, angularDrag)
        self.inertiaTensor = inertiaTensor
        self.freezeRotation = freezeRotation
        self.ccd = ccd
    }

    public static let `default` = RigidBodyConfiguration()
}

/// Configuration for character controller behavior.
/// This is the DSL-side representation that gets converted to a CharacterController.
public struct CharacterControllerConfiguration: Sendable, Equatable {
    // MARK: - Movement Parameters

    /// Base horizontal movement speed (units per second).
    public var walkSpeed: Float

    /// Sprint movement speed (units per second).
    public var runSpeed: Float

    /// How quickly the character accelerates to target speed.
    public var acceleration: Float

    /// How quickly the character decelerates to stop.
    public var deceleration: Float

    /// Multiplier for movement control while airborne (0.0 to 1.0).
    public var airControl: Float

    /// How fast the character can rotate to face movement direction (radians per second).
    public var turnSpeed: Float

    /// Slope angle threshold in radians for sliding.
    public var maxSlopeAngle: Float

    /// Whether movement input is interpreted relative to camera facing direction.
    public var cameraRelativeMovement: Bool

    // MARK: - Jump Parameters

    /// Jump height in units.
    public var jumpHeight: Float

    /// Number of additional jumps available after leaving ground (0 = single jump, 1 = double jump).
    public var extraJumps: Int

    /// Multiplier applied to upward velocity when jump is released early (0.0 to 1.0).
    public var jumpCutMultiplier: Float

    /// Grace period (seconds) after leaving ground where jump is still allowed.
    public var coyoteTime: Float

    /// Input buffer window (seconds) where jump input is remembered before landing.
    public var jumpBufferTime: Float

    /// Gravity multiplier when falling. Makes descent snappier.
    public var fallGravityMultiplier: Float

    /// Whether wall jumping is enabled.
    public var wallJumpEnabled: Bool

    /// Force applied during wall jump (x = away from wall, y = upward).
    public var wallJumpForce: (x: Float, y: Float)

    /// Whether wall jump consumes one of the extra jumps.
    public var wallJumpConsumesExtraJump: Bool

    /// Speed at which the character slides down a wall.
    public var wallSlideSpeed: Float

    // MARK: - Slope & Step Parameters

    /// Maximum height of obstacles the character can step over (units).
    public var maxStepHeight: Float

    /// Maximum distance to snap down to ground when walking over gaps (units).
    public var groundSnapDistance: Float

    /// Multiplier for slide speed on steep slopes.
    public var slideSpeedMultiplier: Float

    // MARK: - Root Motion Parameters

    /// Whether root motion is enabled for this character.
    public var rootMotionEnabled: Bool

    /// Blend factor between physics and root motion (0 = physics, 1 = root motion).
    public var rootMotionBlend: Float

    /// Whether root motion translation is applied.
    public var rootMotionTranslation: Bool

    /// Whether root motion rotation is applied.
    public var rootMotionRotation: Bool

    public init(
        walkSpeed: Float = 5.0,
        runSpeed: Float = 10.0,
        acceleration: Float = 50.0,
        deceleration: Float = 50.0,
        airControl: Float = 0.3,
        turnSpeed: Float = 10.0,
        maxSlopeAngle: Float = .pi / 4,
        cameraRelativeMovement: Bool = true,
        jumpHeight: Float = 2.0,
        extraJumps: Int = 0,
        jumpCutMultiplier: Float = 0.5,
        coyoteTime: Float = 0.12,
        jumpBufferTime: Float = 0.1,
        fallGravityMultiplier: Float = 1.5,
        wallJumpEnabled: Bool = false,
        wallJumpForce: (x: Float, y: Float) = (8, 10),
        wallJumpConsumesExtraJump: Bool = true,
        wallSlideSpeed: Float = 2.0,
        maxStepHeight: Float = 0.3,
        groundSnapDistance: Float = 0.2,
        slideSpeedMultiplier: Float = 1.5,
        rootMotionEnabled: Bool = false,
        rootMotionBlend: Float = 1.0,
        rootMotionTranslation: Bool = true,
        rootMotionRotation: Bool = true
    ) {
        self.walkSpeed = walkSpeed
        self.runSpeed = runSpeed
        self.acceleration = acceleration
        self.deceleration = deceleration
        self.airControl = airControl
        self.turnSpeed = turnSpeed
        self.maxSlopeAngle = maxSlopeAngle
        self.cameraRelativeMovement = cameraRelativeMovement
        self.jumpHeight = jumpHeight
        self.extraJumps = extraJumps
        self.jumpCutMultiplier = jumpCutMultiplier
        self.coyoteTime = coyoteTime
        self.jumpBufferTime = jumpBufferTime
        self.fallGravityMultiplier = fallGravityMultiplier
        self.wallJumpEnabled = wallJumpEnabled
        self.wallJumpForce = wallJumpForce
        self.wallJumpConsumesExtraJump = wallJumpConsumesExtraJump
        self.wallSlideSpeed = wallSlideSpeed
        self.maxStepHeight = maxStepHeight
        self.groundSnapDistance = groundSnapDistance
        self.slideSpeedMultiplier = slideSpeedMultiplier
        self.rootMotionEnabled = rootMotionEnabled
        self.rootMotionBlend = rootMotionBlend
        self.rootMotionTranslation = rootMotionTranslation
        self.rootMotionRotation = rootMotionRotation
    }

    public static let `default` = CharacterControllerConfiguration()

    // MARK: - Equatable (manual due to tuple)

    public static func == (lhs: CharacterControllerConfiguration, rhs: CharacterControllerConfiguration) -> Bool {
        lhs.walkSpeed == rhs.walkSpeed &&
        lhs.runSpeed == rhs.runSpeed &&
        lhs.acceleration == rhs.acceleration &&
        lhs.deceleration == rhs.deceleration &&
        lhs.airControl == rhs.airControl &&
        lhs.turnSpeed == rhs.turnSpeed &&
        lhs.maxSlopeAngle == rhs.maxSlopeAngle &&
        lhs.cameraRelativeMovement == rhs.cameraRelativeMovement &&
        lhs.jumpHeight == rhs.jumpHeight &&
        lhs.extraJumps == rhs.extraJumps &&
        lhs.jumpCutMultiplier == rhs.jumpCutMultiplier &&
        lhs.coyoteTime == rhs.coyoteTime &&
        lhs.jumpBufferTime == rhs.jumpBufferTime &&
        lhs.fallGravityMultiplier == rhs.fallGravityMultiplier &&
        lhs.wallJumpEnabled == rhs.wallJumpEnabled &&
        lhs.wallJumpForce.x == rhs.wallJumpForce.x &&
        lhs.wallJumpForce.y == rhs.wallJumpForce.y &&
        lhs.wallJumpConsumesExtraJump == rhs.wallJumpConsumesExtraJump &&
        lhs.wallSlideSpeed == rhs.wallSlideSpeed &&
        lhs.maxStepHeight == rhs.maxStepHeight &&
        lhs.groundSnapDistance == rhs.groundSnapDistance &&
        lhs.slideSpeedMultiplier == rhs.slideSpeedMultiplier &&
        lhs.rootMotionEnabled == rhs.rootMotionEnabled &&
        lhs.rootMotionBlend == rhs.rootMotionBlend &&
        lhs.rootMotionTranslation == rhs.rootMotionTranslation &&
        lhs.rootMotionRotation == rhs.rootMotionRotation
    }
}

/// Collision shape types for entities.
public enum ColliderShape: Sendable, Equatable {
    /// Sphere collider with given radius.
    case sphere(radius: Float)

    /// Box collider with uniform size.
    case box(size: Float)

    /// Box collider with separate dimensions.
    case box3D(width: Float, height: Float, depth: Float)

    /// Capsule collider (vertical).
    case capsule(radius: Float, height: Float)

    /// Derive collider from the entity's primitive geometry.
    case automatic
}

/// Identifier for tick callbacks, used to look up closures at runtime.
public struct TickCallbackID: Sendable, Equatable, Hashable {
    public let rawValue: UInt64

    public init(rawValue: UInt64) {
        self.rawValue = rawValue
    }
}

/// Counter for generating unique tick callback IDs.
private let tickCallbackIDCounter = TickCallbackIDCounter()

private final class TickCallbackIDCounter: @unchecked Sendable {
    private var _value: UInt64 = 1
    private let lock = NSLock()

    func next() -> TickCallbackID {
        lock.lock()
        defer { lock.unlock() }
        let id = _value
        _value += 1
        return TickCallbackID(rawValue: id)
    }
}

func generateTickCallbackID() -> TickCallbackID {
    tickCallbackIDCounter.next()
}

// MARK: - Entity Simulation Modifiers

extension EntityModifiable {
    /// Opt this entity into the deterministic simulation.
    /// Without this modifier, the entity is visual-only.
    public func simulatable() -> Self {
        withDescriptor { descriptor in
            if descriptor.modifiers.simulation == nil {
                descriptor.modifiers.simulation = SimulationModifiers()
            }
            descriptor.modifiers.simulation?.isSimulated = true
        }
    }

    /// Set the initial velocity when the entity spawns.
    public func velocity(_ velocity: SimVec3) -> Self {
        withDescriptor { descriptor in
            ensureSimulation(&descriptor)
            descriptor.modifiers.simulation?.initialVelocity = velocity
        }
    }

    /// Set velocity using components.
    public func velocity(x: Float = 0, y: Float = 0, z: Float = 0) -> Self {
        velocity(SimVec3(x: x, y: y, z: z))
    }

    /// Set the mass of the entity (affects physics interactions).
    public func mass(_ mass: Float) -> Self {
        withDescriptor { descriptor in
            ensureSimulation(&descriptor)
            descriptor.modifiers.simulation?.mass = max(0.001, mass)
        }
    }

    /// Add a collision shape to the entity.
    public func collider(_ shape: ColliderShape, isTrigger: Bool = false) -> Self {
        withDescriptor { descriptor in
            ensureSimulation(&descriptor)
            descriptor.modifiers.simulation?.collider = shape
            descriptor.modifiers.simulation?.isTrigger = isTrigger
        }
    }

    /// Set maximum movement speed for this entity.
    public func speed(_ maxSpeed: Float) -> Self {
        withDescriptor { descriptor in
            ensureSimulation(&descriptor)
            descriptor.modifiers.simulation?.maxSpeed = max(0, maxSpeed)
        }
    }

    /// Set acceleration rate for movement.
    public func acceleration(_ acceleration: Float) -> Self {
        withDescriptor { descriptor in
            ensureSimulation(&descriptor)
            descriptor.modifiers.simulation?.acceleration = max(0, acceleration)
        }
    }

    /// Set velocity damping (drag).
    /// 0 = no drag, higher values = more drag.
    public func drag(_ drag: Float) -> Self {
        withDescriptor { descriptor in
            ensureSimulation(&descriptor)
            descriptor.modifiers.simulation?.drag = SimMath.clamp01(drag)
        }
    }

    /// Set bounciness (restitution) for collisions.
    /// 0 = no bounce, 1 = perfect bounce, > 1 = super-bouncy (adds energy).
    public func restitution(_ restitution: Float) -> Self {
        withDescriptor { descriptor in
            ensureSimulation(&descriptor)
            descriptor.modifiers.simulation?.restitution = max(0, restitution)
        }
    }

    /// Set surface friction for collisions.
    /// 0 = frictionless (ice), 1 = high friction (rubber).
    public func friction(_ friction: Float) -> Self {
        withDescriptor { descriptor in
            ensureSimulation(&descriptor)
            descriptor.modifiers.simulation?.friction = SimMath.clamp01(friction)
        }
    }

    /// Set gravity scale for this entity.
    /// 1.0 = normal gravity, 0 = floating/zero-g, negative = anti-gravity.
    public func gravityScale(_ scale: Float) -> Self {
        withDescriptor { descriptor in
            ensureSimulation(&descriptor)
            descriptor.modifiers.simulation?.gravityScale = scale
        }
    }

    // MARK: - Sleep Configuration (15.7)

    /// Set the sleep velocity threshold for this entity.
    ///
    /// Entities with velocity below this threshold may be put to sleep
    /// to optimize simulation performance.
    ///
    /// Usage:
    /// ```swift
    /// Box(size: 1.0)
    ///     .simulatable()
    ///     .sleep(threshold: 0.01)  // Sleep when velocity < 0.01
    /// ```
    public func sleep(threshold: Float) -> Self {
        withDescriptor { descriptor in
            ensureSimulation(&descriptor)
            descriptor.modifiers.simulation?.sleepConfiguration = SleepBehaviorConfiguration(
                preventSleep: false,
                threshold: threshold
            )
        }
    }

    /// Prevent this entity from ever sleeping.
    ///
    /// The entity will always be actively simulated, even when stationary.
    /// Use sparingly as this affects performance.
    ///
    /// Usage:
    /// ```swift
    /// Sphere(radius: 0.5)
    ///     .simulatable()
    ///     .preventSleep()  // Never goes to sleep
    /// ```
    public func preventSleep() -> Self {
        withDescriptor { descriptor in
            ensureSimulation(&descriptor)
            descriptor.modifiers.simulation?.sleepConfiguration = .alwaysAwake
        }
    }

    // MARK: - Initial Forces/Impulses (15.7)

    /// Apply a continuous force to this entity at spawn.
    ///
    /// Forces are applied over time and produce acceleration based on mass (F = ma).
    /// The force is applied during the first tick after spawn.
    ///
    /// Usage:
    /// ```swift
    /// Box(size: 1.0)
    ///     .simulatable()
    ///     .initialForce(SimVec3(x: 0, y: 10, z: 0))  // Upward force
    /// ```
    public func initialForce(_ force: SimVec3) -> Self {
        withDescriptor { descriptor in
            ensureSimulation(&descriptor)
            descriptor.modifiers.simulation?.initialForce = force
        }
    }

    /// Apply a continuous force using components.
    public func initialForce(x: Float = 0, y: Float = 0, z: Float = 0) -> Self {
        initialForce(SimVec3(x: x, y: y, z: z))
    }

    /// Apply an instant impulse to this entity at spawn.
    ///
    /// Impulses immediately change velocity (instant velocity change).
    /// The impulse is applied during the first tick after spawn.
    ///
    /// Usage:
    /// ```swift
    /// Sphere(radius: 0.3)
    ///     .simulatable()
    ///     .initialImpulse(SimVec3(x: 5, y: 3, z: 0))  // Launch velocity
    /// ```
    public func initialImpulse(_ impulse: SimVec3) -> Self {
        withDescriptor { descriptor in
            ensureSimulation(&descriptor)
            descriptor.modifiers.simulation?.initialImpulse = impulse
        }
    }

    /// Apply an instant impulse using components.
    public func initialImpulse(x: Float = 0, y: Float = 0, z: Float = 0) -> Self {
        initialImpulse(SimVec3(x: x, y: y, z: z))
    }

    /// Apply an instant angular impulse to this entity at spawn.
    ///
    /// Angular impulses immediately give the entity rotational velocity (spin).
    /// The impulse is applied during the first tick after spawn.
    ///
    /// Usage:
    /// ```swift
    /// Box(size: 1.0)
    ///     .simulatable()
    ///     .initialAngularImpulse(SimVec3(x: 0, y: 2, z: 0))  // Spin around Y
    /// ```
    public func initialAngularImpulse(_ impulse: SimVec3) -> Self {
        withDescriptor { descriptor in
            ensureSimulation(&descriptor)
            descriptor.modifiers.simulation?.initialAngularImpulse = impulse
        }
    }

    /// Apply an instant angular impulse using components.
    public func initialAngularImpulse(x: Float = 0, y: Float = 0, z: Float = 0) -> Self {
        initialAngularImpulse(SimVec3(x: x, y: y, z: z))
    }

    /// Add a character controller to this entity with default parameters.
    /// Enables acceleration-based movement with ground/air state handling.
    ///
    /// Usage:
    /// ```swift
    /// Model(named: "Character")
    ///     .simulatable()
    ///     .characterController()
    ///     .collider(.capsule(radius: 0.3, height: 1.8))
    /// ```
    public func characterController() -> Self {
        withDescriptor { descriptor in
            ensureSimulation(&descriptor)
            descriptor.modifiers.simulation?.characterController = .default
        }
    }

    /// Add a character controller with custom parameters.
    ///
    /// Usage:
    /// ```swift
    /// Model(named: "Character")
    ///     .simulatable()
    ///     .characterController(
    ///         walkSpeed: 5,
    ///         runSpeed: 10,
    ///         jumpHeight: 2.5,
    ///         extraJumps: 1  // double jump
    ///     )
    /// ```
    public func characterController(
        walkSpeed: Float = 5.0,
        runSpeed: Float = 10.0,
        acceleration: Float = 50.0,
        deceleration: Float = 50.0,
        airControl: Float = 0.3,
        turnSpeed: Float = 10.0,
        maxSlopeAngle: Float = .pi / 4,
        cameraRelativeMovement: Bool = true,
        jumpHeight: Float = 2.0,
        extraJumps: Int = 0,
        jumpCutMultiplier: Float = 0.5,
        coyoteTime: Float = 0.12,
        jumpBufferTime: Float = 0.1,
        fallGravityMultiplier: Float = 1.5,
        wallJumpEnabled: Bool = false,
        wallJumpForce: (x: Float, y: Float) = (8, 10),
        wallJumpConsumesExtraJump: Bool = true,
        wallSlideSpeed: Float = 2.0,
        maxStepHeight: Float = 0.3,
        groundSnapDistance: Float = 0.2,
        slideSpeedMultiplier: Float = 1.5
    ) -> Self {
        withDescriptor { descriptor in
            ensureSimulation(&descriptor)
            descriptor.modifiers.simulation?.characterController = CharacterControllerConfiguration(
                walkSpeed: walkSpeed,
                runSpeed: runSpeed,
                acceleration: acceleration,
                deceleration: deceleration,
                airControl: airControl,
                turnSpeed: turnSpeed,
                maxSlopeAngle: maxSlopeAngle,
                cameraRelativeMovement: cameraRelativeMovement,
                jumpHeight: jumpHeight,
                extraJumps: extraJumps,
                jumpCutMultiplier: jumpCutMultiplier,
                coyoteTime: coyoteTime,
                jumpBufferTime: jumpBufferTime,
                fallGravityMultiplier: fallGravityMultiplier,
                wallJumpEnabled: wallJumpEnabled,
                wallJumpForce: wallJumpForce,
                wallJumpConsumesExtraJump: wallJumpConsumesExtraJump,
                wallSlideSpeed: wallSlideSpeed,
                maxStepHeight: maxStepHeight,
                groundSnapDistance: groundSnapDistance,
                slideSpeedMultiplier: slideSpeedMultiplier
            )
        }
    }

    /// Add a character controller with a pre-built configuration.
    public func characterController(_ config: CharacterControllerConfiguration) -> Self {
        withDescriptor { descriptor in
            ensureSimulation(&descriptor)
            descriptor.modifiers.simulation?.characterController = config
        }
    }

    /// Enable root motion with specified options.
    ///
    /// Root motion extracts movement from animation data and applies it to the entity.
    /// This is useful for attacks, climbing, vaulting, and other animation-driven movement.
    ///
    /// Usage:
    /// ```swift
    /// Model(named: "Character")
    ///     .characterController()
    ///     .rootMotion(enabled: true)
    /// ```
    public func rootMotion(
        enabled: Bool = true,
        translation: Bool = true,
        rotation: Bool = true
    ) -> Self {
        withDescriptor { descriptor in
            ensureSimulation(&descriptor)
            descriptor.modifiers.simulation?.characterController?.rootMotionEnabled = enabled
            descriptor.modifiers.simulation?.characterController?.rootMotionTranslation = translation
            descriptor.modifiers.simulation?.characterController?.rootMotionRotation = rotation
        }
    }

    /// Set the blend factor between physics/input and root motion.
    ///
    /// - Parameter blend: 0.0 = pure physics/input, 1.0 = pure root motion.
    ///   Values in between provide a smooth blend.
    ///
    /// Usage:
    /// ```swift
    /// Model(named: "Character")
    ///     .characterController()
    ///     .rootMotion(enabled: true)
    ///     .rootMotionBlend(0.8)  // 80% animation, 20% input
    /// ```
    public func rootMotionBlend(_ blend: Float) -> Self {
        withDescriptor { descriptor in
            ensureSimulation(&descriptor)
            descriptor.modifiers.simulation?.characterController?.rootMotionBlend = SimMath.clamp01(blend)
        }
    }

    // MARK: - Rigid Body Modifiers

    /// Add a rigid body component with default parameters.
    /// Enables physics-based movement where forces produce acceleration (F = ma).
    ///
    /// Usage:
    /// ```swift
    /// Box(size: 1)
    ///     .simulatable()
    ///     .rigidBody()
    ///     .collider(.box(size: 1))
    /// ```
    public func rigidBody() -> Self {
        withDescriptor { descriptor in
            ensureSimulation(&descriptor)
            descriptor.modifiers.simulation?.rigidBody = .default
        }
    }

    /// Add a rigid body component with specified mass.
    /// Mass affects how forces produce acceleration (a = F/m).
    ///
    /// Usage:
    /// ```swift
    /// Box(size: 1)
    ///     .simulatable()
    ///     .rigidBody(mass: 10)
    ///     .collider(.box(size: 1))
    /// ```
    public func rigidBody(mass: Float) -> Self {
        withDescriptor { descriptor in
            ensureSimulation(&descriptor)
            descriptor.modifiers.simulation?.rigidBody = RigidBodyConfiguration(mass: mass)
        }
    }

    /// Add a rigid body component with custom parameters.
    ///
    /// Usage:
    /// ```swift
    /// Sphere(radius: 0.5)
    ///     .simulatable()
    ///     .rigidBody(mass: 5, drag: 0.1)
    ///     .collider(.sphere(radius: 0.5))
    /// ```
    public func rigidBody(
        mass: Float = 1.0,
        drag: Float = 0.0,
        useGravity: Bool = true,
        gravityScale: Float = 1.0
    ) -> Self {
        withDescriptor { descriptor in
            ensureSimulation(&descriptor)
            descriptor.modifiers.simulation?.rigidBody = RigidBodyConfiguration(
                mass: mass,
                isKinematic: false,
                linearDrag: drag,
                useGravity: useGravity,
                gravityScale: gravityScale
            )
        }
    }

    /// Add a kinematic rigid body (infinite mass, not affected by forces).
    /// Kinematic bodies can push dynamic bodies but aren't pushed themselves.
    ///
    /// Usage:
    /// ```swift
    /// Box(size: 2)
    ///     .simulatable()
    ///     .kinematicBody()
    ///     .collider(.box(size: 2))
    /// ```
    public func kinematicBody() -> Self {
        withDescriptor { descriptor in
            ensureSimulation(&descriptor)
            descriptor.modifiers.simulation?.rigidBody = RigidBodyConfiguration(
                mass: 1.0,
                isKinematic: true
            )
        }
    }

    /// Add a rigid body component with a pre-built configuration.
    public func rigidBody(_ config: RigidBodyConfiguration) -> Self {
        withDescriptor { descriptor in
            ensureSimulation(&descriptor)
            descriptor.modifiers.simulation?.rigidBody = config
        }
    }

    // MARK: - Angular Properties Modifiers

    /// Set the angular drag coefficient for the rigid body.
    /// Higher values cause rotation to slow down faster.
    ///
    /// Usage:
    /// ```swift
    /// Box(size: 1)
    ///     .rigidBody()
    ///     .angularDrag(0.1)
    /// ```
    public func angularDrag(_ drag: Float) -> Self {
        withDescriptor { descriptor in
            descriptor.modifiers.simulation?.rigidBody?.angularDrag = max(0, drag)
        }
    }

    /// Freeze rotation on specific axes.
    /// The body won't rotate around frozen axes.
    ///
    /// Usage:
    /// ```swift
    /// Box(size: 1)
    ///     .rigidBody()
    ///     .freezeRotation(.y)  // Can only spin around Y axis
    /// ```
    public func freezeRotation(_ axes: AxisMask) -> Self {
        withDescriptor { descriptor in
            descriptor.modifiers.simulation?.rigidBody?.freezeRotation = axes
        }
    }

    /// Set the inertia tensor for rotational dynamics.
    /// Determines how the body resists rotation around each axis.
    ///
    /// Usage:
    /// ```swift
    /// Box(size: 1)
    ///     .rigidBody()
    ///     .inertiaTensor(.box(width: 1, height: 1, depth: 1, mass: 1))
    /// ```
    public func inertiaTensor(_ tensor: InertiaTensor) -> Self {
        withDescriptor { descriptor in
            descriptor.modifiers.simulation?.rigidBody?.inertiaTensor = tensor
        }
    }

    /// Configure the inertia tensor for a sphere shape.
    ///
    /// Usage:
    /// ```swift
    /// Sphere(radius: 0.5)
    ///     .rigidBody(mass: 1)
    ///     .inertiaSphere(radius: 0.5)
    /// ```
    public func inertiaSphere(radius: Float) -> Self {
        withDescriptor { descriptor in
            let mass = descriptor.modifiers.simulation?.rigidBody?.mass ?? 1.0
            descriptor.modifiers.simulation?.rigidBody?.inertiaTensor = .sphere(radius: radius, mass: mass)
        }
    }

    /// Configure the inertia tensor for a box shape.
    ///
    /// Usage:
    /// ```swift
    /// Box(size: 1)
    ///     .rigidBody(mass: 1)
    ///     .inertiaBox(width: 1, height: 1, depth: 1)
    /// ```
    public func inertiaBox(width: Float, height: Float, depth: Float) -> Self {
        withDescriptor { descriptor in
            let mass = descriptor.modifiers.simulation?.rigidBody?.mass ?? 1.0
            descriptor.modifiers.simulation?.rigidBody?.inertiaTensor = .box(width: width, height: height, depth: depth, mass: mass)
        }
    }

    /// Configure the inertia tensor for a cylinder shape.
    ///
    /// Usage:
    /// ```swift
    /// Cylinder(radius: 0.5, height: 2)
    ///     .rigidBody(mass: 1)
    ///     .inertiaCylinder(radius: 0.5, height: 2)
    /// ```
    public func inertiaCylinder(radius: Float, height: Float) -> Self {
        withDescriptor { descriptor in
            let mass = descriptor.modifiers.simulation?.rigidBody?.mass ?? 1.0
            descriptor.modifiers.simulation?.rigidBody?.inertiaTensor = .cylinder(radius: radius, height: height, mass: mass)
        }
    }

    /// Configure the inertia tensor for a capsule shape.
    ///
    /// Usage:
    /// ```swift
    /// Model(named: "Character")
    ///     .rigidBody(mass: 70)
    ///     .inertiaCapsule(radius: 0.3, height: 1.8)
    /// ```
    public func inertiaCapsule(radius: Float, height: Float) -> Self {
        withDescriptor { descriptor in
            let mass = descriptor.modifiers.simulation?.rigidBody?.mass ?? 1.0
            descriptor.modifiers.simulation?.rigidBody?.inertiaTensor = .capsule(radius: radius, height: height, mass: mass)
        }
    }

    // MARK: - Continuous Collision Detection Modifiers

    /// Enable continuous collision detection for this rigid body.
    /// CCD prevents fast-moving objects from tunneling through thin geometry.
    ///
    /// Usage:
    /// ```swift
    /// Sphere(radius: 0.1)
    ///     .rigidBody(mass: 0.1)
    ///     .continuousCollision()  // Standard CCD
    /// ```
    public func continuousCollision(_ mode: CCDMode = .sweep) -> Self {
        withDescriptor { descriptor in
            descriptor.modifiers.simulation?.rigidBody?.ccd.mode = mode
        }
    }

    /// Configure continuous collision detection with custom parameters.
    ///
    /// Usage:
    /// ```swift
    /// Sphere(radius: 0.05)  // Small, fast projectile
    ///     .rigidBody(mass: 0.01)
    ///     .continuousCollision(mode: .speculative, threshold: 2.0, maxSubsteps: 8)
    /// ```
    public func continuousCollision(
        mode: CCDMode = .sweep,
        threshold: Float = 5.0,
        maxSubsteps: Int = 4,
        skinWidth: Float = 0.01
    ) -> Self {
        withDescriptor { descriptor in
            descriptor.modifiers.simulation?.rigidBody?.ccd = CCDConfiguration(
                mode: mode,
                velocityThreshold: threshold,
                maxSubsteps: maxSubsteps,
                skinWidth: skinWidth
            )
        }
    }

    /// Set the velocity threshold for CCD activation.
    /// Objects moving slower than this use discrete collision detection.
    ///
    /// Usage:
    /// ```swift
    /// Sphere(radius: 0.1)
    ///     .rigidBody()
    ///     .continuousCollision()
    ///     .ccdThreshold(3.0)  // Activate CCD at lower speeds
    /// ```
    public func ccdThreshold(_ threshold: Float) -> Self {
        withDescriptor { descriptor in
            descriptor.modifiers.simulation?.rigidBody?.ccd.velocityThreshold = max(0.1, threshold)
        }
    }

    /// Apply a preset CCD configuration for projectiles.
    /// Uses aggressive settings for bullets, arrows, and other fast objects.
    ///
    /// Usage:
    /// ```swift
    /// Sphere(radius: 0.02)  // Bullet
    ///     .rigidBody(mass: 0.005)
    ///     .projectileCCD()
    /// ```
    public func projectileCCD() -> Self {
        withDescriptor { descriptor in
            descriptor.modifiers.simulation?.rigidBody?.ccd = .projectile
        }
    }
}

/// Ensure simulation modifiers exist on the descriptor.
private func ensureSimulation(_ descriptor: inout EntityDescriptor) {
    if descriptor.modifiers.simulation == nil {
        descriptor.modifiers.simulation = SimulationModifiers()
        descriptor.modifiers.simulation?.isSimulated = true
    }
}

// MARK: - Tick Callback Modifier

extension EntityModifiable {
    /// Register a callback to run every simulation tick for this entity.
    ///
    /// Usage:
    /// ```swift
    /// Sphere(radius: 0.2, color: .blue)
    ///     .simulatable()
    ///     .onTick { context in
    ///         print("Entity \(context.entityID) at tick \(context.tick)")
    ///     }
    /// ```
    public func onTick(_ callback: @escaping @Sendable (EntityTickContext) -> Void) -> Self {
        let callbackID = TickCallbackRegistry.shared.register(callback)
        return withDescriptor { descriptor in
            ensureSimulation(&descriptor)
            descriptor.modifiers.simulation?.tickCallbackID = callbackID
        }
    }
}

// MARK: - Physics Mode Modifier

extension EntityModifiable {
    /// Set the physics mode for hybrid RealityKit integration.
    ///
    /// Physics modes determine how an entity participates in the physics system:
    /// - `.simulated`: Authoritative in NumenSimulation, drives RealityKit kinematic body
    /// - `.visualOnly`: Uses RealityKit physics only (cosmetic effects, debris)
    /// - `.static`: Static collision geometry, no physics simulation
    ///
    /// Usage:
    /// ```swift
    /// // Authoritative simulation body (gameplay-affecting)
    /// Box(size: 1)
    ///     .rigidBody(mass: 10)
    ///     .physicsMode(.simulated)
    ///
    /// // Visual-only physics (debris, particles)
    /// Box(size: 0.1)
    ///     .physicsMode(.visualOnly)
    ///
    /// // Static environment (optimized)
    /// Ground(size: 20)
    ///     .physicsMode(.static)
    /// ```
    public func physicsMode(_ mode: DSLPhysicsMode) -> Self {
        withDescriptor { descriptor in
            ensureSimulation(&descriptor)
            descriptor.modifiers.simulation?.physicsMode = mode

            // Visual-only entities should not be simulated authoritatively
            if mode == .visualOnly {
                descriptor.modifiers.simulation?.isSimulated = false
            }
        }
    }
}
