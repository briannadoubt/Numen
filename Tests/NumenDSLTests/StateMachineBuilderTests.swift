import Foundation
import Testing
@testable import NumenCore
@testable import NumenSimulation
@testable import NumenDSL

@Test func stateMachineBuilderCreatesStates() async throws {
    var definition = AnimationStateMachineDefinition()

    let elements: [StateMachineElement] = [
        AnimState("idle", clip: "Idle", loop: true),
        AnimState("walk", clip: "Walk", loop: true),
        AnimState("run", clip: "Run", loop: true)
    ]

    for element in elements {
        element.apply(to: &definition)
    }

    #expect(definition.states.count == 3)
    #expect(definition.states[AnimationStateID(rawValue: "idle")] != nil)
    #expect(definition.states[AnimationStateID(rawValue: "walk")] != nil)
    #expect(definition.states[AnimationStateID(rawValue: "run")] != nil)
}

@Test func stateMachineBuilderCreatesTransitions() async throws {
    var definition = AnimationStateMachineDefinition()

    let elements: [StateMachineElement] = [
        AnimState("idle", clip: "Idle"),
        AnimState("walk", clip: "Walk"),
        AnimTransition(from: "idle", to: "walk")
            .when("speed", .greaterThan, 0.1)
            .blendTime(0.2)
    ]

    for element in elements {
        element.apply(to: &definition)
    }

    #expect(definition.transitions.count == 1)
    let transition = definition.transitions[0]
    #expect(transition.fromState?.rawValue == "idle")
    #expect(transition.toState.rawValue == "walk")
    #expect(transition.blendDuration == 0.2)
}

@Test func transitionConditionBuilders() async throws {
    // Float condition
    let floatTransition = AnimTransition(from: "a", to: "b")
        .when("speed", .greaterThan, 5.0)

    var def1 = AnimationStateMachineDefinition()
    floatTransition.apply(to: &def1)
    #expect(def1.transitions[0].condition.conditions.count == 1)

    // Int condition
    let intTransition = AnimTransition(from: "a", to: "b")
        .when("count", .equal, 3)

    var def2 = AnimationStateMachineDefinition()
    intTransition.apply(to: &def2)
    #expect(def2.transitions[0].condition.conditions.count == 1)

    // Bool condition
    let boolTransition = AnimTransition(from: "a", to: "b")
        .when("isGrounded", equals: true)

    var def3 = AnimationStateMachineDefinition()
    boolTransition.apply(to: &def3)
    #expect(def3.transitions[0].condition.conditions.count == 1)

    // Trigger condition
    let triggerTransition = AnimTransition(from: "a", to: "b")
        .whenTrigger("jump")

    var def4 = AnimationStateMachineDefinition()
    triggerTransition.apply(to: &def4)
    #expect(def4.transitions[0].condition.conditions.count == 1)

    // Exit time condition
    let exitTimeTransition = AnimTransition(from: "a", to: "b")
        .whenExitTime(0.9)

    var def5 = AnimationStateMachineDefinition()
    exitTimeTransition.apply(to: &def5)
    #expect(def5.transitions[0].condition.conditions.count == 1)

    // Event condition
    let eventTransition = AnimTransition(from: "a", to: "b")
        .whenEvent("footstep")

    var def6 = AnimationStateMachineDefinition()
    eventTransition.apply(to: &def6)
    #expect(def6.transitions[0].condition.conditions.count == 1)
}

@Test func anyStateTransitionBuilder() async throws {
    var definition = AnimationStateMachineDefinition()

    let elements: [StateMachineElement] = [
        AnimState("idle", clip: "Idle"),
        AnimState("death", clip: "Death"),
        AnyStateTransition(to: "death", priority: 10)
            .whenTrigger("die")
            .blendTime(0.1)
    ]

    for element in elements {
        element.apply(to: &definition)
    }

    let anyStateTransitions = definition.anyStateTransitions
    #expect(anyStateTransitions.count == 1)
    #expect(anyStateTransitions[0].isAnyState)
    #expect(anyStateTransitions[0].priority == 10)
    #expect(anyStateTransitions[0].toState.rawValue == "death")
}

@Test func transitionBlendCurveOption() async throws {
    let transition = AnimTransition(from: "a", to: "b")
        .blendTime(0.3)
        .blendCurve(.easeInOut)

    var definition = AnimationStateMachineDefinition()
    transition.apply(to: &definition)

    #expect(definition.transitions[0].blendCurve == .easeInOut)
}

@Test func transitionNormalizedBlendTime() async throws {
    let transition = AnimTransition(from: "a", to: "b")
        .blendTimeNormalized(0.1)

    var definition = AnimationStateMachineDefinition()
    transition.apply(to: &definition)

    #expect(definition.transitions[0].isBlendNormalized)
    #expect(definition.transitions[0].blendDuration == 0.1)
}

@Test func transitionMultipleConditions() async throws {
    let transition = AnimTransition(from: "a", to: "b")
        .when("speed", .greaterThan, 5.0)
        .when("isGrounded", equals: true)
        .allConditions()

    var definition = AnimationStateMachineDefinition()
    transition.apply(to: &definition)

    #expect(definition.transitions[0].condition.conditions.count == 2)
    #expect(definition.transitions[0].condition.logic == .and)
}

@Test func transitionOrConditions() async throws {
    let transition = AnimTransition(from: "a", to: "b")
        .whenTrigger("hitFront")
        .whenTrigger("hitBack")
        .anyCondition()

    var definition = AnimationStateMachineDefinition()
    transition.apply(to: &definition)

    #expect(definition.transitions[0].condition.logic == .or)
}

@Test func transitionCanInterruptOption() async throws {
    let transition = AnimTransition(from: "a", to: "b")
        .canInterrupt(false)

    var definition = AnimationStateMachineDefinition()
    transition.apply(to: &definition)

    #expect(definition.transitions[0].canBeInterrupted == false)
}

@Test func animationModifiersStorage() async throws {
    var modifiers = AnimationModifiers()
    #expect(modifiers.stateMachineDefinition == nil)

    var definition = AnimationStateMachineDefinition()
    definition.addState(AnimationState("idle", clip: "Idle"))
    modifiers.stateMachineDefinition = definition

    #expect(modifiers.stateMachineDefinition != nil)
    #expect(modifiers.stateMachineDefinition?.states.count == 1)
}

@Test func stateSpeedConfiguration() async throws {
    let state = AnimState("fastWalk", clip: "Walk", loop: true, speed: 1.5)

    var definition = AnimationStateMachineDefinition()
    state.apply(to: &definition)

    let addedState = definition.states[AnimationStateID(rawValue: "fastWalk")]
    #expect(addedState?.speed == 1.5)
}

@Test func firstStateBecomesEntry() async throws {
    var definition = AnimationStateMachineDefinition()

    let elements: [StateMachineElement] = [
        AnimState("idle", clip: "Idle"),
        AnimState("walk", clip: "Walk")
    ]

    for element in elements {
        element.apply(to: &definition)
    }

    #expect(definition.entryState?.rawValue == "idle")
}
