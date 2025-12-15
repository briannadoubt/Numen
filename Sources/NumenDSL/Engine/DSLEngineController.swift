import Foundation
import NumenCore
import NumenNetwork
import NumenRuntime
import NumenSimulation

/// Callback type for creating network transports.
/// The engine controller calls this when a server endpoint is configured.
///
/// Parameters:
/// - endpoint: The server endpoint to connect to
/// - role: Whether this transport is for commands, snapshots, or time sync
/// - engine: The NumenEngine to attach the transport to
public typealias TransportFactory = @Sendable (
    NetworkEndpoint,
    NetworkConfiguration.EndpointRole,
    NumenEngine
) async -> Void

/// Manages the NumenEngine lifecycle for a DSL scene.
/// This controller creates, configures, and runs the engine automatically.
@MainActor
public final class DSLEngineController: @unchecked Sendable {
    private let compiledScene: CompiledScene
    private let configuration: EngineConfiguration
    private var engine: NumenEngine?
    private var entityMap: [EntityID: EntityDescriptor] = [:]
    private let converter = EntityDescriptorConverter()
    private let transportFactory: TransportFactory?
    private let sessionHooks: NumenEngine.SessionHooks

    /// Cached decoder to avoid allocating new JSONDecoder every frame
    private let jsonDecoder = JSONDecoder()

    /// Input bridge for handling player input.
    public let inputBridge = InputBridge()

    /// Callbacks invoked on each renderer frame.
    public var onFrame: ((RendererFrame) -> Void)?

    /// Create a DSL engine controller.
    ///
    /// - Parameters:
    ///   - compiledScene: The compiled scene to run
    ///   - configuration: Engine configuration
    ///   - transportFactory: Optional callback to create network transports for multiplayer.
    ///                       If nil, no networking will be set up even if endpoints are configured.
    ///   - sessionHooks: Optional session hooks for player spawn/despawn callbacks
    public init(
        compiledScene: CompiledScene,
        configuration: EngineConfiguration,
        transportFactory: TransportFactory? = nil,
        sessionHooks: NumenEngine.SessionHooks = NumenEngine.SessionHooks()
    ) {
        self.compiledScene = compiledScene
        self.configuration = configuration
        self.transportFactory = transportFactory
        self.sessionHooks = sessionHooks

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
        let hooks = NumenEngine.Hooks(renderer: rendererCallbacks, sessions: sessionHooks)
        let newEngine = NumenEngine(config: configuration, hooks: hooks)

        engine = newEngine

        // Set up network transports if a factory is provided and endpoints are configured
        if let factory = transportFactory,
           let endpoint = configuration.networking.commandEndpoint {
            // For now, we use the same endpoint for all channels
            // A more sophisticated setup could use different endpoints per role
            await factory(endpoint, .commands, newEngine)
            await factory(endpoint, .snapshots, newEngine)
            await factory(endpoint, .timeSync, newEngine)
        }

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

        // Convert joint descriptors to constraints
        let jointConverter = JointDescriptorConverter()
        let constraintsToRegister = jointConverter.convertAll(from: compiledScene)

        // Register simulatable entities with the world AFTER start()
        // (start() resets the world state, so we must add entities after)
        await newEngine.updateWorldForTesting { @Sendable [constraintsToRegister] world in
            for entity in entitiesToRegister {
                world.upsert(entity: entity)
            }

            // Set up collision space bounds
            if let bounds = worldBounds {
                world.collisionSpace.worldBounds = bounds
            }

            // Register physics constraints (joints)
            world.addConstraints(constraintsToRegister)
        }

        // Execute onSpawn callbacks for all spawned entities
        executeSpawnCallbacks(for: entitiesToRegister)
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

    /// Access the underlying NumenEngine for advanced configuration.
    /// Use this to attach network transports for multiplayer.
    ///
    /// Example:
    /// ```swift
    /// if let engine = await engineController.getEngine() {
    ///     await engine.attachTransport(myTransport, role: .commands)
    /// }
    /// ```
    public func getEngine() async -> NumenEngine? {
        engine
    }

    /// Handle incoming renderer frames.
    private func handleFrame(_ frame: RendererFrame) {
        // Forward to external handler
        onFrame?(frame)

        // Submit any pending input to the engine
        submitPendingInput()

        // Update animation parameter bindings from entity state
        updateAnimationBindings(for: frame)

        // Execute tick callbacks
        executeTickCallbacks(for: frame)

        // Process simulation events (collisions, triggers, grounded/airborne)
        processSimulationEvents(for: frame)
    }

    /// Submit accumulated input to the engine.
    private func submitPendingInput() {
        guard let engine = engine else { return }

        // Get current input state
        // For CharacterControllers: use raw directional input (they handle camera rotation internally)
        // For simple entities: use world-space movement vector (already rotated by camera if enabled)
        let rawInput = inputBridge.getRawDirectionalInput()
        let movementVector = inputBridge.getCurrentMovementVector()
        let jumpPressed = inputBridge.isJumpPressed()
        let jumpHeld = inputBridge.isJumpHeld()
        let cameraYaw = inputBridge.cameraYaw.radians

        // Apply input to world state
        Task {
            await engine.updateWorldForTesting { @Sendable [rawInput, movementVector, jumpPressed, jumpHeld, cameraYaw] world in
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
                            // Pass raw directional input - CharacterController handles camera rotation
                            // rawInput: x = strafe (A/D), y = forward (W/S)
                            state.characterController?.movementInput = rawInput
                            state.characterController?.cameraYaw = cameraYaw
                            state.characterController?.jumpPressed = jumpPressed
                            state.characterController?.jumpHeld = jumpHeld
                        } else if !movementVector.isZero {
                            // Use simple acceleration-based movement (world-space, already rotated)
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

    /// Update animation parameter bindings from entity state.
    /// Evaluates all bound parameters and updates the animation system.
    private func updateAnimationBindings(for frame: RendererFrame) {
        guard let engine = engine else { return }

        let snapshot = frame.interpolatedSnapshot ?? frame.snapshot

        // Collect all entities with animation bindings
        var bindingUpdates: [(EntityID, String, Float)] = []

        for descriptor in compiledScene.entities {
            guard let animation = descriptor.modifiers.animation,
                  let bindings = animation.parameterBindings,
                  !bindings.isEmpty else { continue }

            // Find entity in snapshot
            guard let entityState = snapshot.entities.first(where: { $0.entity == descriptor.id }) else { continue }

            // Extract required data from snapshot
            let kinematics = extractKinematics(from: entityState)
            let characterController = extractCharacterController(from: entityState)
            let attributes = extractAttributes(from: entityState)

            // Evaluate each binding
            for binding in bindings {
                guard case .bound(let source, let scale, let offset) = binding.value else { continue }

                let rawValue = evaluateBindingSource(
                    source,
                    kinematics: kinematics,
                    characterController: characterController,
                    attributes: attributes
                )
                let finalValue = rawValue * scale + offset

                bindingUpdates.append((descriptor.id, binding.name, finalValue))
            }
        }

        // Apply updates to the world state
        if !bindingUpdates.isEmpty {
            let updates = bindingUpdates
            Task {
                await engine.updateWorldForTesting { @Sendable world in
                    // Group updates by entity
                    var entityUpdates: [EntityID: [(String, Float)]] = [:]
                    for (entityID, paramName, value) in updates {
                        entityUpdates[entityID, default: []].append((paramName, value))
                    }

                    // Apply updates per entity
                    for (entityID, paramUpdates) in entityUpdates {
                        // Get existing animation system
                        if var animSystem: LayeredAnimationSystem = world.component(of: LayeredAnimationSystem.self, for: entityID) {
                            for (paramName, value) in paramUpdates {
                                animSystem.setFloat(paramName, value)
                            }
                            world.upsertComponent(animSystem, for: entityID)
                        }
                    }
                }
            }
        }
    }

    /// Evaluate a binding source against entity state.
    private func evaluateBindingSource(
        _ source: AnimationParameterBindingSource,
        kinematics: ExtractedKinematics?,
        characterController: ExtractedCharacterController?,
        attributes: [String: Float]
    ) -> Float {
        switch source {
        case .velocityMagnitude:
            guard let k = kinematics else { return 0 }
            return k.linearVelocity.length

        case .velocityX:
            return kinematics?.linearVelocity.x ?? 0

        case .velocityY:
            return kinematics?.linearVelocity.y ?? 0

        case .velocityZ:
            return kinematics?.linearVelocity.z ?? 0

        case .velocityHorizontalMagnitude:
            guard let k = kinematics else { return 0 }
            let vx = k.linearVelocity.x
            let vz = k.linearVelocity.z
            return Float(Double(vx * vx + vz * vz).squareRoot())

        case .inputX:
            return characterController?.movementInput.x ?? 0

        case .inputY:
            return characterController?.movementInput.y ?? 0

        case .inputMagnitude:
            guard let cc = characterController else { return 0 }
            let ix = cc.movementInput.x
            let iy = cc.movementInput.y
            return Float(Double(ix * ix + iy * iy).squareRoot())

        case .isGrounded:
            return (kinematics?.isGrounded ?? false) ? 1.0 : 0.0

        case .attribute(let name):
            return attributes[name] ?? 0
        }
    }

    // MARK: - Snapshot Data Extraction for Bindings

    private struct ExtractedKinematics {
        var linearVelocity: SimVec3
        var isGrounded: Bool
    }

    private struct ExtractedCharacterController {
        var movementInput: SimVec2
    }

    private func extractKinematics(from entityState: WorldSnapshot.EntityState) -> ExtractedKinematics? {
        for component in entityState.components {
            if component.identifier.rawValue == "entity.motion" {
                let data = Data(component.payload.bytes)
                if let payload = try? jsonDecoder.decode(FullKinematicsPayload.self, from: data) {
                    return ExtractedKinematics(
                        linearVelocity: payload.kinematics.linearVelocity,
                        isGrounded: payload.kinematics.isGrounded
                    )
                }
            }
        }
        return nil
    }

    private func extractCharacterController(from entityState: WorldSnapshot.EntityState) -> ExtractedCharacterController? {
        for component in entityState.components {
            if component.identifier.rawValue == "entity.characterController" {
                let data = Data(component.payload.bytes)
                if let payload = try? jsonDecoder.decode(CharacterControllerPayload.self, from: data) {
                    return ExtractedCharacterController(
                        movementInput: payload.characterController.movementInput
                    )
                }
            }
        }
        return nil
    }

    private func extractAttributes(from entityState: WorldSnapshot.EntityState) -> [String: Float] {
        for component in entityState.components {
            if component.identifier.rawValue == "entity.attributes" {
                let data = Data(component.payload.bytes)
                if let payload = try? jsonDecoder.decode(AttributesPayload.self, from: data) {
                    var result: [String: Float] = [:]
                    for entry in payload.attributes.entries {
                        result[entry.key.rawValue] = entry.value.current
                    }
                    return result
                }
            }
        }
        return [:]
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

    /// Process simulation events and invoke registered callbacks.
    private func processSimulationEvents(for frame: RendererFrame) {
        guard !frame.events.isEmpty else { return }

        let snapshot = frame.interpolatedSnapshot ?? frame.snapshot
        let tick = frame.tick

        for event in frame.events {
            switch event.kind {
            case .collision(let collision):
                processCollisionEvent(collision, tick: tick, snapshot: snapshot)

            case .grounded(let grounded):
                processGroundedEvent(grounded, tick: tick, snapshot: snapshot)

            case .airborne(let airborne):
                processAirborneEvent(airborne, tick: tick, snapshot: snapshot)

            case .playerCommand, .marker:
                // These are not lifecycle events, skip
                break
            }
        }
    }

    private func processCollisionEvent(
        _ collision: WorldState.CollisionEvent,
        tick: Tick,
        snapshot: WorldSnapshot
    ) {
        // Find entity positions from snapshot
        let posA = positionFromSnapshot(snapshot, entityID: collision.entityA) ?? .zero
        let posB = positionFromSnapshot(snapshot, entityID: collision.entityB) ?? .zero

        // Get tags for entities
        let tagA = EntityTagRegistry.shared.tag(for: collision.entityA)
        let tagB = EntityTagRegistry.shared.tag(for: collision.entityB)

        // Find descriptors for both entities
        let descriptorA = entityMap[collision.entityA]
        let descriptorB = entityMap[collision.entityB]

        // Create attribute query provider for callbacks
        let attributeQuery = SnapshotAttributeQueryProvider(snapshot: snapshot, engine: engine)

        // Process for entity A
        if let descA = descriptorA, let lifecycle = descA.modifiers.lifecycle {
            let contextA = EntityLifecycleContext(
                entityID: collision.entityA,
                tick: tick,
                position: posA,
                attributeQuery: attributeQuery
            )

            if collision.isTrigger {
                // Trigger event
                let triggerEventType: TriggerEventType
                switch collision.phase {
                case .enter: triggerEventType = .enter
                case .exit: triggerEventType = .exit
                case .stay: triggerEventType = .stay
                }

                let triggerInfo = TriggerInfo(
                    eventType: triggerEventType,
                    otherEntityID: collision.entityB,
                    otherTag: tagB
                )

                if triggerEventType == .enter, let callbackID = lifecycle.onTriggerEnterCallbackID {
                    LifecycleCallbackRegistry.shared.executeTriggerCallback(
                        id: callbackID,
                        context: contextA,
                        trigger: triggerInfo
                    )
                } else if triggerEventType == .exit, let callbackID = lifecycle.onTriggerExitCallbackID {
                    LifecycleCallbackRegistry.shared.executeTriggerCallback(
                        id: callbackID,
                        context: contextA,
                        trigger: triggerInfo
                    )
                }
            } else if let callbackID = lifecycle.onCollisionCallbackID {
                // Regular collision
                let collisionInfo = CollisionInfo(
                    otherEntityID: collision.entityB,
                    contactPoint: collision.contactPoint,
                    normal: collision.contactNormal,
                    penetrationDepth: 0, // Not tracked in simulation events
                    otherTag: tagB
                )
                LifecycleCallbackRegistry.shared.executeCollisionCallback(
                    id: callbackID,
                    context: contextA,
                    collision: collisionInfo
                )
            }
        }

        // Process for entity B (symmetric)
        if let descB = descriptorB, let lifecycle = descB.modifiers.lifecycle {
            let contextB = EntityLifecycleContext(
                entityID: collision.entityB,
                tick: tick,
                position: posB,
                attributeQuery: attributeQuery
            )

            if collision.isTrigger {
                let triggerEventType: TriggerEventType
                switch collision.phase {
                case .enter: triggerEventType = .enter
                case .exit: triggerEventType = .exit
                case .stay: triggerEventType = .stay
                }

                let triggerInfo = TriggerInfo(
                    eventType: triggerEventType,
                    otherEntityID: collision.entityA,
                    otherTag: tagA
                )

                if triggerEventType == .enter, let callbackID = lifecycle.onTriggerEnterCallbackID {
                    LifecycleCallbackRegistry.shared.executeTriggerCallback(
                        id: callbackID,
                        context: contextB,
                        trigger: triggerInfo
                    )
                } else if triggerEventType == .exit, let callbackID = lifecycle.onTriggerExitCallbackID {
                    LifecycleCallbackRegistry.shared.executeTriggerCallback(
                        id: callbackID,
                        context: contextB,
                        trigger: triggerInfo
                    )
                }
            } else if let callbackID = lifecycle.onCollisionCallbackID {
                let collisionInfo = CollisionInfo(
                    otherEntityID: collision.entityA,
                    contactPoint: collision.contactPoint,
                    normal: collision.contactNormal.multiplied(by: -1), // Flip normal for B
                    penetrationDepth: 0,
                    otherTag: tagA
                )
                LifecycleCallbackRegistry.shared.executeCollisionCallback(
                    id: callbackID,
                    context: contextB,
                    collision: collisionInfo
                )
            }
        }
    }

    private func processGroundedEvent(
        _ grounded: WorldState.GroundedEvent,
        tick: Tick,
        snapshot: WorldSnapshot
    ) {
        guard let descriptor = entityMap[grounded.entity],
              let lifecycle = descriptor.modifiers.lifecycle,
              let callbackID = lifecycle.onGroundedCallbackID else { return }

        let position = positionFromSnapshot(snapshot, entityID: grounded.entity) ?? .zero
        let attributeQuery = SnapshotAttributeQueryProvider(snapshot: snapshot, engine: engine)
        let context = EntityLifecycleContext(
            entityID: grounded.entity,
            tick: tick,
            position: position,
            attributeQuery: attributeQuery
        )

        let groundTag = grounded.groundEntityID.flatMap { EntityTagRegistry.shared.tag(for: $0) }
        let groundedInfo = GroundedInfo(
            groundNormal: grounded.groundNormal,
            groundEntityID: grounded.groundEntityID,
            groundTag: groundTag,
            impactVelocity: grounded.impactVelocity
        )

        LifecycleCallbackRegistry.shared.executeGroundedCallback(
            id: callbackID,
            context: context,
            grounded: groundedInfo
        )
    }

    private func processAirborneEvent(
        _ airborne: WorldState.AirborneEvent,
        tick: Tick,
        snapshot: WorldSnapshot
    ) {
        guard let descriptor = entityMap[airborne.entity],
              let lifecycle = descriptor.modifiers.lifecycle,
              let callbackID = lifecycle.onAirborneCallbackID else { return }

        let position = positionFromSnapshot(snapshot, entityID: airborne.entity) ?? .zero
        let attributeQuery = SnapshotAttributeQueryProvider(snapshot: snapshot, engine: engine)
        let context = EntityLifecycleContext(
            entityID: airborne.entity,
            tick: tick,
            position: position,
            attributeQuery: attributeQuery
        )

        let lastGroundTag = airborne.lastGroundEntityID.flatMap { EntityTagRegistry.shared.tag(for: $0) }
        let airborneInfo = AirborneInfo(
            lastGroundNormal: airborne.lastGroundNormal,
            lastGroundEntityID: airborne.lastGroundEntityID,
            lastGroundTag: lastGroundTag
        )

        LifecycleCallbackRegistry.shared.executeAirborneCallback(
            id: callbackID,
            context: context,
            airborne: airborneInfo
        )
    }

    private func positionFromSnapshot(_ snapshot: WorldSnapshot, entityID: EntityID) -> SimVec3? {
        for entityState in snapshot.entities {
            if entityState.entity == entityID {
                for component in entityState.components {
                    if component.identifier.rawValue == "entity.transform" {
                        let data = Data(component.payload.bytes)
                        if let payload = try? jsonDecoder.decode(TransformPayload.self, from: data) {
                            return payload.transform.position
                        }
                    }
                }
            }
        }
        return nil
    }

    // MARK: - Spawn/Despawn Callbacks

    /// Execute onSpawn callbacks for entities that have been registered.
    private func executeSpawnCallbacks(for entities: [WorldState.Entity]) {
        for entity in entities {
            guard let descriptor = entityMap[entity.id],
                  let lifecycle = descriptor.modifiers.lifecycle,
                  let callbackID = lifecycle.onSpawnCallbackID else { continue }

            let context = EntityLifecycleContext(
                entityID: entity.id,
                tick: Tick(rawValue: 0),
                position: entity.entityState.transform.position,
                attributeQuery: nil
            )

            LifecycleCallbackRegistry.shared.executeEntityCallback(id: callbackID, context: context)
        }
    }

    /// Execute onDespawn callbacks and cleanup for an entity being removed.
    private func executeDespawnCallback(for entityID: EntityID, position: SimVec3, tick: Tick) {
        guard let descriptor = entityMap[entityID],
              let lifecycle = descriptor.modifiers.lifecycle,
              let callbackID = lifecycle.onDespawnCallbackID else { return }

        let context = EntityLifecycleContext(
            entityID: entityID,
            tick: tick,
            position: position,
            attributeQuery: nil
        )

        LifecycleCallbackRegistry.shared.executeEntityCallback(id: callbackID, context: context)
    }
}

// MARK: - World Query Provider

/// Provides world query capabilities from a simulation snapshot.
struct SnapshotWorldQueryProvider: WorldQueryProvider {
    let snapshot: WorldSnapshot
    private let jsonDecoder = JSONDecoder()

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
                if let payload = try? jsonDecoder.decode(TransformPayload.self, from: data) {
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
                if let payload = try? jsonDecoder.decode(MotionPayload.self, from: data) {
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

private struct FullKinematicsPayload: Decodable {
    var kinematics: FullKinematicsData
}

private struct FullKinematicsData: Decodable {
    var linearVelocity: SimVec3
    var isGrounded: Bool
}

private struct CharacterControllerPayload: Decodable {
    var characterController: CharacterControllerData
}

private struct CharacterControllerData: Decodable {
    var movementInput: SimVec2
}

private struct AttributesPayload: Decodable {
    var attributes: DecodedAttributes
}

private struct DecodedAttributes: Decodable {
    var entries: [DecodedAttributeEntry]
}

private struct DecodedAttributeEntry: Decodable {
    var key: DecodedAttributeKey
    var value: DecodedAttributeValue
}

private struct DecodedAttributeKey: Decodable {
    var rawValue: String
}

private struct DecodedAttributeValue: Decodable {
    var current: Float
    var minimum: Float
    var maximum: Float
    var regenPerSecond: Float
}

// MARK: - Attribute Query Provider Implementation

/// Provides attribute query capabilities from a simulation snapshot.
/// Also queues attribute change requests for the next tick.
final class SnapshotAttributeQueryProvider: AttributeQueryProvider, @unchecked Sendable {
    private let snapshot: WorldSnapshot
    private let engine: NumenEngine?
    private let lock = NSLock()
    private var pendingChanges: [(EntityID, AttributeKey, Float)] = []
    private let jsonDecoder = JSONDecoder()

    init(snapshot: WorldSnapshot, engine: NumenEngine?) {
        self.snapshot = snapshot
        self.engine = engine
    }

    func attribute(_ key: AttributeKey, for entityID: EntityID) -> Float? {
        attributeValue(key, for: entityID)?.current
    }

    func attributeValue(_ key: AttributeKey, for entityID: EntityID) -> AttributeValueSnapshot? {
        guard let entityState = snapshot.entities.first(where: { $0.entity == entityID }) else {
            return nil
        }

        for component in entityState.components {
            if component.identifier.rawValue == "entity.attributes" {
                let data = Data(component.payload.bytes)
                guard let payload = try? jsonDecoder.decode(AttributesPayload.self, from: data) else {
                    continue
                }

                for entry in payload.attributes.entries {
                    if entry.key.rawValue == key.rawValue {
                        return AttributeValueSnapshot(
                            current: entry.value.current,
                            minimum: entry.value.minimum,
                            maximum: entry.value.maximum,
                            regenPerSecond: entry.value.regenPerSecond
                        )
                    }
                }
            }
        }
        return nil
    }

    func requestAttributeChange(entityID: EntityID, key: AttributeKey, value: Float) {
        lock.lock()
        pendingChanges.append((entityID, key, value))
        lock.unlock()

        // Apply the change asynchronously
        guard let engine = engine else { return }

        Task {
            await engine.updateWorldForTesting { [key, value] world in
                world.modifyEntity(withID: entityID) { mutableEntity in
                    var state = mutableEntity.entityState
                    // Find or create the attribute and update it
                    let simKey = EntityState.AttributeKey(rawValue: key.rawValue)
                    if let existing = state.attributes.value(for: simKey) {
                        // Clamp to existing bounds
                        let clamped = SimMath.clamp(value, min: existing.minimum, max: existing.maximum)
                        state.attributes.upsertValue(
                            EntityState.AttributeValue(
                                current: clamped,
                                minimum: existing.minimum,
                                maximum: existing.maximum,
                                regenPerSecond: existing.regenPerSecond
                            ),
                            for: simKey
                        )
                    } else {
                        // Create new attribute with default bounds
                        state.attributes.upsertValue(
                            EntityState.AttributeValue(current: value, minimum: 0, maximum: 100),
                            for: simKey
                        )
                    }
                    mutableEntity.entityState = state
                }
            }
        }
    }
}
