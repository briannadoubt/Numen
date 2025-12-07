import Foundation
import NumenCore

/// Definition of an animation state machine graph.
///
/// This contains the static definition (states and transitions) that can
/// be shared across multiple entities.
@frozen
public struct AnimationStateMachineDefinition: Sendable, Codable, Hashable {
    /// All states in the state machine.
    public var states: [AnimationStateID: AnimationState]

    /// All transitions in the state machine.
    public var transitions: [AnimationTransition]

    /// The entry state (started in by default).
    public var entryState: AnimationStateID?

    public init(
        states: [AnimationStateID: AnimationState] = [:],
        transitions: [AnimationTransition] = [],
        entryState: AnimationStateID? = nil
    ) {
        self.states = states
        self.transitions = transitions
        self.entryState = entryState
    }

    /// Adds a state to the definition.
    public mutating func addState(_ state: AnimationState) {
        states[state.id] = state
        if entryState == nil {
            entryState = state.id
        }
    }

    /// Adds a transition to the definition.
    public mutating func addTransition(_ transition: AnimationTransition) {
        transitions.append(transition)
    }

    /// Gets any-state transitions sorted by priority (highest first).
    public var anyStateTransitions: [AnimationTransition] {
        transitions
            .filter { $0.isAnyState }
            .sorted { $0.priority > $1.priority }
    }

    /// Gets transitions from a specific state.
    public func transitions(from state: AnimationStateID) -> [AnimationTransition] {
        transitions.filter { $0.fromState == state }
    }
}

/// Current blend state during a transition.
@frozen
public struct AnimationBlendState: Sendable, Codable, Hashable {
    /// The state being blended from.
    public var fromState: AnimationStateID

    /// Time in the source state when transition started.
    public var fromTime: Float

    /// The state being blended to.
    public var toState: AnimationStateID

    /// Elapsed time since transition started.
    public var elapsedTime: Float

    /// Total blend duration.
    public var blendDuration: Float

    /// The blend curve to use.
    public var blendCurve: BlendCurve

    public init(
        from: AnimationStateID,
        fromTime: Float,
        to: AnimationStateID,
        blendDuration: Float,
        blendCurve: BlendCurve
    ) {
        self.fromState = from
        self.fromTime = fromTime
        self.toState = to
        self.elapsedTime = 0
        self.blendDuration = blendDuration
        self.blendCurve = blendCurve
    }

    /// Returns the blend weight for the destination state (0-1).
    public var blendWeight: Float {
        guard blendDuration > 0 else { return 1 }
        let t = SimMath.clamp01(elapsedTime / blendDuration)
        return blendCurve.evaluate(t)
    }

    /// Returns true if the blend is complete.
    public var isComplete: Bool {
        elapsedTime >= blendDuration
    }
}

/// Animation state machine component for entities.
///
/// The state machine controls which animation plays based on parameters
/// and conditions. It supports smooth crossfade blending between states.
@frozen
public struct AnimationStateMachine: Sendable, Codable, Hashable {
    /// The state machine definition (states, transitions).
    public var definition: AnimationStateMachineDefinition

    /// Current active state.
    public var currentState: AnimationStateID?

    /// Current time within the current state's animation.
    public var currentTime: Float

    /// Parameters for transition conditions.
    public var parameters: AnimationParameters

    /// Active blend state during a transition (nil if not transitioning).
    public var blendState: AnimationBlendState?

    /// Events that fired during the last update.
    public var firedEvents: Set<String>

    public init(
        definition: AnimationStateMachineDefinition = AnimationStateMachineDefinition(),
        parameters: AnimationParameters = AnimationParameters()
    ) {
        self.definition = definition
        self.currentState = definition.entryState
        self.currentTime = 0
        self.parameters = parameters
        self.blendState = nil
        self.firedEvents = []
    }

    /// Whether the state machine is currently in a transition.
    public var isTransitioning: Bool {
        blendState != nil
    }

    /// Returns the current normalized time (0-1) for the current state's animation.
    public func normalizedTime(clipRegistry: AnimationClipRegistry = .shared) -> Float {
        guard let stateID = currentState,
              let state = definition.states[stateID],
              let clip = clipRegistry.clip(id: state.clipID),
              clip.duration > 0 else {
            return 0
        }
        return SimMath.clamp01(currentTime / clip.duration)
    }

    /// Updates the state machine for one tick.
    ///
    /// This advances animation time, evaluates transitions, and handles blending.
    public mutating func update(
        deltaTime: Float,
        clipRegistry: AnimationClipRegistry = .shared
    ) {
        firedEvents.removeAll()

        // Get current state info
        guard let stateID = currentState,
              let state = definition.states[stateID],
              let clip = clipRegistry.clip(id: state.clipID) else {
            return
        }

        // Advance current state time
        let previousTime = currentTime
        currentTime += deltaTime * state.speed

        // Handle looping
        if state.loops {
            while currentTime >= clip.duration {
                currentTime -= clip.duration
            }
        } else {
            currentTime = min(currentTime, clip.duration)
        }

        // Collect events that fired
        let events = clip.eventsBetween(from: previousTime, to: currentTime)
        for event in events {
            firedEvents.insert(event.name)
        }

        // Update blend state if transitioning
        if var blend = blendState {
            blend.elapsedTime += deltaTime

            if blend.isComplete {
                // Transition complete
                blendState = nil
            } else {
                blendState = blend
            }
        }

        // Evaluate transitions (only if not in a non-interruptible transition)
        let canTransition = blendState == nil || (blendState?.isComplete == false && canInterruptCurrentTransition())

        if canTransition {
            let normalizedTime = self.normalizedTime(clipRegistry: clipRegistry)

            // Check any-state transitions first (higher priority)
            for transition in definition.anyStateTransitions {
                if transition.shouldFire(
                    currentState: stateID,
                    parameters: parameters,
                    currentNormalizedTime: normalizedTime,
                    firedEvents: firedEvents
                ) {
                    startTransition(transition, clipRegistry: clipRegistry)
                    return
                }
            }

            // Check state-specific transitions
            for transition in definition.transitions(from: stateID) {
                if transition.shouldFire(
                    currentState: stateID,
                    parameters: parameters,
                    currentNormalizedTime: normalizedTime,
                    firedEvents: firedEvents
                ) {
                    startTransition(transition, clipRegistry: clipRegistry)
                    return
                }
            }
        }
    }

    /// Whether the current transition can be interrupted.
    private func canInterruptCurrentTransition() -> Bool {
        guard let blend = blendState else { return true }

        // Find the transition that created this blend
        for transition in definition.transitions {
            if transition.toState == blend.toState {
                return transition.canBeInterrupted
            }
        }
        return true
    }

    /// Starts a transition to a new state.
    private mutating func startTransition(
        _ transition: AnimationTransition,
        clipRegistry: AnimationClipRegistry
    ) {
        guard let fromStateID = currentState else { return }

        // Consume any triggers used in this transition
        consumeTriggersForTransition(transition)

        // Calculate blend duration
        var blendDuration = transition.blendDuration
        if transition.isBlendNormalized {
            // Convert normalized to absolute time
            if let toState = definition.states[transition.toState],
               let clip = clipRegistry.clip(id: toState.clipID) {
                blendDuration = transition.blendDuration * clip.duration
            }
        }

        // Start the blend
        if blendDuration > 0 {
            blendState = AnimationBlendState(
                from: fromStateID,
                fromTime: currentTime,
                to: transition.toState,
                blendDuration: blendDuration,
                blendCurve: transition.blendCurve
            )
        }

        // Switch to new state
        currentState = transition.toState
        currentTime = 0
    }

    /// Consumes trigger parameters that were used in a transition's conditions.
    private mutating func consumeTriggersForTransition(_ transition: AnimationTransition) {
        for condition in transition.condition.conditions {
            if case .trigger(let name) = condition {
                parameters.consumeTrigger(name)
            }
        }
    }

    /// Forces an immediate transition to a state (no blend).
    public mutating func forceState(_ stateID: AnimationStateID) {
        guard definition.states[stateID] != nil else { return }
        currentState = stateID
        currentTime = 0
        blendState = nil
    }

    /// Evaluates the current pose by blending states as needed.
    public func evaluatePose(
        skeleton: Skeleton,
        clipRegistry: AnimationClipRegistry = .shared
    ) -> Pose {
        guard let stateID = currentState,
              let state = definition.states[stateID],
              let clip = clipRegistry.clip(id: state.clipID) else {
            return Pose.bindPose(from: skeleton)
        }

        let currentPose = clip.evaluate(at: currentTime, skeleton: skeleton)

        // If blending, interpolate with the source state
        if let blend = blendState,
           let fromState = definition.states[blend.fromState],
           let fromClip = clipRegistry.clip(id: fromState.clipID) {
            let fromPose = fromClip.evaluate(at: blend.fromTime, skeleton: skeleton)
            return fromPose.interpolated(to: currentPose, t: blend.blendWeight)
        }

        return currentPose
    }

    // MARK: - Parameter Setters

    /// Sets a float parameter.
    public mutating func setFloat(_ name: String, _ value: Float) {
        parameters.setFloat(name, value)
    }

    /// Sets an integer parameter.
    public mutating func setInt(_ name: String, _ value: Int) {
        parameters.setInt(name, value)
    }

    /// Sets a boolean parameter.
    public mutating func setBool(_ name: String, _ value: Bool) {
        parameters.setBool(name, value)
    }

    /// Fires a trigger parameter.
    public mutating func setTrigger(_ name: String) {
        parameters.setTrigger(name)
    }
}

// MARK: - SimulationComponent Conformance

extension AnimationStateMachine: SimulationComponent {
    public static var identifier: ComponentIdentifier {
        ComponentIdentifier(rawValue: "numen.animation.statemachine")
    }
}

extension AnimationStateMachine {
    /// Interpolates between two state machine states for render smoothing.
    public func interpolated(to other: AnimationStateMachine, t: Float) -> AnimationStateMachine {
        let clampedT = SimMath.clamp01(t)

        var result = self

        // Interpolate current time
        if currentState == other.currentState {
            result.currentTime = currentTime + (other.currentTime - currentTime) * clampedT
        } else if clampedT >= 0.5 {
            result.currentState = other.currentState
            result.currentTime = other.currentTime
        }

        // Interpolate blend state
        if let selfBlend = blendState, let otherBlend = other.blendState,
           selfBlend.fromState == otherBlend.fromState && selfBlend.toState == otherBlend.toState {
            var interpolatedBlend = selfBlend
            interpolatedBlend.elapsedTime = selfBlend.elapsedTime +
                (otherBlend.elapsedTime - selfBlend.elapsedTime) * clampedT
            result.blendState = interpolatedBlend
        } else if clampedT >= 0.5 {
            result.blendState = other.blendState
        }

        return result
    }
}
