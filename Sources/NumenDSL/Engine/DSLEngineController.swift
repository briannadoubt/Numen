import Foundation
import NumenCore
import NumenRuntime
import NumenSimulation

/// Manages the NumenEngine lifecycle for a DSL scene.
/// This controller creates, configures, and runs the engine automatically.
@MainActor
public final class DSLEngineController: @unchecked Sendable {
    private let compiledScene: CompiledScene
    private let configuration: EngineConfiguration
    private var engine: NumenEngine?
    private var entityMap: [EntityID: EntityDescriptor] = [:]
    private let converter = EntityDescriptorConverter()

    /// Input bridge for handling player input.
    public let inputBridge = InputBridge()

    /// Callbacks invoked on each renderer frame.
    public var onFrame: ((RendererFrame) -> Void)?

    public init(compiledScene: CompiledScene, configuration: EngineConfiguration) {
        self.compiledScene = compiledScene
        self.configuration = configuration

        // Build entity map for quick lookups
        for descriptor in compiledScene.entities {
            entityMap[descriptor.id] = descriptor
        }

        // Register input bindings from descriptors
        for descriptor in compiledScene.entities {
            if let inputMods = descriptor.modifiers.input {
                inputBridge.registerBindings(
                    for: descriptor.id,
                    bindings: inputMods.bindings,
                    controller: inputMods.controller,
                    actionBindings: inputMods.actionBindings
                )
            }
        }
    }

    /// Start the engine and register all DSL entities.
    public func start() async {
        guard engine == nil else { return }

        // Create renderer callbacks that forward to our handler
        let rendererCallbacks = RendererCallbacks(
            onEndpointChanged: { [weak self] _ in
                _ = self
            },
            onFrame: { [weak self] frame in
                Task { @MainActor in
                    self?.handleFrame(frame)
                }
            }
        )

        // Create engine with DSL configuration
        let hooks = NumenEngine.Hooks(renderer: rendererCallbacks)
        let newEngine = NumenEngine(config: configuration, hooks: hooks)

        engine = newEngine
        await newEngine.start()

        // Get the local player ID AFTER start() since start() resets the player registry
        let localPlayerUUID = inputBridge.localPlayerUUID
        let localPlayerID = await newEngine.playerID(for: localPlayerUUID)

        // Pre-convert entities and assign local player to locally-controlled entities
        var entities: [WorldState.Entity] = []
        for descriptor in compiledScene.entities {
            guard descriptor.modifiers.simulation?.isSimulated == true else { continue }

            var state = converter.convert(descriptor)

            // If this entity is locally controlled, assign the local player ID
            if let input = descriptor.modifiers.input, case .local = input.controller {
                state.controllingPlayer = localPlayerID
            }

            entities.append(WorldState.Entity(state: state))
        }

        // Copy to immutable for Sendable closure
        let entitiesToRegister = entities

        // Convert world bounds configuration to AxisAlignedBounds if set
        let worldBounds: AxisAlignedBounds?
        if let boundsConfig = compiledScene.configuration.worldBounds {
            worldBounds = AxisAlignedBounds(
                center: boundsConfig.center,
                halfExtents: boundsConfig.halfExtents
            )
        } else {
            worldBounds = nil
        }

        // Register simulatable entities with the world AFTER start()
        // (start() resets the world state, so we must add entities after)
        await newEngine.updateWorldForTesting { @Sendable world in
            for entity in entitiesToRegister {
                world.upsert(entity: entity)
            }

            // Set up collision space bounds
            if let bounds = worldBounds {
                world.collisionSpace.worldBounds = bounds
            }
        }
    }

    /// Stop the engine.
    public func stop() async {
        guard let engine = engine else { return }
        await engine.stop()
        self.engine = nil
    }

    /// Pause the engine.
    public func pause() async {
        await engine?.pause()
    }

    /// Resume the engine.
    public func resume() async {
        await engine?.resume()
    }

    /// Get the current engine state.
    public var state: NumenEngine.State {
        get async {
            await engine?.state ?? .idle
        }
    }

    /// Handle incoming renderer frames.
    private func handleFrame(_ frame: RendererFrame) {
        // Forward to external handler
        onFrame?(frame)

        // Submit any pending input to the engine
        submitPendingInput()

        // Execute tick callbacks
        executeTickCallbacks(for: frame)
    }

    /// Submit accumulated input to the engine.
    private func submitPendingInput() {
        guard let engine = engine else { return }

        // Get current input state
        let movementVector = inputBridge.getCurrentMovementVector()
        let jumpPressed = inputBridge.isJumpPressed()
        let jumpHeld = inputBridge.isJumpHeld()
        let cameraYaw = inputBridge.cameraYaw.radians

        // Apply input to world state
        Task {
            await engine.updateWorldForTesting { @Sendable [movementVector, jumpPressed, jumpHeld, cameraYaw] world in
                // Cache parameters before iterating
                let acceleration = world.parameters.input.movementAcceleration
                let damping = world.parameters.input.velocityDamping

                // Find the locally controlled entity
                var controlledEntityID: EntityID?
                for entity in world.orderedEntities {
                    if entity.entityState.controllingPlayer != nil {
                        controlledEntityID = entity.id
                        break
                    }
                }

                if let entityID = controlledEntityID {
                    world.modifyEntity(withID: entityID) { mutableEntity in
                        var state = mutableEntity.entityState

                        // Check if entity has a character controller
                        if state.characterController != nil {
                            // Use character controller input system
                            // Convert world-space movement to 2D input (x = strafe, y = forward)
                            let inputX = movementVector.x  // strafe
                            let inputY = -movementVector.z // forward (negative Z is forward in world space)
                            state.characterController?.movementInput = SimVec2(x: inputX, y: inputY)
                            state.characterController?.cameraYaw = cameraYaw
                            state.characterController?.jumpPressed = jumpPressed
                            state.characterController?.jumpHeld = jumpHeld
                        } else if !movementVector.isZero {
                            // Use simple acceleration-based movement
                            let accel = movementVector.clampedMagnitude(maxLength: 1)
                                .multiplied(by: acceleration)
                            state.kinematics.linearAcceleration = accel
                            state.kinematics.damping = damping
                        }

                        mutableEntity.entityState = state
                    }
                }
            }
        }

        // Clear jump pressed state after submitting
        inputBridge.clearJumpPressed()

        // Submit action payloads through normal channel
        let payloads = inputBridge.generateCommandPayloads()
        if !payloads.isEmpty {
            Task {
                await engine.enqueueInputs(payloads)
            }
        }
    }

    /// Execute DSL tick callbacks for the given frame.
    private func executeTickCallbacks(for frame: RendererFrame) {
        let tick = frame.tick
        let deltaTime = 1.0 / Float(configuration.simulation.ticksPerSecond)

        // Execute entity-level tick callbacks
        for descriptor in compiledScene.entities {
            guard let sim = descriptor.modifiers.simulation,
                  let callbackID = sim.tickCallbackID else { continue }

            let context = EntityTickContext(
                entityID: descriptor.id,
                tick: tick,
                deltaTime: deltaTime
            )
            TickCallbackRegistry.shared.executeEntityCallbacks(context: context, callbackID: callbackID)
        }

        // Execute scene-level tick callback
        if let sceneCallbackID = compiledScene.sceneTickCallbackID {
            let snapshot = frame.interpolatedSnapshot ?? frame.snapshot

            // Create world query provider from snapshot
            let queryProvider = SnapshotWorldQueryProvider(snapshot: snapshot)

            let context = SceneTickContext(
                tick: tick,
                deltaTime: deltaTime,
                entityCount: compiledScene.entities.count,
                worldQuery: queryProvider
            )
            TickCallbackRegistry.shared.executeSceneCallback(context: context, callbackID: sceneCallbackID)
        }
    }
}

// MARK: - World Query Provider

/// Provides world query capabilities from a simulation snapshot.
struct SnapshotWorldQueryProvider: WorldQueryProvider {
    let snapshot: WorldSnapshot

    func entities(near position: SimVec3, radius: Float) -> [EntityQueryResult] {
        let radiusSquared = radius * radius
        return snapshot.entities.compactMap { entityState in
            guard let pos = extractPosition(from: entityState) else { return nil }
            let distanceSquared = (pos.x - position.x) * (pos.x - position.x) +
                                  (pos.y - position.y) * (pos.y - position.y) +
                                  (pos.z - position.z) * (pos.z - position.z)
            guard distanceSquared <= radiusSquared else { return nil }

            let velocity = extractVelocity(from: entityState) ?? .zero
            return EntityQueryResult(id: entityState.entity, position: pos, velocity: velocity)
        }
    }

    func entity(_ id: EntityID) -> EntityQueryResult? {
        guard let entityState = snapshot.entities.first(where: { $0.entity == id }),
              let pos = extractPosition(from: entityState) else {
            return nil
        }
        let velocity = extractVelocity(from: entityState) ?? .zero
        return EntityQueryResult(id: id, position: pos, velocity: velocity)
    }

    func raycast(from origin: SimVec3, direction: SimVec3, maxDistance: Float) -> RaycastHit? {
        // Simple raycast implementation - find closest entity along ray
        let normalizedDir = direction.normalized()
        var closestHit: RaycastHit?
        var closestDistance: Float = maxDistance

        for entityState in snapshot.entities {
            guard let pos = extractPosition(from: entityState) else { continue }

            // Simple sphere-ray intersection (approximate entities as spheres)
            let toEntity = pos.subtracting(origin)
            let projection = toEntity.dot(normalizedDir)

            guard projection > 0 && projection < closestDistance else { continue }

            let closestPoint = origin.adding(normalizedDir.multiplied(by: projection))
            let distance = closestPoint.subtracting(pos).length

            // Assume 0.5 radius for all entities (simplified)
            if distance < 0.5 && projection < closestDistance {
                closestDistance = projection
                closestHit = RaycastHit(
                    entityID: entityState.entity,
                    point: closestPoint,
                    normal: closestPoint.subtracting(pos).normalized(),
                    distance: projection
                )
            }
        }

        return closestHit
    }

    var allEntities: [EntityQueryResult] {
        snapshot.entities.compactMap { entityState in
            guard let pos = extractPosition(from: entityState) else { return nil }
            let velocity = extractVelocity(from: entityState) ?? .zero
            return EntityQueryResult(id: entityState.entity, position: pos, velocity: velocity)
        }
    }

    // MARK: - Component Extraction

    private func extractPosition(from entityState: WorldSnapshot.EntityState) -> SimVec3? {
        for component in entityState.components {
            if component.identifier.rawValue == "entity.transform" {
                let data = Data(component.payload.bytes)
                if let payload = try? JSONDecoder().decode(TransformPayload.self, from: data) {
                    return payload.transform.position
                }
            }
        }
        return nil
    }

    private func extractVelocity(from entityState: WorldSnapshot.EntityState) -> SimVec3? {
        for component in entityState.components {
            if component.identifier.rawValue == "entity.motion" {
                let data = Data(component.payload.bytes)
                if let payload = try? JSONDecoder().decode(MotionPayload.self, from: data) {
                    return payload.kinematics.linearVelocity
                }
            }
        }
        return nil
    }
}

// MARK: - Payload Types

private struct TransformPayload: Decodable {
    var transform: SimTransform
}

private struct MotionPayload: Decodable {
    var kinematics: KinematicsPayload
}

private struct KinematicsPayload: Decodable {
    var linearVelocity: SimVec3
}
