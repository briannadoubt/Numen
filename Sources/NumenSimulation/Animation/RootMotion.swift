import Foundation
import NumenCore

// MARK: - Root Motion Configuration

/// Configuration for how root motion is extracted and applied.
@frozen
public struct RootMotionConfiguration: Sendable, Codable, Hashable {
    /// Whether root motion translation is enabled.
    public var translationEnabled: Bool

    /// Whether root motion rotation is enabled.
    public var rotationEnabled: Bool

    /// Blend factor between physics and root motion (0 = physics, 1 = root motion).
    public var blendFactor: Float

    /// Name of the root bone to extract motion from.
    /// If nil, uses the first bone in the skeleton (typically "root" or "hips").
    public var rootBoneName: String?

    /// Whether to reset root bone position after extracting motion.
    /// When true, the root bone stays at origin in the pose.
    public var resetRootBone: Bool

    public init(
        translationEnabled: Bool = true,
        rotationEnabled: Bool = true,
        blendFactor: Float = 1.0,
        rootBoneName: String? = nil,
        resetRootBone: Bool = true
    ) {
        self.translationEnabled = translationEnabled
        self.rotationEnabled = rotationEnabled
        self.blendFactor = SimMath.clamp01(blendFactor)
        self.rootBoneName = rootBoneName
        self.resetRootBone = resetRootBone
    }

    /// Creates a configuration with only translation enabled.
    public static func translationOnly(blend: Float = 1.0) -> RootMotionConfiguration {
        RootMotionConfiguration(
            translationEnabled: true,
            rotationEnabled: false,
            blendFactor: blend
        )
    }

    /// Creates a configuration with only rotation enabled.
    public static func rotationOnly(blend: Float = 1.0) -> RootMotionConfiguration {
        RootMotionConfiguration(
            translationEnabled: false,
            rotationEnabled: true,
            blendFactor: blend
        )
    }

    /// Configuration with root motion disabled.
    public static let disabled = RootMotionConfiguration(
        translationEnabled: false,
        rotationEnabled: false,
        blendFactor: 0
    )

    /// Configuration with full root motion enabled.
    public static let full = RootMotionConfiguration(
        translationEnabled: true,
        rotationEnabled: true,
        blendFactor: 1.0
    )
}

// MARK: - Root Motion Delta

/// Represents the change in position and rotation extracted from one animation frame.
@frozen
public struct RootMotionDelta: Sendable, Codable, Hashable {
    /// Position delta in animation-local space.
    public var translation: SimVec3

    /// Rotation delta as a quaternion.
    public var rotation: SimQuaternion

    public init(
        translation: SimVec3 = .zero,
        rotation: SimQuaternion = .identity
    ) {
        self.translation = translation
        self.rotation = rotation
    }

    /// Zero delta (no motion).
    public static let zero = RootMotionDelta()

    /// Combines two deltas by adding translation and composing rotation.
    public func combined(with other: RootMotionDelta) -> RootMotionDelta {
        RootMotionDelta(
            translation: translation + other.translation,
            rotation: rotation * other.rotation
        )
    }

    /// Scales the delta by a factor (useful for blending).
    public func scaled(by factor: Float) -> RootMotionDelta {
        RootMotionDelta(
            translation: translation * factor,
            rotation: SimQuaternion.identity.slerp(to: rotation, t: factor)
        )
    }

    /// Transforms the delta from animation-local space to world space.
    /// - Parameter entityRotation: The entity's current world rotation (yaw).
    /// - Returns: Delta transformed to world space.
    public func transformedToWorld(entityYaw: Float) -> RootMotionDelta {
        // Rotate the translation by the entity's yaw
        let cosYaw = cos(entityYaw)
        let sinYaw = sin(entityYaw)

        let worldTranslation = SimVec3(
            x: translation.x * cosYaw - translation.z * sinYaw,
            y: translation.y,
            z: translation.x * sinYaw + translation.z * cosYaw
        )

        // The rotation delta is relative, so it can be applied directly
        // (it represents how much to rotate, not absolute orientation)
        return RootMotionDelta(
            translation: worldTranslation,
            rotation: rotation
        )
    }
}

// MARK: - Root Motion State

/// Runtime state for tracking root motion extraction.
@frozen
public struct RootMotionState: Sendable, Codable, Hashable {
    /// Configuration for root motion.
    public var configuration: RootMotionConfiguration

    /// Previous animation time (for computing delta).
    public var previousTime: Float

    /// Previous root position (for computing delta).
    public var previousRootPosition: SimVec3

    /// Previous root rotation (for computing delta).
    public var previousRootRotation: SimQuaternion

    /// Accumulated delta for this tick (before world transform).
    public var accumulatedDelta: RootMotionDelta

    /// Whether root motion has been initialized this animation.
    public var isInitialized: Bool

    /// The clip ID that was last used for extraction.
    /// When clip changes, state needs to reinitialize.
    public var lastClipID: AnimationClipID?

    public init(
        configuration: RootMotionConfiguration = .full,
        previousTime: Float = 0,
        previousRootPosition: SimVec3 = .zero,
        previousRootRotation: SimQuaternion = .identity,
        accumulatedDelta: RootMotionDelta = .zero,
        isInitialized: Bool = false,
        lastClipID: AnimationClipID? = nil
    ) {
        self.configuration = configuration
        self.previousTime = previousTime
        self.previousRootPosition = previousRootPosition
        self.previousRootRotation = previousRootRotation
        self.accumulatedDelta = accumulatedDelta
        self.isInitialized = isInitialized
        self.lastClipID = lastClipID
    }

    /// Resets the accumulated delta (call after applying to entity).
    public mutating func clearAccumulatedDelta() {
        accumulatedDelta = .zero
    }

    /// Reinitialize state for a new clip.
    public mutating func reinitialize() {
        isInitialized = false
        accumulatedDelta = .zero
    }
}

// MARK: - Root Motion Extraction

/// Extracts root motion delta from animation playback.
public enum RootMotionExtractor {
    /// Extracts root motion delta from the current animation state.
    ///
    /// - Parameters:
    ///   - state: The root motion state to update.
    ///   - currentTime: Current animation time.
    ///   - clip: The animation clip being played.
    ///   - skeleton: The skeleton for bone lookup.
    ///   - looped: Whether the animation looped this frame.
    /// - Returns: The extracted root motion delta.
    public static func extractDelta(
        state: inout RootMotionState,
        currentTime: Float,
        clip: AnimationClip,
        skeleton: Skeleton,
        looped: Bool = false
    ) -> RootMotionDelta {
        // Check if we need to reinitialize (clip changed)
        if state.lastClipID != clip.id {
            state.reinitialize()
            state.lastClipID = clip.id
        }

        // Find root bone
        let rootBoneName = state.configuration.rootBoneName ?? "root"
        guard let rootCurve = clip.curves[rootBoneName] ?? clip.curves.values.first else {
            return .zero
        }

        // Get current root transform
        let currentPosition = rootCurve.evaluatePosition(at: currentTime)
        let currentRotation = rootCurve.evaluateRotation(at: currentTime)

        // Initialize if needed
        if !state.isInitialized {
            state.previousTime = currentTime
            state.previousRootPosition = currentPosition
            state.previousRootRotation = currentRotation
            state.isInitialized = true
            return .zero
        }

        // Calculate delta
        var delta = RootMotionDelta.zero

        if state.configuration.translationEnabled {
            if looped {
                // Handle loop: motion from previous to end + start to current
                let endPosition = rootCurve.evaluatePosition(at: clip.duration)
                let startPosition = rootCurve.evaluatePosition(at: 0)
                let toEnd = endPosition - state.previousRootPosition
                let fromStart = currentPosition - startPosition
                delta.translation = toEnd + fromStart
            } else {
                delta.translation = currentPosition - state.previousRootPosition
            }
        }

        if state.configuration.rotationEnabled {
            if looped {
                // Handle loop: rotation from previous to end + start to current
                let endRotation = rootCurve.evaluateRotation(at: clip.duration)
                let startRotation = rootCurve.evaluateRotation(at: 0)
                let toEnd = state.previousRootRotation.inverse * endRotation
                let fromStart = startRotation.inverse * currentRotation
                delta.rotation = toEnd * fromStart
            } else {
                delta.rotation = state.previousRootRotation.inverse * currentRotation
            }
        }

        // Update state for next frame
        state.previousTime = currentTime
        state.previousRootPosition = currentPosition
        state.previousRootRotation = currentRotation

        // Accumulate delta
        state.accumulatedDelta = state.accumulatedDelta.combined(with: delta)

        return delta
    }

    /// Extracts root motion from a blend tree evaluation.
    ///
    /// For blend trees, we sample the blended root position/rotation and compute delta.
    public static func extractDeltaFromPose(
        state: inout RootMotionState,
        pose: Pose,
        rootBoneIndex: Int,
        looped: Bool = false
    ) -> RootMotionDelta {
        guard rootBoneIndex >= 0 && rootBoneIndex < pose.boneCount else {
            return .zero
        }

        let rootTransform = pose.boneTransforms[rootBoneIndex]
        let currentPosition = rootTransform.position
        let currentRotation = rootTransform.rotation

        // Initialize if needed
        if !state.isInitialized {
            state.previousRootPosition = currentPosition
            state.previousRootRotation = currentRotation
            state.isInitialized = true
            return .zero
        }

        var delta = RootMotionDelta.zero

        if state.configuration.translationEnabled {
            delta.translation = currentPosition - state.previousRootPosition
        }

        if state.configuration.rotationEnabled {
            delta.rotation = state.previousRootRotation.inverse * currentRotation
        }

        // Update state
        state.previousRootPosition = currentPosition
        state.previousRootRotation = currentRotation
        state.accumulatedDelta = state.accumulatedDelta.combined(with: delta)

        return delta
    }
}

// MARK: - Root Motion Component

/// Component that handles root motion for an entity.
@frozen
public struct RootMotionComponent: Sendable, Codable, Hashable {
    /// Root motion state.
    public var state: RootMotionState

    /// The world-space delta to apply this tick.
    public var worldDelta: RootMotionDelta

    /// Whether root motion was extracted this tick.
    public var hasMotionThisTick: Bool

    public init(
        configuration: RootMotionConfiguration = .full
    ) {
        self.state = RootMotionState(configuration: configuration)
        self.worldDelta = .zero
        self.hasMotionThisTick = false
    }

    /// Updates root motion from animation player state.
    ///
    /// - Parameters:
    ///   - player: The animation player.
    ///   - skeleton: The skeleton.
    ///   - entityYaw: Current entity yaw rotation.
    ///   - clipRegistry: Registry for looking up clips.
    /// - Returns: World-space delta to apply.
    public mutating func update(
        player: AnimationPlayer,
        skeleton: Skeleton,
        entityYaw: Float,
        clipRegistry: AnimationClipRegistry = .shared
    ) -> RootMotionDelta {
        worldDelta = .zero
        hasMotionThisTick = false

        guard state.configuration.translationEnabled || state.configuration.rotationEnabled else {
            return .zero
        }

        guard let clipID = player.baseLayer.clipID,
              let clip = clipRegistry.clip(id: clipID),
              player.baseLayer.state == .playing else {
            return .zero
        }

        let currentTime = player.baseLayer.currentTime

        // Detect if animation looped
        let looped = state.isInitialized && currentTime < state.previousTime

        // Extract delta
        let localDelta = RootMotionExtractor.extractDelta(
            state: &state,
            currentTime: currentTime,
            clip: clip,
            skeleton: skeleton,
            looped: looped
        )

        // Transform to world space
        worldDelta = localDelta.transformedToWorld(entityYaw: entityYaw)

        // Apply blend factor
        if state.configuration.blendFactor < 1.0 {
            worldDelta = worldDelta.scaled(by: state.configuration.blendFactor)
        }

        hasMotionThisTick = true
        return worldDelta
    }

    /// Applies root motion to a position.
    public func applyToPosition(_ position: SimVec3) -> SimVec3 {
        position + worldDelta.translation
    }

    /// Applies root motion to a yaw angle.
    public func applyToYaw(_ yaw: Float) -> Float {
        // Extract yaw from rotation delta
        let rotationYaw = worldDelta.rotation.yaw
        return yaw + rotationYaw
    }

    /// Interpolates between two root motion states.
    public func interpolated(to other: RootMotionComponent, t: Float) -> RootMotionComponent {
        let clamped = SimMath.clamp01(t)
        var result = self
        result.worldDelta = RootMotionDelta(
            translation: worldDelta.translation.lerp(to: other.worldDelta.translation, t: clamped),
            rotation: worldDelta.rotation.slerp(to: other.worldDelta.rotation, t: clamped)
        )
        result.hasMotionThisTick = clamped < 0.5 ? hasMotionThisTick : other.hasMotionThisTick
        return result
    }
}

// MARK: - SimulationComponent Conformance

extension RootMotionComponent: SimulationComponent {
    public static var identifier: ComponentIdentifier {
        ComponentIdentifier(rawValue: "numen.animation.rootMotion")
    }
}

// MARK: - SimQuaternion Yaw Extension

extension SimQuaternion {
    /// Extracts the yaw (Y-axis rotation) from this quaternion.
    public var yaw: Float {
        // Convert to euler angles and extract Y rotation
        let sinYaw = 2.0 * (w * y + x * z)
        let cosYaw = 1.0 - 2.0 * (y * y + x * x)
        return atan2(sinYaw, cosYaw)
    }
}
