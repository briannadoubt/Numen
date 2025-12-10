import Foundation
import NumenCore
import NumenSimulation

// MARK: - State Machine Element Protocol

/// Protocol for elements that can be added to a state machine definition.
public protocol StateMachineElement: Sendable {
    /// Applies this element to the state machine definition.
    func apply(to definition: inout AnimationStateMachineDefinition)
}

// MARK: - State Builder

/// DSL builder for animation states.
public struct StateDefinition: StateMachineElement, Sendable {
    private let state: AnimationState

    /// Create a state with the given name and clip.
    public init(
        _ name: String,
        clip: String,
        loop: Bool = true,
        speed: Float = 1.0
    ) {
        self.state = AnimationState(
            id: AnimationStateID(rawValue: name),
            clipID: AnimationClipID(rawValue: clip),
            loops: loop,
            speed: speed
        )
    }

    /// Create a state from a pre-built AnimationState.
    public init(_ state: AnimationState) {
        self.state = state
    }

    public func apply(to definition: inout AnimationStateMachineDefinition) {
        definition.addState(state)
    }
}

// MARK: - Transition Builder

/// DSL builder for transitions between states.
public struct TransitionDefinition: StateMachineElement, Sendable {
    private var transition: AnimationTransition

    /// Create a transition from one state to another.
    public init(from: String, to: String) {
        self.transition = AnimationTransition(
            from: AnimationStateID(rawValue: from),
            to: AnimationStateID(rawValue: to)
        )
    }

    /// Create an any-state transition that can fire from any state.
    public init(to: String, priority: Int = 0) {
        self.transition = AnimationTransition(
            from: nil,
            to: AnimationStateID(rawValue: to),
            priority: priority
        )
    }

    // MARK: - Condition Builders

    /// Add a float parameter condition.
    public func when(
        _ paramName: String,
        _ op: ConditionOperator,
        _ value: Float
    ) -> TransitionDefinition {
        var copy = self
        copy.transition.condition.conditions.append(.floatParam(name: paramName, op: op, value: value))
        return copy
    }

    /// Add an integer parameter condition.
    public func when(
        _ paramName: String,
        _ op: ConditionOperator,
        _ value: Int
    ) -> TransitionDefinition {
        var copy = self
        copy.transition.condition.conditions.append(.intParam(name: paramName, op: op, value: value))
        return copy
    }

    /// Add a boolean parameter condition.
    public func when(_ paramName: String, equals value: Bool) -> TransitionDefinition {
        var copy = self
        copy.transition.condition.conditions.append(.boolParam(name: paramName, value: value))
        return copy
    }

    /// Add a trigger condition.
    public func whenTrigger(_ name: String) -> TransitionDefinition {
        var copy = self
        copy.transition.condition.conditions.append(.trigger(name: name))
        return copy
    }

    /// Add an exit time condition (normalized 0-1).
    public func whenExitTime(_ normalizedTime: Float) -> TransitionDefinition {
        var copy = self
        copy.transition.condition.conditions.append(.exitTime(normalizedTime: normalizedTime))
        return copy
    }

    /// Add an animation event condition.
    public func whenEvent(_ name: String) -> TransitionDefinition {
        var copy = self
        copy.transition.condition.conditions.append(.onEvent(name: name))
        return copy
    }

    /// Set the condition logic to OR (any condition can be true).
    public func anyCondition() -> TransitionDefinition {
        var copy = self
        copy.transition.condition.logic = .or
        return copy
    }

    /// Set the condition logic to AND (all conditions must be true). This is the default.
    public func allConditions() -> TransitionDefinition {
        var copy = self
        copy.transition.condition.logic = .and
        return copy
    }

    // MARK: - Blend Configuration

    /// Set the blend time in seconds.
    public func blendTime(_ seconds: Float) -> TransitionDefinition {
        var copy = self
        copy.transition.blendDuration = seconds
        copy.transition.isBlendNormalized = false
        return copy
    }

    /// Set the blend time as a normalized value (0-1) of the destination clip duration.
    public func blendTimeNormalized(_ normalized: Float) -> TransitionDefinition {
        var copy = self
        copy.transition.blendDuration = normalized
        copy.transition.isBlendNormalized = true
        return copy
    }

    /// Set the blend curve.
    public func blendCurve(_ curve: BlendCurve) -> TransitionDefinition {
        var copy = self
        copy.transition.blendCurve = curve
        return copy
    }

    // MARK: - Priority and Interruption

    /// Set the priority (higher priority transitions are checked first).
    public func priority(_ priority: Int) -> TransitionDefinition {
        var copy = self
        copy.transition.priority = priority
        return copy
    }

    /// Set whether this transition can be interrupted.
    public func canInterrupt(_ canInterrupt: Bool) -> TransitionDefinition {
        var copy = self
        copy.transition.canBeInterrupted = canInterrupt
        return copy
    }

    public func apply(to definition: inout AnimationStateMachineDefinition) {
        definition.addTransition(transition)
    }
}

// MARK: - Convenience Type Aliases

/// Alias for creating states in the DSL.
/// Note: Named AnimState to avoid conflict with SwiftUI's @State property wrapper.
public typealias AnimState = StateDefinition

/// Alias for creating transitions in the DSL.
public typealias AnimTransition = TransitionDefinition

/// Creates an any-state transition (can fire from any state).
public func AnyStateTransition(to: String, priority: Int = 0) -> TransitionDefinition {
    TransitionDefinition(to: to, priority: priority)
}

// MARK: - Result Builder

/// Result builder for composing state machine definitions.
@resultBuilder
public struct StateMachineBuilder {
    public static func buildBlock(_ elements: StateMachineElement...) -> [StateMachineElement] {
        elements
    }

    public static func buildArray(_ elements: [[StateMachineElement]]) -> [StateMachineElement] {
        elements.flatMap { $0 }
    }

    public static func buildOptional(_ element: [StateMachineElement]?) -> [StateMachineElement] {
        element ?? []
    }

    public static func buildEither(first element: [StateMachineElement]) -> [StateMachineElement] {
        element
    }

    public static func buildEither(second element: [StateMachineElement]) -> [StateMachineElement] {
        element
    }

    public static func buildExpression(_ expression: StateMachineElement) -> [StateMachineElement] {
        [expression]
    }

    public static func buildBlock() -> [StateMachineElement] {
        []
    }
}

// MARK: - Animation Modifiers Storage

/// Storage for animation-related modifiers on an entity descriptor.
public struct AnimationModifiers: Sendable, Equatable {
    /// The state machine definition for this entity.
    public var stateMachineDefinition: AnimationStateMachineDefinition?

    /// Initial parameter values.
    public var initialParameters: AnimationParameters?

    /// Advanced animation storage (blend trees, layers, additive).
    /// Internal storage for AdvancedAnimationStorage.
    internal var _advanced: AdvancedAnimationStorage?

    public init() {}
}

// MARK: - Entity Modifier Extension

extension EntityModifiable {
    /// Add an animation state machine to this entity.
    ///
    /// Usage:
    /// ```swift
    /// Model(named: "Character")
    ///     .animationStateMachine {
    ///         AnimState("idle", clip: "Idle", loop: true)
    ///         AnimState("walk", clip: "Walk", loop: true)
    ///         AnimState("run", clip: "Run", loop: true)
    ///         AnimState("jump", clip: "Jump", loop: false)
    ///
    ///         AnimTransition(from: "idle", to: "walk")
    ///             .when("speed", .greaterThan, 0.1)
    ///             .blendTime(0.2)
    ///
    ///         AnimTransition(from: "walk", to: "run")
    ///             .when("speed", .greaterThan, 5.0)
    ///             .blendTime(0.15)
    ///
    ///         AnimTransition(from: "walk", to: "idle")
    ///             .when("speed", .lessThan, 0.1)
    ///             .blendTime(0.3)
    ///
    ///         AnyStateTransition(to: "jump")
    ///             .whenTrigger("jump")
    ///             .blendTime(0.1)
    ///     }
    /// ```
    public func animationStateMachine(
        @StateMachineBuilder _ builder: () -> [StateMachineElement]
    ) -> Self {
        let elements = builder()

        var definition = AnimationStateMachineDefinition()
        for element in elements {
            element.apply(to: &definition)
        }

        return withDescriptor { descriptor in
            ensureAnimationModifiers(&descriptor)
            descriptor.modifiers.animation?.stateMachineDefinition = definition
        }
    }

    /// Add a pre-built state machine definition.
    public func animationStateMachine(_ definition: AnimationStateMachineDefinition) -> Self {
        withDescriptor { descriptor in
            ensureAnimationModifiers(&descriptor)
            descriptor.modifiers.animation?.stateMachineDefinition = definition
        }
    }

    /// Set initial animation parameter values.
    public func animationParameters(_ parameters: AnimationParameters) -> Self {
        withDescriptor { descriptor in
            ensureAnimationModifiers(&descriptor)
            descriptor.modifiers.animation?.initialParameters = parameters
        }
    }

    /// Set initial animation parameter values using a builder.
    public func animationParameters(_ builder: (inout AnimationParameters) -> Void) -> Self {
        var parameters = AnimationParameters()
        builder(&parameters)
        return animationParameters(parameters)
    }
}

private func ensureAnimationModifiers(_ descriptor: inout EntityDescriptor) {
    if descriptor.modifiers.animation == nil {
        descriptor.modifiers.animation = AnimationModifiers()
    }
}
