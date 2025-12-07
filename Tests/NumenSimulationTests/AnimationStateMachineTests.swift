import Foundation
import Testing
@testable import NumenCore
@testable import NumenSimulation

// MARK: - State Machine Entry State Tests

@Test func stateMachineStartsInEntryState() async throws {
    var definition = AnimationStateMachineDefinition()
    definition.addState(AnimationState("idle", clip: "Idle"))
    definition.addState(AnimationState("walk", clip: "Walk"))

    let stateMachine = AnimationStateMachine(definition: definition)

    #expect(stateMachine.currentState?.rawValue == "idle")
}

@Test func stateMachineStartsInEntryStateDeterminism() async throws {
    var definition = AnimationStateMachineDefinition()
    definition.addState(AnimationState("idle", clip: "Idle"))
    definition.addState(AnimationState("walk", clip: "Walk"))

    let stateMachine1 = AnimationStateMachine(definition: definition)
    let stateMachine2 = AnimationStateMachine(definition: definition)

    #expect(stateMachine1.currentState == stateMachine2.currentState)
}

// MARK: - Transition Condition Tests

@Test func transitionFiresOnFloatCondition() async throws {
    let registry = AnimationClipRegistry()
    registry.register(AnimationClip(id: "Idle", name: "Idle", duration: 1.0))
    registry.register(AnimationClip(id: "Walk", name: "Walk", duration: 1.0))

    var definition = AnimationStateMachineDefinition()
    definition.addState(AnimationState("idle", clip: "Idle"))
    definition.addState(AnimationState("walk", clip: "Walk"))
    definition.addTransition(AnimationTransition(
        from: AnimationStateID(rawValue: "idle"),
        to: AnimationStateID(rawValue: "walk"),
        condition: CompoundCondition(.floatParam(name: "speed", op: .greaterThan, value: 0.1)),
        blendDuration: 0
    ))

    var stateMachine = AnimationStateMachine(definition: definition)
    #expect(stateMachine.currentState?.rawValue == "idle")

    // Set speed below threshold - should not transition
    stateMachine.setFloat("speed", 0.05)
    stateMachine.update(deltaTime: 0.016, clipRegistry: registry)
    #expect(stateMachine.currentState?.rawValue == "idle")

    // Set speed above threshold - should transition
    stateMachine.setFloat("speed", 0.5)
    stateMachine.update(deltaTime: 0.016, clipRegistry: registry)
    #expect(stateMachine.currentState?.rawValue == "walk")
}

@Test func transitionFiresOnBoolCondition() async throws {
    let registry = AnimationClipRegistry()
    registry.register(AnimationClip(id: "Grounded", name: "Grounded", duration: 1.0))
    registry.register(AnimationClip(id: "Airborne", name: "Airborne", duration: 1.0))

    var definition = AnimationStateMachineDefinition()
    definition.addState(AnimationState("grounded", clip: "Grounded"))
    definition.addState(AnimationState("airborne", clip: "Airborne"))
    definition.addTransition(AnimationTransition(
        from: AnimationStateID(rawValue: "grounded"),
        to: AnimationStateID(rawValue: "airborne"),
        condition: CompoundCondition(.boolParam(name: "isGrounded", value: false)),
        blendDuration: 0
    ))

    var stateMachine = AnimationStateMachine(definition: definition)
    stateMachine.setBool("isGrounded", true)
    stateMachine.update(deltaTime: 0.016, clipRegistry: registry)
    #expect(stateMachine.currentState?.rawValue == "grounded")

    stateMachine.setBool("isGrounded", false)
    stateMachine.update(deltaTime: 0.016, clipRegistry: registry)
    #expect(stateMachine.currentState?.rawValue == "airborne")
}

@Test func transitionFiresOnTrigger() async throws {
    let registry = AnimationClipRegistry()
    registry.register(AnimationClip(id: "Idle", name: "Idle", duration: 1.0))
    registry.register(AnimationClip(id: "Jump", name: "Jump", duration: 0.5, defaultLoopMode: .once))

    var definition = AnimationStateMachineDefinition()
    definition.addState(AnimationState("idle", clip: "Idle"))
    definition.addState(AnimationState("jump", clip: "Jump", loops: false))
    definition.addTransition(AnimationTransition(
        from: AnimationStateID(rawValue: "idle"),
        to: AnimationStateID(rawValue: "jump"),
        condition: CompoundCondition(.trigger(name: "jump")),
        blendDuration: 0
    ))

    var stateMachine = AnimationStateMachine(definition: definition)
    #expect(stateMachine.currentState?.rawValue == "idle")

    // Fire trigger
    stateMachine.setTrigger("jump")
    stateMachine.update(deltaTime: 0.016, clipRegistry: registry)
    #expect(stateMachine.currentState?.rawValue == "jump")
}

@Test func triggerResetsAfterConsumption() async throws {
    let registry = AnimationClipRegistry()
    registry.register(AnimationClip(id: "Idle", name: "Idle", duration: 1.0))
    registry.register(AnimationClip(id: "Jump", name: "Jump", duration: 0.5, defaultLoopMode: .once))
    registry.register(AnimationClip(id: "DoubleJump", name: "DoubleJump", duration: 0.5, defaultLoopMode: .once))

    var definition = AnimationStateMachineDefinition()
    definition.addState(AnimationState("idle", clip: "Idle"))
    definition.addState(AnimationState("jump", clip: "Jump", loops: false))
    definition.addState(AnimationState("doubleJump", clip: "DoubleJump", loops: false))
    definition.addTransition(AnimationTransition(
        from: AnimationStateID(rawValue: "idle"),
        to: AnimationStateID(rawValue: "jump"),
        condition: CompoundCondition(.trigger(name: "jump")),
        blendDuration: 0
    ))
    definition.addTransition(AnimationTransition(
        from: AnimationStateID(rawValue: "jump"),
        to: AnimationStateID(rawValue: "doubleJump"),
        condition: CompoundCondition(.trigger(name: "jump")),
        blendDuration: 0
    ))

    var stateMachine = AnimationStateMachine(definition: definition)

    // Fire trigger once
    stateMachine.setTrigger("jump")
    #expect(stateMachine.parameters.isTriggerSet("jump"))

    stateMachine.update(deltaTime: 0.016, clipRegistry: registry)
    #expect(stateMachine.currentState?.rawValue == "jump")

    // Trigger should be consumed
    #expect(!stateMachine.parameters.isTriggerSet("jump"))

    // Without setting trigger again, should stay in jump
    stateMachine.update(deltaTime: 0.016, clipRegistry: registry)
    #expect(stateMachine.currentState?.rawValue == "jump")

    // Setting trigger again should transition to doubleJump
    stateMachine.setTrigger("jump")
    stateMachine.update(deltaTime: 0.016, clipRegistry: registry)
    #expect(stateMachine.currentState?.rawValue == "doubleJump")
}

@Test func transitionFiresOnExitTime() async throws {
    let registry = AnimationClipRegistry()
    registry.register(AnimationClip(id: "Attack", name: "Attack", duration: 1.0, defaultLoopMode: .once))
    registry.register(AnimationClip(id: "Idle", name: "Idle", duration: 1.0))

    var definition = AnimationStateMachineDefinition()
    definition.addState(AnimationState("attack", clip: "Attack", loops: false))
    definition.addState(AnimationState("idle", clip: "Idle"))
    definition.entryState = AnimationStateID(rawValue: "attack")
    definition.addTransition(AnimationTransition(
        from: AnimationStateID(rawValue: "attack"),
        to: AnimationStateID(rawValue: "idle"),
        condition: CompoundCondition(.exitTime(normalizedTime: 0.9)),
        blendDuration: 0
    ))

    var stateMachine = AnimationStateMachine(definition: definition)
    #expect(stateMachine.currentState?.rawValue == "attack")

    // Advance to 0.5 - should stay in attack
    stateMachine.update(deltaTime: 0.5, clipRegistry: registry)
    #expect(stateMachine.currentState?.rawValue == "attack")

    // Advance to 0.95 - should transition to idle
    stateMachine.update(deltaTime: 0.45, clipRegistry: registry)
    #expect(stateMachine.currentState?.rawValue == "idle")
}

// MARK: - Condition Combinator Tests

@Test func andConditionsRequireAll() async throws {
    let registry = AnimationClipRegistry()
    registry.register(AnimationClip(id: "Idle", name: "Idle", duration: 1.0))
    registry.register(AnimationClip(id: "Sprint", name: "Sprint", duration: 1.0))

    var definition = AnimationStateMachineDefinition()
    definition.addState(AnimationState("idle", clip: "Idle"))
    definition.addState(AnimationState("sprint", clip: "Sprint"))
    definition.addTransition(AnimationTransition(
        from: AnimationStateID(rawValue: "idle"),
        to: AnimationStateID(rawValue: "sprint"),
        condition: CompoundCondition(
            conditions: [
                .floatParam(name: "speed", op: .greaterThan, value: 5.0),
                .boolParam(name: "isGrounded", value: true)
            ],
            logic: .and
        ),
        blendDuration: 0
    ))

    var stateMachine = AnimationStateMachine(definition: definition)

    // Only speed condition met
    stateMachine.setFloat("speed", 10.0)
    stateMachine.setBool("isGrounded", false)
    stateMachine.update(deltaTime: 0.016, clipRegistry: registry)
    #expect(stateMachine.currentState?.rawValue == "idle")

    // Only grounded condition met
    stateMachine.setFloat("speed", 1.0)
    stateMachine.setBool("isGrounded", true)
    stateMachine.update(deltaTime: 0.016, clipRegistry: registry)
    #expect(stateMachine.currentState?.rawValue == "idle")

    // Both conditions met
    stateMachine.setFloat("speed", 10.0)
    stateMachine.setBool("isGrounded", true)
    stateMachine.update(deltaTime: 0.016, clipRegistry: registry)
    #expect(stateMachine.currentState?.rawValue == "sprint")
}

@Test func orConditionsRequireAny() async throws {
    let registry = AnimationClipRegistry()
    registry.register(AnimationClip(id: "Idle", name: "Idle", duration: 1.0))
    registry.register(AnimationClip(id: "HitReact", name: "HitReact", duration: 0.5))

    var definition = AnimationStateMachineDefinition()
    definition.addState(AnimationState("idle", clip: "Idle"))
    definition.addState(AnimationState("hitReact", clip: "HitReact"))
    definition.addTransition(AnimationTransition(
        from: AnimationStateID(rawValue: "idle"),
        to: AnimationStateID(rawValue: "hitReact"),
        condition: CompoundCondition(
            conditions: [
                .trigger(name: "hitFront"),
                .trigger(name: "hitBack")
            ],
            logic: .or
        ),
        blendDuration: 0
    ))

    var stateMachine = AnimationStateMachine(definition: definition)

    // No triggers - stay in idle
    stateMachine.update(deltaTime: 0.016, clipRegistry: registry)
    #expect(stateMachine.currentState?.rawValue == "idle")

    // Front hit trigger fires
    stateMachine.setTrigger("hitFront")
    stateMachine.update(deltaTime: 0.016, clipRegistry: registry)
    #expect(stateMachine.currentState?.rawValue == "hitReact")
}

// MARK: - Blend Time Tests

@Test func blendTimeMatchesConfiguration() async throws {
    let registry = AnimationClipRegistry()
    registry.register(AnimationClip(id: "Idle", name: "Idle", duration: 1.0))
    registry.register(AnimationClip(id: "Walk", name: "Walk", duration: 1.0))

    var definition = AnimationStateMachineDefinition()
    definition.addState(AnimationState("idle", clip: "Idle"))
    definition.addState(AnimationState("walk", clip: "Walk"))
    definition.addTransition(AnimationTransition(
        from: AnimationStateID(rawValue: "idle"),
        to: AnimationStateID(rawValue: "walk"),
        condition: CompoundCondition(.floatParam(name: "speed", op: .greaterThan, value: 0.1)),
        blendDuration: 0.3
    ))

    var stateMachine = AnimationStateMachine(definition: definition)
    stateMachine.setFloat("speed", 1.0)
    stateMachine.update(deltaTime: 0.016, clipRegistry: registry)

    #expect(stateMachine.isTransitioning)
    #expect(stateMachine.blendState?.blendDuration == 0.3)
}

@Test func blendWeightInterpolatesCorrectly() async throws {
    let registry = AnimationClipRegistry()
    registry.register(AnimationClip(id: "Idle", name: "Idle", duration: 1.0))
    registry.register(AnimationClip(id: "Walk", name: "Walk", duration: 1.0))

    var definition = AnimationStateMachineDefinition()
    definition.addState(AnimationState("idle", clip: "Idle"))
    definition.addState(AnimationState("walk", clip: "Walk"))
    definition.addTransition(AnimationTransition(
        from: AnimationStateID(rawValue: "idle"),
        to: AnimationStateID(rawValue: "walk"),
        condition: CompoundCondition(.floatParam(name: "speed", op: .greaterThan, value: 0.1)),
        blendDuration: 1.0,
        blendCurve: .linear
    ))

    var stateMachine = AnimationStateMachine(definition: definition)
    stateMachine.setFloat("speed", 1.0)
    stateMachine.update(deltaTime: 0.016, clipRegistry: registry)

    // After starting transition
    #expect(stateMachine.blendState != nil)

    // Advance halfway through blend
    stateMachine.update(deltaTime: 0.5, clipRegistry: registry)
    #expect(abs((stateMachine.blendState?.blendWeight ?? 0) - 0.5) < 0.02)

    // Advance to end of blend
    stateMachine.update(deltaTime: 0.5, clipRegistry: registry)
    #expect(!stateMachine.isTransitioning)
}

// MARK: - Any-State Transition Tests

@Test func anyStateTransitionsWorkFromAllStates() async throws {
    let registry = AnimationClipRegistry()
    registry.register(AnimationClip(id: "Idle", name: "Idle", duration: 1.0))
    registry.register(AnimationClip(id: "Walk", name: "Walk", duration: 1.0))
    registry.register(AnimationClip(id: "Death", name: "Death", duration: 2.0))

    var definition = AnimationStateMachineDefinition()
    definition.addState(AnimationState("idle", clip: "Idle"))
    definition.addState(AnimationState("walk", clip: "Walk"))
    definition.addState(AnimationState("death", clip: "Death", loops: false))

    // Normal transition
    definition.addTransition(AnimationTransition(
        from: AnimationStateID(rawValue: "idle"),
        to: AnimationStateID(rawValue: "walk"),
        condition: CompoundCondition(.floatParam(name: "speed", op: .greaterThan, value: 0.1)),
        blendDuration: 0
    ))

    // Any-state transition for death
    definition.addTransition(AnimationTransition(
        from: nil,  // any state
        to: AnimationStateID(rawValue: "death"),
        condition: CompoundCondition(.trigger(name: "die")),
        blendDuration: 0,
        priority: 10
    ))

    var stateMachine = AnimationStateMachine(definition: definition)

    // Can die from idle
    stateMachine.setTrigger("die")
    stateMachine.update(deltaTime: 0.016, clipRegistry: registry)
    #expect(stateMachine.currentState?.rawValue == "death")

    // Reset to walk state
    stateMachine.forceState(AnimationStateID(rawValue: "walk"))
    #expect(stateMachine.currentState?.rawValue == "walk")

    // Can die from walk too
    stateMachine.setTrigger("die")
    stateMachine.update(deltaTime: 0.016, clipRegistry: registry)
    #expect(stateMachine.currentState?.rawValue == "death")
}

@Test func anyStateTransitionsRespectPriority() async throws {
    let registry = AnimationClipRegistry()
    registry.register(AnimationClip(id: "Idle", name: "Idle", duration: 1.0))
    registry.register(AnimationClip(id: "Death", name: "Death", duration: 2.0))
    registry.register(AnimationClip(id: "Victory", name: "Victory", duration: 2.0))

    var definition = AnimationStateMachineDefinition()
    definition.addState(AnimationState("idle", clip: "Idle"))
    definition.addState(AnimationState("death", clip: "Death", loops: false))
    definition.addState(AnimationState("victory", clip: "Victory", loops: false))

    // Lower priority any-state
    definition.addTransition(AnimationTransition(
        from: nil,
        to: AnimationStateID(rawValue: "victory"),
        condition: CompoundCondition(.trigger(name: "complete")),
        blendDuration: 0,
        priority: 5
    ))

    // Higher priority any-state
    definition.addTransition(AnimationTransition(
        from: nil,
        to: AnimationStateID(rawValue: "death"),
        condition: CompoundCondition(.trigger(name: "die")),
        blendDuration: 0,
        priority: 10
    ))

    var stateMachine = AnimationStateMachine(definition: definition)

    // When both triggers fire, death should win (higher priority)
    stateMachine.setTrigger("complete")
    stateMachine.setTrigger("die")
    stateMachine.update(deltaTime: 0.016, clipRegistry: registry)
    #expect(stateMachine.currentState?.rawValue == "death")
}

// MARK: - Blend Curve Tests

@Test func blendCurveEaseInOut() async throws {
    let curve = BlendCurve.easeInOut

    // At t=0, result should be 0
    #expect(abs(curve.evaluate(0) - 0) < 0.001)

    // At t=0.5, result should be 0.5 (symmetric curve)
    #expect(abs(curve.evaluate(0.5) - 0.5) < 0.001)

    // At t=1, result should be 1
    #expect(abs(curve.evaluate(1) - 1) < 0.001)

    // Early values should be slower (ease-in)
    #expect(curve.evaluate(0.25) < 0.25)

    // Late values should be slower (ease-out)
    #expect(curve.evaluate(0.75) > 0.75)
}

// MARK: - Determinism Tests

@Test func stateMachineUpdateIsDeterministic() async throws {
    let registry = AnimationClipRegistry()
    registry.register(AnimationClip(id: "Idle", name: "Idle", duration: 1.0))
    registry.register(AnimationClip(id: "Walk", name: "Walk", duration: 1.0))

    var definition = AnimationStateMachineDefinition()
    definition.addState(AnimationState("idle", clip: "Idle"))
    definition.addState(AnimationState("walk", clip: "Walk"))
    definition.addTransition(AnimationTransition(
        from: AnimationStateID(rawValue: "idle"),
        to: AnimationStateID(rawValue: "walk"),
        condition: CompoundCondition(.floatParam(name: "speed", op: .greaterThan, value: 0.1)),
        blendDuration: 0.2
    ))

    var sm1 = AnimationStateMachine(definition: definition)
    var sm2 = AnimationStateMachine(definition: definition)

    // Same operations on both
    sm1.setFloat("speed", 1.0)
    sm2.setFloat("speed", 1.0)

    for _ in 0..<10 {
        sm1.update(deltaTime: 0.016, clipRegistry: registry)
        sm2.update(deltaTime: 0.016, clipRegistry: registry)
    }

    #expect(sm1.currentState == sm2.currentState)
    #expect(sm1.currentTime == sm2.currentTime)
    #expect(sm1.blendState == sm2.blendState)
}

// MARK: - Component Conformance Tests

@Test func stateMachineComponentConformance() async throws {
    #expect(AnimationStateMachine.identifier.rawValue == "numen.animation.statemachine")

    var definition = AnimationStateMachineDefinition()
    definition.addState(AnimationState("idle", clip: "Idle"))

    let stateMachine = AnimationStateMachine(definition: definition)

    let encoded = try JSONEncoder().encode(stateMachine)
    let decoded = try JSONDecoder().decode(AnimationStateMachine.self, from: encoded)

    #expect(decoded.currentState == stateMachine.currentState)
    #expect(decoded.definition.states.count == stateMachine.definition.states.count)
}

@Test func parametersEncodeDecode() async throws {
    var parameters = AnimationParameters()
    parameters.setFloat("speed", 1.5)
    parameters.setInt("state", 2)
    parameters.setBool("active", true)
    parameters.setTrigger("jump")

    let encoded = try JSONEncoder().encode(parameters)
    let decoded = try JSONDecoder().decode(AnimationParameters.self, from: encoded)

    #expect(decoded.float("speed") == 1.5)
    #expect(decoded.int("state") == 2)
    #expect(decoded.bool("active") == true)
    #expect(decoded.isTriggerSet("jump"))
}

// MARK: - Interpolation Tests

@Test func stateMachineInterpolation() async throws {
    var definition = AnimationStateMachineDefinition()
    definition.addState(AnimationState("idle", clip: "Idle"))

    var sm1 = AnimationStateMachine(definition: definition)
    var sm2 = AnimationStateMachine(definition: definition)

    sm1.currentTime = 0.0
    sm2.currentTime = 1.0

    let interpolated = sm1.interpolated(to: sm2, t: 0.5)
    #expect(abs(interpolated.currentTime - 0.5) < 0.001)
}
