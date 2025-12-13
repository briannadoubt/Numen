import Foundation
import NumenCore
import NumenSimulation

/// Converts DSL `EntityDescriptor` to simulation `EntityState`.
/// This bridges the declarative DSL representation to the deterministic simulation.
public struct EntityDescriptorConverter {

    public init() {}

    /// Convert a DSL entity descriptor to a simulation entity state.
    public func convert(_ descriptor: EntityDescriptor) -> EntityState {
        var state = EntityState(id: descriptor.id)

        // Apply transform
        state.transform = SimTransform(
            position: descriptor.transform.position,
            rotation: descriptor.transform.rotation,
            scale: descriptor.transform.scale
        )

        // Apply simulation modifiers if present
        if let sim = descriptor.modifiers.simulation, sim.isSimulated {
            // Kinematics
            state.kinematics = EntityState.Kinematics(
                linearVelocity: sim.initialVelocity,
                linearAcceleration: .zero,
                angularVelocity: .zero,
                maxSpeedOverride: sim.maxSpeed,
                damping: sim.drag
            )

            // Gameplay flags
            state.flags = [.isDynamic, .isVisible]

            // Collision shape
            // Check both simulation and lifecycle modifiers for isTrigger flag
            let isTrigger = sim.isTrigger || (descriptor.modifiers.lifecycle?.isTrigger ?? false)
            if let colliderShape = sim.collider {
                state.collision = makeCollision(from: colliderShape, primitive: descriptor.primitive, isTrigger: isTrigger)
            } else {
                // Auto-derive collision from primitive
                state.collision = makeCollision(from: .automatic, primitive: descriptor.primitive, isTrigger: isTrigger)
            }

            // Store physics properties as attributes
            if sim.mass != 1.0 {
                state.attributes.upsertValue(
                    EntityState.AttributeValue(current: sim.mass, minimum: 0.001, maximum: 10000),
                    for: EntityState.AttributeKey(rawValue: "physics.mass")
                )
            }
            if sim.restitution != 0.0 {
                state.attributes.upsertValue(
                    EntityState.AttributeValue(current: sim.restitution, minimum: 0, maximum: 10),
                    for: EntityState.AttributeKey(rawValue: "physics.restitution")
                )
            }
            if sim.friction != 0.5 {
                state.attributes.upsertValue(
                    EntityState.AttributeValue(current: sim.friction, minimum: 0, maximum: 1),
                    for: EntityState.AttributeKey(rawValue: "physics.friction")
                )
            }
            if let acceleration = sim.acceleration {
                state.attributes.upsertValue(
                    EntityState.AttributeValue(current: acceleration, minimum: 0, maximum: 1000),
                    for: EntityState.AttributeKey(rawValue: "physics.acceleration")
                )
            }
            if sim.gravityScale != 1.0 {
                state.attributes.upsertValue(
                    EntityState.AttributeValue(current: sim.gravityScale, minimum: -100, maximum: 100),
                    for: EntityState.AttributeKey(rawValue: "physics.gravityScale")
                )
            }

            // Convert character controller configuration
            if let ccConfig = sim.characterController {
                state.characterController = CharacterController(
                    parameters: CharacterControllerParameters(
                        walkSpeed: ccConfig.walkSpeed,
                        runSpeed: ccConfig.runSpeed,
                        acceleration: ccConfig.acceleration,
                        deceleration: ccConfig.deceleration,
                        airControl: ccConfig.airControl,
                        turnSpeed: ccConfig.turnSpeed,
                        maxSlopeAngle: ccConfig.maxSlopeAngle,
                        cameraRelativeMovement: ccConfig.cameraRelativeMovement,
                        jumpHeight: ccConfig.jumpHeight,
                        extraJumps: ccConfig.extraJumps,
                        jumpCutMultiplier: ccConfig.jumpCutMultiplier,
                        coyoteTime: ccConfig.coyoteTime,
                        jumpBufferTime: ccConfig.jumpBufferTime,
                        fallGravityMultiplier: ccConfig.fallGravityMultiplier,
                        wallJumpEnabled: ccConfig.wallJumpEnabled,
                        wallJumpForce: SimVec2(x: ccConfig.wallJumpForce.x, y: ccConfig.wallJumpForce.y),
                        wallJumpConsumesExtraJump: ccConfig.wallJumpConsumesExtraJump,
                        wallSlideSpeed: ccConfig.wallSlideSpeed,
                        maxStepHeight: ccConfig.maxStepHeight,
                        groundSnapDistance: ccConfig.groundSnapDistance,
                        slideSpeedMultiplier: ccConfig.slideSpeedMultiplier
                    )
                )
            }

            // Convert rigid body configuration
            if let rbConfig = sim.rigidBody {
                // Determine if body can sleep (preventSleep inverts canSleep)
                let canSleep = !(sim.sleepConfiguration?.preventSleep ?? false)

                var rigidBody = RigidBody(
                    mass: rbConfig.mass,
                    isKinematic: rbConfig.isKinematic,
                    linearDrag: rbConfig.linearDrag,
                    useGravity: rbConfig.useGravity,
                    gravityScale: rbConfig.gravityScale,
                    angularDrag: rbConfig.angularDrag,
                    inertiaTensor: rbConfig.inertiaTensor,
                    freezeRotation: rbConfig.freezeRotation,
                    ccd: rbConfig.ccd,
                    canSleep: canSleep
                )

                // Apply initial impulses if specified
                if let impulse = sim.initialImpulse {
                    rigidBody.applyImpulse(impulse)
                }
                if let angularImpulse = sim.initialAngularImpulse {
                    rigidBody.applyAngularImpulse(angularImpulse)
                }

                state.rigidBody = rigidBody
            }
        } else {
            // Visual-only entity
            state.flags = [.isVisible]
        }

        // Apply network modifiers if present
        if let network = descriptor.modifiers.network, network.isNetworked {
            // Set authority flag for server-authoritative entities
            if case .server = network.authority {
                state.flags.insert(.isAuthoritative)
            }

            // Set controlling player for player-owned entities
            if case .player(let playerID) = network.authority {
                state.controllingPlayer = playerID
                state.flags.insert(.isPlayerControlled)
            }

            // Store network configuration as attributes
            if network.syncConfig.syncRate != 1 {
                state.attributes.upsertValue(
                    EntityState.AttributeValue(
                        current: Float(network.syncConfig.syncRate),
                        minimum: 1,
                        maximum: 255
                    ),
                    for: EntityState.AttributeKey(rawValue: "network.syncRate")
                )
            }

            if let relevance = network.syncConfig.relevanceDistance {
                state.attributes.upsertValue(
                    EntityState.AttributeValue(current: relevance, minimum: 0, maximum: 10000),
                    for: EntityState.AttributeKey(rawValue: "network.relevanceDistance")
                )
            }

            if network.syncConfig.priority != 128 {
                state.attributes.upsertValue(
                    EntityState.AttributeValue(
                        current: Float(network.syncConfig.priority),
                        minimum: 0,
                        maximum: 255
                    ),
                    for: EntityState.AttributeKey(rawValue: "network.priority")
                )
            }

            // Store prediction mode
            switch network.predictionMode {
            case .predicted:
                state.attributes.upsertValue(
                    EntityState.AttributeValue(current: 1, minimum: 0, maximum: 2),
                    for: EntityState.AttributeKey(rawValue: "network.predictionMode")
                )
            case .interpolated(let delayTicks):
                state.attributes.upsertValue(
                    EntityState.AttributeValue(current: 2, minimum: 0, maximum: 2),
                    for: EntityState.AttributeKey(rawValue: "network.predictionMode")
                )
                if delayTicks > 0 {
                    state.attributes.upsertValue(
                        EntityState.AttributeValue(
                            current: Float(delayTicks),
                            minimum: 0,
                            maximum: 255
                        ),
                        for: EntityState.AttributeKey(rawValue: "network.interpolationDelay")
                    )
                }
            case .none:
                break
            }
        }

        // Apply input modifiers - set controlling player
        if let input = descriptor.modifiers.input, let controller = input.controller {
            switch controller {
            case .player(let playerID):
                state.controllingPlayer = playerID
                state.flags.insert(.isPlayerControlled)
            case .local:
                // Mark as player controlled - the actual PlayerID will be set at runtime
                // by DSLEngineController when it knows the local player UUID
                state.flags.insert(.isPlayerControlled)
            case .ai:
                // AI controlled entities don't have a controlling player
                break
            }
        }

        // Apply DSL attribute modifiers
        if let attributeStorage = descriptor.modifiers.attributes {
            for config in attributeStorage.attributes {
                state.attributes.upsertValue(
                    EntityState.AttributeValue(
                        current: config.initialValue,
                        minimum: config.minimum,
                        maximum: config.maximum,
                        regenPerSecond: config.regenPerSecond
                    ),
                    for: config.key.simulationKey
                )
            }
        }

        return state
    }

    /// Convert DSL collider shape to EntityState collision bounds.
    private func makeCollision(from shape: ColliderShape, primitive: PrimitiveType, isTrigger: Bool = false) -> EntityState.Collision {
        switch shape {
        case .sphere(let radius):
            return EntityState.Collision(
                offset: .zero,
                halfExtents: SimVec3(x: radius, y: radius, z: radius),
                isTrigger: isTrigger
            )

        case .box(let size):
            let half = size / 2
            return EntityState.Collision(
                offset: .zero,
                halfExtents: SimVec3(x: half, y: half, z: half),
                isTrigger: isTrigger
            )

        case .box3D(let width, let height, let depth):
            return EntityState.Collision(
                offset: .zero,
                halfExtents: SimVec3(x: width / 2, y: height / 2, z: depth / 2),
                isTrigger: isTrigger
            )

        case .capsule(let radius, let height):
            // Approximate capsule as box for now
            return EntityState.Collision(
                offset: .zero,
                halfExtents: SimVec3(x: radius, y: height / 2, z: radius),
                isTrigger: isTrigger
            )

        case .automatic:
            // Derive from primitive type
            return deriveCollisionFromPrimitive(primitive, isTrigger: isTrigger)
        }
    }

    /// Derive collision bounds from the entity's primitive geometry.
    private func deriveCollisionFromPrimitive(_ primitive: PrimitiveType, isTrigger: Bool = false) -> EntityState.Collision {
        switch primitive {
        case .sphere(let radius, _):
            return EntityState.Collision(
                offset: .zero,
                halfExtents: SimVec3(x: radius, y: radius, z: radius),
                isTrigger: isTrigger
            )

        case .box(let size, _):
            let half = size / 2
            return EntityState.Collision(
                offset: .zero,
                halfExtents: SimVec3(x: half, y: half, z: half),
                isTrigger: isTrigger
            )

        case .box3D(let width, let height, let depth, _):
            return EntityState.Collision(
                offset: .zero,
                halfExtents: SimVec3(x: width / 2, y: height / 2, z: depth / 2),
                isTrigger: isTrigger
            )

        case .ground(let size):
            // Ground is a flat plane
            return EntityState.Collision(
                offset: .zero,
                halfExtents: SimVec3(x: size / 2, y: 0.01, z: size / 2),
                isTrigger: isTrigger
            )

        case .model:
            // Default to unit cube for models
            return EntityState.Collision(
                offset: .zero,
                halfExtents: SimVec3(x: 0.5, y: 0.5, z: 0.5),
                isTrigger: isTrigger
            )
        }
    }
}

// MARK: - Batch Conversion

public extension EntityDescriptorConverter {
    /// Convert all simulatable entities from a compiled scene.
    func convertSimulatableEntities(from scene: CompiledScene) -> [EntityState] {
        scene.entities
            .filter { $0.modifiers.simulation?.isSimulated == true }
            .map { convert($0) }
    }

    /// Convert all entities (simulatable and visual-only) from a compiled scene.
    func convertAllEntities(from scene: CompiledScene) -> [EntityState] {
        scene.entities.map { convert($0) }
    }
}
