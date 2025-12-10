import Foundation
import NumenCore
import NumenSimulation

// MARK: - Blend Node DSL Types

/// A node in a 1D blend tree (DSL representation).
/// Positioned at a threshold value for parameter-based blending.
public struct BlendNode: Sendable {
    /// The threshold at which this animation is fully weighted.
    public let threshold: Float
    /// The animation clip name.
    public let animation: String
    /// Playback speed multiplier.
    public let speed: Float

    /// Creates a blend node at the given threshold.
    public init(threshold: Float, animation: String, speed: Float = 1.0) {
        self.threshold = threshold
        self.animation = animation
        self.speed = speed
    }

    /// Converts to the simulation layer entry type.
    var entry: BlendTree1DEntry {
        BlendTree1DEntry(animation, at: threshold, speed: speed)
    }
}

/// A node in a 2D blend tree (DSL representation).
/// Positioned at an (x, y) coordinate for directional blending.
public struct BlendNode2D: Sendable {
    /// X position in blend space.
    public let x: Float
    /// Y position in blend space.
    public let y: Float
    /// The animation clip name.
    public let animation: String
    /// Playback speed multiplier.
    public let speed: Float

    /// Creates a 2D blend node at the given position.
    public init(x: Float, y: Float, animation: String, speed: Float = 1.0) {
        self.x = x
        self.y = y
        self.animation = animation
        self.speed = speed
    }

    /// Converts to the simulation layer entry type.
    var entry: BlendTree2DEntry {
        BlendTree2DEntry(animation, x: x, y: y, speed: speed)
    }
}

// MARK: - Blend Tree Builders

/// Result builder for 1D blend tree nodes.
@resultBuilder
public struct BlendTree1DBuilder {
    public static func buildBlock(_ nodes: BlendNode...) -> [BlendNode] {
        nodes
    }

    public static func buildArray(_ components: [[BlendNode]]) -> [BlendNode] {
        components.flatMap { $0 }
    }

    public static func buildOptional(_ component: [BlendNode]?) -> [BlendNode] {
        component ?? []
    }

    public static func buildEither(first component: [BlendNode]) -> [BlendNode] {
        component
    }

    public static func buildEither(second component: [BlendNode]) -> [BlendNode] {
        component
    }

    public static func buildExpression(_ expression: BlendNode) -> [BlendNode] {
        [expression]
    }
}

/// Result builder for 2D blend tree nodes.
@resultBuilder
public struct BlendTree2DBuilder {
    public static func buildBlock(_ nodes: BlendNode2D...) -> [BlendNode2D] {
        nodes
    }

    public static func buildArray(_ components: [[BlendNode2D]]) -> [BlendNode2D] {
        components.flatMap { $0 }
    }

    public static func buildOptional(_ component: [BlendNode2D]?) -> [BlendNode2D] {
        component ?? []
    }

    public static func buildEither(first component: [BlendNode2D]) -> [BlendNode2D] {
        component
    }

    public static func buildEither(second component: [BlendNode2D]) -> [BlendNode2D] {
        component
    }

    public static func buildExpression(_ expression: BlendNode2D) -> [BlendNode2D] {
        [expression]
    }
}

// MARK: - Bone Mask Preset

/// DSL-level bone mask presets for common masking patterns.
/// These map to the simulation layer's BoneMask type.
public enum BoneMaskPreset: Sendable, Equatable {
    /// All bones are included.
    case fullBody
    /// Upper body (spine and above).
    case upperBody
    /// Lower body (hips and below).
    case lowerBody
    /// Left arm only.
    case leftArm
    /// Right arm only.
    case rightArm
    /// Head only.
    case head
    /// Custom list of bone names.
    case custom([String])

    /// Converts to simulation layer BoneMask.
    var simulationMask: BoneMask {
        switch self {
        case .fullBody:
            return .all
        case .upperBody:
            return .upperBody
        case .lowerBody:
            return .lowerBody
        case .leftArm:
            return .leftArm
        case .rightArm:
            return .rightArm
        case .head:
            return .head
        case .custom(let bones):
            return BoneMask(.include(bones: Set(bones)))
        }
    }
}

// MARK: - Animation Layer Element Protocol

/// Protocol for elements that can be added to an animation layer.
public protocol AnimationLayerElement: Sendable {
    /// The content this element provides for the layer.
    func layerContent() -> AnimationLayerContent
}

// MARK: - Layer Content Helpers

/// Wraps a state machine for use in a layer.
public struct LayerStateMachine: AnimationLayerElement, Sendable {
    private let definition: AnimationStateMachineDefinition

    public init(@StateMachineBuilder _ builder: () -> [StateMachineElement]) {
        var def = AnimationStateMachineDefinition()
        for element in builder() {
            element.apply(to: &def)
        }
        self.definition = def
    }

    /// Initialize with a pre-built definition.
    public init(definition: AnimationStateMachineDefinition) {
        self.definition = definition
    }

    public func layerContent() -> AnimationLayerContent {
        .stateMachine(definition)
    }
}

/// Wraps a 1D blend tree for use in a layer.
public struct LayerBlendTree1D: AnimationLayerElement, Sendable {
    private let tree: BlendTree1D

    public init(parameter: String, @BlendTree1DBuilder _ builder: () -> [BlendNode]) {
        self.tree = BlendTree1D(
            parameter: parameter,
            entries: builder().map { $0.entry }
        )
    }

    /// Initialize with a pre-built tree.
    public init(tree: BlendTree1D) {
        self.tree = tree
    }

    public func layerContent() -> AnimationLayerContent {
        .blendTree(.blend1D(tree))
    }
}

/// Wraps a 2D blend tree for use in a layer.
public struct LayerBlendTree2D: AnimationLayerElement, Sendable {
    private let tree: BlendTree2D

    public init(parameterX: String, parameterY: String, @BlendTree2DBuilder _ builder: () -> [BlendNode2D]) {
        self.tree = BlendTree2D(
            paramX: parameterX,
            paramY: parameterY,
            entries: builder().map { $0.entry }
        )
    }

    /// Initialize with a pre-built tree.
    public init(tree: BlendTree2D) {
        self.tree = tree
    }

    public func layerContent() -> AnimationLayerContent {
        .blendTree(.blend2D(tree))
    }
}

/// Wraps a single clip for use in a layer.
public struct LayerClip: AnimationLayerElement, Sendable {
    private let clipName: String
    private let loops: Bool
    private let speed: Float

    public init(_ clip: String, loops: Bool = true, speed: Float = 1.0) {
        self.clipName = clip
        self.loops = loops
        self.speed = speed
    }

    public func layerContent() -> AnimationLayerContent {
        .clip(clipID: AnimationClipID(rawValue: clipName), loops: loops, speed: speed)
    }
}

// MARK: - Animation Layer Builder

/// Result builder for animation layer content.
@resultBuilder
public struct AnimationLayerBuilder {
    public static func buildBlock(_ element: AnimationLayerElement) -> AnimationLayerElement {
        element
    }

    public static func buildExpression(_ expression: AnimationLayerElement) -> AnimationLayerElement {
        expression
    }
}

// MARK: - Animation Layer Configuration

/// Configuration for an animation layer in the DSL.
public struct AnimationLayerConfiguration: Sendable, Equatable {
    /// Layer name/ID.
    public let name: String
    /// Bone mask for this layer.
    public let mask: BoneMaskPreset
    /// Blend mode.
    public let blendMode: LayerBlendMode
    /// Default weight.
    public let weight: Float
    /// The content (stored as the simulation type).
    public let content: AnimationLayerContent

    public init(
        name: String,
        mask: BoneMaskPreset = .fullBody,
        blendMode: LayerBlendMode = .override,
        weight: Float = 1.0,
        content: AnimationLayerContent
    ) {
        self.name = name
        self.mask = mask
        self.blendMode = blendMode
        self.weight = weight
        self.content = content
    }

    /// Converts to simulation layer definition.
    var definition: AnimationLayerDefinition {
        AnimationLayerDefinition(
            id: AnimationLayerID(rawValue: name),
            content: content,
            blendMode: blendMode,
            mask: mask.simulationMask,
            defaultWeight: weight
        )
    }
}

// MARK: - Additive Animation Configuration

/// Configuration for an additive animation layer.
public struct AdditiveAnimationConfiguration: Sendable, Equatable {
    /// The animation clip name.
    public let clipName: String
    /// Weight for the additive layer.
    public let weight: Float
    /// Bone mask for selective application.
    public let mask: BoneMaskPreset
    /// Whether the animation loops.
    public let loops: Bool

    public init(
        clipName: String,
        weight: Float = 1.0,
        mask: BoneMaskPreset = .fullBody,
        loops: Bool = true
    ) {
        self.clipName = clipName
        self.weight = weight
        self.mask = mask
        self.loops = loops
    }

    /// Converts to an animation layer definition.
    var layerDefinition: AnimationLayerDefinition {
        AnimationLayerDefinition(
            "additive_\(clipName)",
            clip: clipName,
            loops: loops,
            blendMode: .additive,
            mask: mask.simulationMask,
            weight: weight
        )
    }
}

// MARK: - Animation Parameter Binding Source

/// Sources for automatic animation parameter binding.
/// Parameters can be bound to entity state properties and updated each tick.
public enum AnimationParameterBindingSource: Sendable, Equatable, Codable, Hashable {
    // MARK: - Velocity-based

    /// Magnitude of the linear velocity vector.
    case velocityMagnitude

    /// X component of linear velocity.
    case velocityX

    /// Y component of linear velocity (vertical).
    case velocityY

    /// Z component of linear velocity.
    case velocityZ

    /// Horizontal velocity magnitude: sqrt(vx^2 + vz^2).
    case velocityHorizontalMagnitude

    // MARK: - Input-based (from CharacterController)

    /// X component of movement input (-1 to 1).
    case inputX

    /// Y component of movement input (-1 to 1).
    case inputY

    /// Magnitude of input vector (0 to 1).
    case inputMagnitude

    // MARK: - Ground State

    /// Whether entity is grounded (0.0 or 1.0).
    case isGrounded

    // MARK: - Custom Attribute

    /// Read from a custom entity attribute by name.
    case attribute(String)
}

// MARK: - Parameter Binding

/// Binding configuration for animation parameters.
/// Supports both static initial values and dynamic bindings to entity state.
public struct AnimationParameterBinding: Sendable, Equatable {
    /// The parameter name.
    public let name: String

    /// The binding value type.
    public enum Value: Sendable, Equatable {
        /// Static initial value.
        case initial(AnimationParameterValue)

        /// Dynamic binding to entity state.
        /// - Parameters:
        ///   - source: What property to read from
        ///   - scale: Multiplier applied to raw value (default 1.0)
        ///   - offset: Added after scaling (default 0.0)
        case bound(source: AnimationParameterBindingSource, scale: Float, offset: Float)
    }

    /// The value configuration.
    public let value: Value

    // MARK: - Static Value Initializers

    public init(name: String, value: Float) {
        self.name = name
        self.value = .initial(.float(value))
    }

    public init(name: String, value: Bool) {
        self.name = name
        self.value = .initial(.bool(value))
    }

    public init(name: String, value: Int) {
        self.name = name
        self.value = .initial(.int(value))
    }

    // MARK: - Bound Value Initializer

    /// Create a binding to an entity state property.
    /// - Parameters:
    ///   - name: Parameter name
    ///   - source: Entity property to bind to
    ///   - scale: Multiplier for the raw value (e.g., 0.1 to convert 10 m/s to 1.0)
    ///   - offset: Value added after scaling
    public init(name: String, boundTo source: AnimationParameterBindingSource, scale: Float = 1.0, offset: Float = 0.0) {
        self.name = name
        self.value = .bound(source: source, scale: scale, offset: offset)
    }

    /// Whether this binding reads from entity state (vs static value).
    public var isBound: Bool {
        if case .bound = value { return true }
        return false
    }

    /// The initial parameter value for static bindings, nil for dynamic bindings.
    public var initialValue: AnimationParameterValue? {
        if case .initial(let v) = value { return v }
        return nil
    }
}

// MARK: - Extended Animation Modifiers Storage

/// Extended storage for advanced animation modifiers.
extension AnimationModifiers {
    /// Creates a layered animation system from the stored configuration.
    public func createLayeredSystem() -> LayeredAnimationSystem? {
        guard let layers = advancedLayers, !layers.isEmpty else { return nil }

        var system = LayeredAnimationSystem()

        // Set initial parameters
        if let params = initialParameters {
            system.parameters = params
        }

        // Add layers
        for config in layers {
            system.addLayer(config.definition)
        }

        // Add additive animations as layers
        if let additives = additiveAnimations {
            for additive in additives {
                system.addLayer(additive.layerDefinition)
            }
        }

        return system
    }
}

// MARK: - Advanced Animation Modifiers Storage

/// Storage for advanced animation features (blend trees, layers).
public struct AdvancedAnimationStorage: Sendable, Equatable {
    /// 1D blend tree configuration.
    public var blendTree1D: BlendTree1D?

    /// 2D blend tree configuration.
    public var blendTree2D: BlendTree2D?

    /// Animation layers.
    public var layers: [AnimationLayerConfiguration] = []

    /// Additive animations.
    public var additiveAnimations: [AdditiveAnimationConfiguration] = []

    /// Parameter bindings.
    public var parameterBindings: [AnimationParameterBinding] = []

    public init() {}
}

// Add advanced storage accessors to AnimationModifiers
extension AnimationModifiers {
    /// Advanced animation configurations (blend trees, layers).
    public var advancedLayers: [AnimationLayerConfiguration]? {
        get { _advanced?.layers }
        set {
            if _advanced == nil { _advanced = AdvancedAnimationStorage() }
            _advanced?.layers = newValue ?? []
        }
    }

    /// Additive animation configurations.
    public var additiveAnimations: [AdditiveAnimationConfiguration]? {
        get { _advanced?.additiveAnimations }
        set {
            if _advanced == nil { _advanced = AdvancedAnimationStorage() }
            _advanced?.additiveAnimations = newValue ?? []
        }
    }

    /// 1D blend tree.
    public var blendTree1D: BlendTree1D? {
        get { _advanced?.blendTree1D }
        set {
            if _advanced == nil { _advanced = AdvancedAnimationStorage() }
            _advanced?.blendTree1D = newValue
        }
    }

    /// 2D blend tree.
    public var blendTree2D: BlendTree2D? {
        get { _advanced?.blendTree2D }
        set {
            if _advanced == nil { _advanced = AdvancedAnimationStorage() }
            _advanced?.blendTree2D = newValue
        }
    }

    /// Parameter bindings.
    public var parameterBindings: [AnimationParameterBinding]? {
        get { _advanced?.parameterBindings }
        set {
            if _advanced == nil { _advanced = AdvancedAnimationStorage() }
            _advanced?.parameterBindings = newValue ?? []
        }
    }
}

// MARK: - Entity Modifier Extensions

extension EntityModifiable {
    // MARK: - 1D Blend Tree

    /// Add a 1D blend tree that interpolates animations based on a single parameter.
    ///
    /// Example (walk/run based on speed):
    /// ```swift
    /// Model(named: "character")
    ///     .blendTree1D(parameter: "speed") {
    ///         BlendNode(threshold: 0.0, animation: "idle")
    ///         BlendNode(threshold: 0.5, animation: "walk")
    ///         BlendNode(threshold: 1.0, animation: "run")
    ///     }
    /// ```
    public func blendTree1D(
        parameter: String,
        @BlendTree1DBuilder _ builder: () -> [BlendNode]
    ) -> Self {
        let nodes = builder()
        let tree = BlendTree1D(
            parameter: parameter,
            entries: nodes.map { $0.entry }
        )

        return withDescriptor { descriptor in
            ensureAnimationModifiers(&descriptor)
            descriptor.modifiers.animation?.blendTree1D = tree
        }
    }

    // MARK: - 2D Blend Tree

    /// Add a 2D blend tree that interpolates animations based on two parameters.
    ///
    /// Example (8-directional movement):
    /// ```swift
    /// Model(named: "character")
    ///     .blendTree2D(parameterX: "moveX", parameterY: "moveY") {
    ///         BlendNode2D(x: 0, y: 0, animation: "idle")
    ///         BlendNode2D(x: 0, y: 1, animation: "forward")
    ///         BlendNode2D(x: 0, y: -1, animation: "backward")
    ///         BlendNode2D(x: -1, y: 0, animation: "strafeLeft")
    ///         BlendNode2D(x: 1, y: 0, animation: "strafeRight")
    ///     }
    /// ```
    public func blendTree2D(
        parameterX: String,
        parameterY: String,
        @BlendTree2DBuilder _ builder: () -> [BlendNode2D]
    ) -> Self {
        let nodes = builder()
        let tree = BlendTree2D(
            paramX: parameterX,
            paramY: parameterY,
            entries: nodes.map { $0.entry }
        )

        return withDescriptor { descriptor in
            ensureAnimationModifiers(&descriptor)
            descriptor.modifiers.animation?.blendTree2D = tree
        }
    }

    // MARK: - Animation Layers

    /// Add an animation layer with custom content.
    ///
    /// Example (multi-layer animation):
    /// ```swift
    /// Model(named: "character")
    ///     .animationLayer("base") {
    ///         LayerStateMachine {
    ///             AnimState("idle", clip: "idle")
    ///             AnimState("walk", clip: "walk")
    ///             AnimTransition(from: "idle", to: "walk")
    ///                 .when("isMoving", equals: true)
    ///         }
    ///     }
    ///     .animationLayer("upper", mask: .upperBody, blendMode: .override) {
    ///         LayerStateMachine {
    ///             AnimState("none", clip: "empty")
    ///             AnimState("wave", clip: "wave")
    ///             AnimTransition(from: "none", to: "wave")
    ///                 .whenTrigger("wave")
    ///         }
    ///     }
    /// ```
    public func animationLayer(
        _ name: String,
        mask: BoneMaskPreset = .fullBody,
        blendMode: LayerBlendMode = .override,
        weight: Float = 1.0,
        @AnimationLayerBuilder _ builder: () -> AnimationLayerElement
    ) -> Self {
        let element = builder()
        let content = element.layerContent()
        let config = AnimationLayerConfiguration(
            name: name,
            mask: mask,
            blendMode: blendMode,
            weight: weight,
            content: content
        )

        return withDescriptor { descriptor in
            ensureAnimationModifiers(&descriptor)
            if descriptor.modifiers.animation?.advancedLayers == nil {
                descriptor.modifiers.animation?.advancedLayers = []
            }
            descriptor.modifiers.animation?.advancedLayers?.append(config)
        }
    }

    // MARK: - Bone Mask (shorthand)

    /// Apply a bone mask to the most recently added layer.
    /// This is a convenience modifier for chaining after `.animationLayer()`.
    public func boneMask(_ mask: BoneMaskPreset) -> Self {
        withDescriptor { descriptor in
            guard var layers = descriptor.modifiers.animation?.advancedLayers,
                  !layers.isEmpty else { return }

            var lastLayer = layers.removeLast()
            lastLayer = AnimationLayerConfiguration(
                name: lastLayer.name,
                mask: mask,
                blendMode: lastLayer.blendMode,
                weight: lastLayer.weight,
                content: lastLayer.content
            )
            layers.append(lastLayer)
            descriptor.modifiers.animation?.advancedLayers = layers
        }
    }

    // MARK: - Animation Parameters

    /// Set an initial float animation parameter.
    ///
    /// Example:
    /// ```swift
    /// Model(named: "character")
    ///     .blendTree1D(parameter: "speed") { ... }
    ///     .animationParameter("speed", value: 0.0)
    /// ```
    public func animationParameter(_ name: String, value: Float) -> Self {
        withDescriptor { descriptor in
            ensureAnimationModifiers(&descriptor)
            if descriptor.modifiers.animation?.initialParameters == nil {
                descriptor.modifiers.animation?.initialParameters = AnimationParameters()
            }
            descriptor.modifiers.animation?.initialParameters?.setFloat(name, value)
        }
    }

    /// Set an initial boolean animation parameter.
    public func animationParameter(_ name: String, value: Bool) -> Self {
        withDescriptor { descriptor in
            ensureAnimationModifiers(&descriptor)
            if descriptor.modifiers.animation?.initialParameters == nil {
                descriptor.modifiers.animation?.initialParameters = AnimationParameters()
            }
            descriptor.modifiers.animation?.initialParameters?.setBool(name, value)
        }
    }

    /// Set an initial integer animation parameter.
    public func animationParameter(_ name: String, value: Int) -> Self {
        withDescriptor { descriptor in
            ensureAnimationModifiers(&descriptor)
            if descriptor.modifiers.animation?.initialParameters == nil {
                descriptor.modifiers.animation?.initialParameters = AnimationParameters()
            }
            descriptor.modifiers.animation?.initialParameters?.setInt(name, value)
        }
    }

    /// Bind an animation parameter to an entity state property.
    /// The parameter will be automatically updated each tick based on the entity's state.
    ///
    /// Example (bind speed to velocity for locomotion blend tree):
    /// ```swift
    /// Model(named: "character")
    ///     .blendTree1D(parameter: "speed") {
    ///         BlendNode(threshold: 0.0, animation: "idle")
    ///         BlendNode(threshold: 0.5, animation: "walk")
    ///         BlendNode(threshold: 1.0, animation: "run")
    ///     }
    ///     .animationParameter("speed", boundTo: .velocityHorizontalMagnitude, scale: 0.1)
    /// ```
    ///
    /// - Parameters:
    ///   - name: The parameter name (must match blend tree or state machine parameter)
    ///   - source: What entity property to read from
    ///   - scale: Multiplier for the raw value (default 1.0). Use to normalize velocity, e.g., 0.1 converts 10 m/s to 1.0
    ///   - offset: Value added after scaling (default 0.0)
    public func animationParameter(
        _ name: String,
        boundTo source: AnimationParameterBindingSource,
        scale: Float = 1.0,
        offset: Float = 0.0
    ) -> Self {
        let binding = AnimationParameterBinding(name: name, boundTo: source, scale: scale, offset: offset)

        return withDescriptor { descriptor in
            ensureAnimationModifiers(&descriptor)
            if descriptor.modifiers.animation?.parameterBindings == nil {
                descriptor.modifiers.animation?.parameterBindings = []
            }
            descriptor.modifiers.animation?.parameterBindings?.append(binding)
        }
    }

    // MARK: - Additive Animation

    /// Add an additive animation layer (e.g., breathing, hit reactions).
    ///
    /// Example:
    /// ```swift
    /// Model(named: "character")
    ///     .animationStateMachine { ... }
    ///     .additiveAnimation("breathing", weight: 0.5)
    /// ```
    public func additiveAnimation(
        _ clipName: String,
        weight: Float = 1.0,
        mask: BoneMaskPreset = .fullBody,
        loops: Bool = true
    ) -> Self {
        let config = AdditiveAnimationConfiguration(
            clipName: clipName,
            weight: weight,
            mask: mask,
            loops: loops
        )

        return withDescriptor { descriptor in
            ensureAnimationModifiers(&descriptor)
            if descriptor.modifiers.animation?.additiveAnimations == nil {
                descriptor.modifiers.animation?.additiveAnimations = []
            }
            descriptor.modifiers.animation?.additiveAnimations?.append(config)
        }
    }
}

private func ensureAnimationModifiers(_ descriptor: inout EntityDescriptor) {
    if descriptor.modifiers.animation == nil {
        descriptor.modifiers.animation = AnimationModifiers()
    }
}
