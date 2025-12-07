import Foundation
import NumenCore

// MARK: - Layer Blend Mode

/// How a layer's output is combined with lower layers.
@frozen
public enum LayerBlendMode: String, Sendable, Codable, Hashable {
    /// Override: Replace lower layer bones (respecting mask).
    case override

    /// Additive: Add delta to lower layer bones.
    case additive
}

// MARK: - Layer Content

/// What an animation layer plays.
@frozen
public enum AnimationLayerContent: Sendable, Codable, Hashable {
    /// A single clip.
    case clip(clipID: AnimationClipID, loops: Bool, speed: Float)

    /// A blend tree.
    case blendTree(BlendTreeContent)

    /// A state machine.
    case stateMachine(AnimationStateMachineDefinition)
}

// MARK: - Animation Layer Definition

/// Unique identifier for an animation layer.
@frozen
public struct AnimationLayerID: Sendable, Hashable, Codable, ExpressibleByStringLiteral {
    public typealias StringLiteralType = String

    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public init(stringLiteral value: StringLiteralType) {
        self.init(rawValue: value)
    }
}

/// Definition of an animation layer.
@frozen
public struct AnimationLayerDefinition: Sendable, Codable, Hashable {
    /// Unique identifier for this layer.
    public var id: AnimationLayerID

    /// What this layer plays.
    public var content: AnimationLayerContent

    /// How this layer blends with lower layers.
    public var blendMode: LayerBlendMode

    /// Bone mask determining which bones this layer affects.
    public var mask: BoneMask

    /// Default weight for this layer (0-1).
    public var defaultWeight: Float

    public init(
        id: AnimationLayerID,
        content: AnimationLayerContent,
        blendMode: LayerBlendMode = .override,
        mask: BoneMask = .all,
        defaultWeight: Float = 1.0
    ) {
        self.id = id
        self.content = content
        self.blendMode = blendMode
        self.mask = mask
        self.defaultWeight = SimMath.clamp01(defaultWeight)
    }

    /// Convenience for single clip layer.
    public init(
        _ name: String,
        clip: String,
        loops: Bool = true,
        speed: Float = 1.0,
        blendMode: LayerBlendMode = .override,
        mask: BoneMask = .all,
        weight: Float = 1.0
    ) {
        self.id = AnimationLayerID(rawValue: name)
        self.content = .clip(clipID: AnimationClipID(rawValue: clip), loops: loops, speed: speed)
        self.blendMode = blendMode
        self.mask = mask
        self.defaultWeight = SimMath.clamp01(weight)
    }

    /// Convenience for blend tree layer.
    public init(
        _ name: String,
        blendTree: BlendTreeContent,
        blendMode: LayerBlendMode = .override,
        mask: BoneMask = .all,
        weight: Float = 1.0
    ) {
        self.id = AnimationLayerID(rawValue: name)
        self.content = .blendTree(blendTree)
        self.blendMode = blendMode
        self.mask = mask
        self.defaultWeight = SimMath.clamp01(weight)
    }
}

// MARK: - Layer Runtime State

/// Runtime state for a single animation layer.
/// Named `LayerRuntimeState` to avoid conflict with `AnimationLayerState` enum in AnimationPlayer.
@frozen
public struct LayerRuntimeState: Sendable, Codable, Hashable {
    /// Current playback time.
    public var currentTime: Float

    /// Current weight (can be animated).
    public var weight: Float

    /// Whether this layer is currently playing.
    public var isPlaying: Bool

    /// State machine state (if content is state machine).
    public var stateMachineState: AnimationStateMachine?

    public init(
        currentTime: Float = 0,
        weight: Float = 1.0,
        isPlaying: Bool = true,
        stateMachineState: AnimationStateMachine? = nil
    ) {
        self.currentTime = currentTime
        self.weight = weight
        self.isPlaying = isPlaying
        self.stateMachineState = stateMachineState
    }
}

// MARK: - Layered Animation System

/// A system that manages multiple animation layers.
@frozen
public struct LayeredAnimationSystem: Sendable, Codable, Hashable {
    /// Layer definitions (ordered from base to top).
    public var layers: [AnimationLayerDefinition]

    /// Runtime state for each layer.
    public var layerStates: [LayerRuntimeState]

    /// Shared parameters across all layers.
    public var parameters: AnimationParameters

    public init(
        layers: [AnimationLayerDefinition] = [],
        parameters: AnimationParameters = AnimationParameters()
    ) {
        self.layers = layers
        self.layerStates = layers.map { definition in
            var state = LayerRuntimeState(weight: definition.defaultWeight)
            // Initialize state machine if needed
            if case .stateMachine(let smDef) = definition.content {
                state.stateMachineState = AnimationStateMachine(definition: smDef, parameters: parameters)
            }
            return state
        }
        self.parameters = parameters
    }

    /// Adds a layer to the system.
    public mutating func addLayer(_ definition: AnimationLayerDefinition) {
        layers.append(definition)
        var state = LayerRuntimeState(weight: definition.defaultWeight)
        if case .stateMachine(let smDef) = definition.content {
            state.stateMachineState = AnimationStateMachine(definition: smDef, parameters: parameters)
        }
        layerStates.append(state)
    }

    /// Sets the weight for a layer by ID.
    public mutating func setWeight(_ weight: Float, layer layerID: AnimationLayerID) {
        guard let index = layers.firstIndex(where: { $0.id == layerID }) else { return }
        layerStates[index].weight = SimMath.clamp01(weight)
    }

    /// Sets the weight for a layer by index.
    public mutating func setWeight(_ weight: Float, layerIndex: Int) {
        guard layerIndex >= 0 && layerIndex < layerStates.count else { return }
        layerStates[layerIndex].weight = SimMath.clamp01(weight)
    }

    /// Gets the weight for a layer by ID.
    public func weight(layer layerID: AnimationLayerID) -> Float? {
        guard let index = layers.firstIndex(where: { $0.id == layerID }) else { return nil }
        return layerStates[index].weight
    }

    /// Updates all layers for one tick.
    public mutating func update(
        deltaTime: Float,
        clipRegistry: AnimationClipRegistry = .shared
    ) {
        // Sync parameters to state machines
        for i in 0..<layerStates.count {
            if layerStates[i].stateMachineState != nil {
                layerStates[i].stateMachineState?.parameters = parameters
            }
        }

        for i in 0..<layers.count {
            guard layerStates[i].isPlaying && layerStates[i].weight > 0 else { continue }

            let definition = layers[i]

            switch definition.content {
            case .clip(let clipID, let loops, let speed):
                updateClipLayer(
                    index: i,
                    clipID: clipID,
                    loops: loops,
                    speed: speed,
                    deltaTime: deltaTime,
                    clipRegistry: clipRegistry
                )

            case .blendTree(let tree):
                let duration = tree.duration(clipRegistry: clipRegistry)
                layerStates[i].currentTime += deltaTime
                if duration > 0 {
                    while layerStates[i].currentTime >= duration {
                        layerStates[i].currentTime -= duration
                    }
                }

            case .stateMachine:
                layerStates[i].stateMachineState?.update(deltaTime: deltaTime, clipRegistry: clipRegistry)
            }
        }
    }

    private mutating func updateClipLayer(
        index: Int,
        clipID: AnimationClipID,
        loops: Bool,
        speed: Float,
        deltaTime: Float,
        clipRegistry: AnimationClipRegistry
    ) {
        guard let clip = clipRegistry.clip(id: clipID) else { return }

        layerStates[index].currentTime += deltaTime * speed

        if loops {
            while layerStates[index].currentTime >= clip.duration {
                layerStates[index].currentTime -= clip.duration
            }
        } else {
            if layerStates[index].currentTime >= clip.duration {
                layerStates[index].currentTime = clip.duration
                layerStates[index].isPlaying = false
            }
        }
    }

    /// Evaluates all layers and returns the final blended pose.
    public func evaluatePose(
        skeleton: Skeleton,
        clipRegistry: AnimationClipRegistry = .shared
    ) -> Pose {
        guard !layers.isEmpty else {
            return Pose.bindPose(from: skeleton)
        }

        var resultPose: Pose?

        for i in 0..<layers.count {
            let definition = layers[i]
            let state = layerStates[i]

            guard state.weight > 0 else { continue }

            // Evaluate this layer's pose
            let layerPose = evaluateLayerPose(
                definition: definition,
                state: state,
                skeleton: skeleton,
                clipRegistry: clipRegistry
            )

            // Resolve the mask
            let resolvedMask = ResolvedBoneMask(mask: definition.mask, skeleton: skeleton)

            if let basePose = resultPose {
                // Blend with existing pose
                resultPose = blendLayerPose(
                    base: basePose,
                    layer: layerPose,
                    mask: resolvedMask,
                    weight: state.weight,
                    blendMode: definition.blendMode
                )
            } else {
                // First layer with weight
                if definition.mask.maskType != .all || state.weight < 1.0 {
                    // Need to blend with bind pose for partial first layer
                    let bindPose = Pose.bindPose(from: skeleton)
                    resultPose = blendLayerPose(
                        base: bindPose,
                        layer: layerPose,
                        mask: resolvedMask,
                        weight: state.weight,
                        blendMode: definition.blendMode
                    )
                } else {
                    resultPose = layerPose
                }
            }
        }

        return resultPose ?? Pose.bindPose(from: skeleton)
    }

    private func evaluateLayerPose(
        definition: AnimationLayerDefinition,
        state: LayerRuntimeState,
        skeleton: Skeleton,
        clipRegistry: AnimationClipRegistry
    ) -> Pose {
        switch definition.content {
        case .clip(let clipID, _, _):
            guard let clip = clipRegistry.clip(id: clipID) else {
                return Pose.bindPose(from: skeleton)
            }
            return clip.evaluate(at: state.currentTime, skeleton: skeleton)

        case .blendTree(let tree):
            return tree.evaluate(
                time: state.currentTime,
                parameters: parameters,
                skeleton: skeleton,
                clipRegistry: clipRegistry
            )

        case .stateMachine:
            if let sm = state.stateMachineState {
                return sm.evaluatePose(skeleton: skeleton, clipRegistry: clipRegistry)
            }
            return Pose.bindPose(from: skeleton)
        }
    }

    private func blendLayerPose(
        base: Pose,
        layer: Pose,
        mask: ResolvedBoneMask,
        weight: Float,
        blendMode: LayerBlendMode
    ) -> Pose {
        switch blendMode {
        case .override:
            // Scale the mask weights by the layer weight
            var scaledMask = mask
            for i in 0..<scaledMask.weights.count {
                scaledMask.weights[i] *= weight
            }
            return base.maskedBlend(with: layer, mask: scaledMask)

        case .additive:
            return base.maskedAdditiveBlend(with: layer, mask: mask, weight: weight)
        }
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

extension LayeredAnimationSystem: SimulationComponent {
    public static var identifier: ComponentIdentifier {
        ComponentIdentifier(rawValue: "numen.animation.layered")
    }
}

extension LayeredAnimationSystem {
    /// Interpolates between two layered animation systems for render smoothing.
    public func interpolated(to other: LayeredAnimationSystem, t: Float) -> LayeredAnimationSystem {
        let clampedT = SimMath.clamp01(t)

        var result = self

        // Interpolate layer states
        for i in 0..<min(layerStates.count, other.layerStates.count) {
            result.layerStates[i].currentTime = layerStates[i].currentTime +
                (other.layerStates[i].currentTime - layerStates[i].currentTime) * clampedT
            result.layerStates[i].weight = layerStates[i].weight +
                (other.layerStates[i].weight - layerStates[i].weight) * clampedT

            // Interpolate state machine if present
            if let selfSM = layerStates[i].stateMachineState,
               let otherSM = other.layerStates[i].stateMachineState {
                result.layerStates[i].stateMachineState = selfSM.interpolated(to: otherSM, t: clampedT)
            }
        }

        return result
    }
}
