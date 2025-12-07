import Foundation
import NumenCore

/// Blend curve options for animation transitions.
@frozen
public enum BlendCurve: String, Sendable, Codable, Hashable {
    /// Linear interpolation (constant rate).
    case linear

    /// Ease-in (starts slow, ends fast).
    case easeIn

    /// Ease-out (starts fast, ends slow).
    case easeOut

    /// Ease-in-out (smooth start and end).
    case easeInOut

    /// Evaluates the curve at a given t value (0-1).
    public func evaluate(_ t: Float) -> Float {
        let clampedT = SimMath.clamp01(t)
        switch self {
        case .linear:
            return clampedT
        case .easeIn:
            return clampedT * clampedT
        case .easeOut:
            return 1 - (1 - clampedT) * (1 - clampedT)
        case .easeInOut:
            if clampedT < 0.5 {
                return 2 * clampedT * clampedT
            } else {
                return 1 - 2 * (1 - clampedT) * (1 - clampedT)
            }
        }
    }
}

/// Comparison operator for parameter conditions.
@frozen
public enum ConditionOperator: String, Sendable, Codable, Hashable {
    case equal
    case notEqual
    case greaterThan
    case lessThan
    case greaterThanOrEqual
    case lessThanOrEqual

    public func evaluate<T: Comparable>(lhs: T, rhs: T) -> Bool {
        switch self {
        case .equal: return lhs == rhs
        case .notEqual: return lhs != rhs
        case .greaterThan: return lhs > rhs
        case .lessThan: return lhs < rhs
        case .greaterThanOrEqual: return lhs >= rhs
        case .lessThanOrEqual: return lhs <= rhs
        }
    }
}

/// A single condition for triggering a transition.
@frozen
public enum TransitionCondition: Sendable, Codable, Hashable {
    /// Float parameter comparison.
    case floatParam(name: String, op: ConditionOperator, value: Float)

    /// Integer parameter comparison.
    case intParam(name: String, op: ConditionOperator, value: Int)

    /// Boolean parameter check.
    case boolParam(name: String, value: Bool)

    /// Trigger parameter (auto-resets after consumption).
    case trigger(name: String)

    /// Exit time condition (transition after normalized time).
    case exitTime(normalizedTime: Float)

    /// Animation event fired.
    case onEvent(name: String)

    /// Evaluates this condition against the given parameter values and state.
    public func evaluate(
        parameters: AnimationParameters,
        currentNormalizedTime: Float,
        firedEvents: Set<String>
    ) -> Bool {
        switch self {
        case .floatParam(let name, let op, let value):
            guard let paramValue = parameters.float(name) else { return false }
            return op.evaluate(lhs: paramValue, rhs: value)

        case .intParam(let name, let op, let value):
            guard let paramValue = parameters.int(name) else { return false }
            return op.evaluate(lhs: paramValue, rhs: value)

        case .boolParam(let name, let value):
            guard let paramValue = parameters.bool(name) else { return false }
            return paramValue == value

        case .trigger(let name):
            return parameters.isTriggerSet(name)

        case .exitTime(let normalizedTime):
            return currentNormalizedTime >= normalizedTime

        case .onEvent(let name):
            return firedEvents.contains(name)
        }
    }
}

/// Logic for combining multiple conditions.
@frozen
public enum ConditionLogic: String, Sendable, Codable, Hashable {
    /// All conditions must be true.
    case and

    /// At least one condition must be true.
    case or
}

/// A compound condition that combines multiple conditions.
@frozen
public struct CompoundCondition: Sendable, Codable, Hashable {
    /// The conditions to evaluate.
    public var conditions: [TransitionCondition]

    /// How to combine the conditions.
    public var logic: ConditionLogic

    public init(conditions: [TransitionCondition], logic: ConditionLogic = .and) {
        self.conditions = conditions
        self.logic = logic
    }

    /// Single condition convenience.
    public init(_ condition: TransitionCondition) {
        self.conditions = [condition]
        self.logic = .and
    }

    /// Evaluates the compound condition.
    public func evaluate(
        parameters: AnimationParameters,
        currentNormalizedTime: Float,
        firedEvents: Set<String>
    ) -> Bool {
        guard !conditions.isEmpty else { return false }

        switch logic {
        case .and:
            return conditions.allSatisfy { condition in
                condition.evaluate(
                    parameters: parameters,
                    currentNormalizedTime: currentNormalizedTime,
                    firedEvents: firedEvents
                )
            }
        case .or:
            return conditions.contains { condition in
                condition.evaluate(
                    parameters: parameters,
                    currentNormalizedTime: currentNormalizedTime,
                    firedEvents: firedEvents
                )
            }
        }
    }
}

/// Represents a transition between two animation states.
@frozen
public struct AnimationTransition: Sendable, Codable, Hashable {
    /// Source state ID (nil for any-state transitions).
    public var fromState: AnimationStateID?

    /// Destination state ID.
    public var toState: AnimationStateID

    /// Conditions that must be met for this transition to fire.
    public var condition: CompoundCondition

    /// Duration of the crossfade blend in seconds.
    public var blendDuration: Float

    /// Whether blend duration is normalized (0-1) or absolute (seconds).
    public var isBlendNormalized: Bool

    /// The curve to use for blending.
    public var blendCurve: BlendCurve

    /// Priority for any-state transitions (higher = checked first).
    public var priority: Int

    /// Whether this transition can be interrupted by other transitions.
    public var canBeInterrupted: Bool

    public init(
        from fromState: AnimationStateID?,
        to toState: AnimationStateID,
        condition: CompoundCondition = CompoundCondition(conditions: [], logic: .and),
        blendDuration: Float = 0.2,
        isBlendNormalized: Bool = false,
        blendCurve: BlendCurve = .linear,
        priority: Int = 0,
        canBeInterrupted: Bool = true
    ) {
        self.fromState = fromState
        self.toState = toState
        self.condition = condition
        self.blendDuration = blendDuration
        self.isBlendNormalized = isBlendNormalized
        self.blendCurve = blendCurve
        self.priority = priority
        self.canBeInterrupted = canBeInterrupted
    }

    /// Whether this is an any-state transition.
    public var isAnyState: Bool {
        fromState == nil
    }

    /// Evaluates whether this transition should fire.
    public func shouldFire(
        currentState: AnimationStateID,
        parameters: AnimationParameters,
        currentNormalizedTime: Float,
        firedEvents: Set<String>
    ) -> Bool {
        // Check source state (nil = any state)
        if let from = fromState, from != currentState {
            return false
        }

        // Don't transition to current state
        if toState == currentState {
            return false
        }

        // Check conditions
        return condition.evaluate(
            parameters: parameters,
            currentNormalizedTime: currentNormalizedTime,
            firedEvents: firedEvents
        )
    }
}
