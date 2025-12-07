import Foundation

/// Unique identifier for an animation clip asset.
@frozen
public struct AnimationClipID: Sendable, Hashable, Codable, ExpressibleByStringLiteral {
    public typealias StringLiteralType = String

    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public init(stringLiteral value: StringLiteralType) {
        self.init(rawValue: value)
    }
}

/// Defines how an animation loops when it reaches its end.
@frozen
public enum AnimationLoopMode: String, Sendable, Codable, Hashable {
    /// Play once and stop at the last frame.
    case once

    /// Loop from the beginning when reaching the end.
    case loop

    /// Play forward, then backward, then forward again (ping-pong).
    case pingPong
}

/// Defines the interpolation method between keyframes.
@frozen
public enum KeyframeInterpolation: String, Sendable, Codable, Hashable {
    /// No interpolation; jump to the next keyframe value.
    case step

    /// Linear interpolation between keyframes.
    case linear

    /// Cubic interpolation for smoother motion (requires tangent data).
    case cubic
}

/// A keyframe for a 3D vector value (position or scale).
@frozen
public struct VectorKeyframe: Sendable, Codable, Hashable {
    /// Time of this keyframe in seconds.
    public let time: Float

    /// Value at this keyframe.
    public let value: SimVec3

    /// Incoming tangent for cubic interpolation.
    public var inTangent: SimVec3

    /// Outgoing tangent for cubic interpolation.
    public var outTangent: SimVec3

    public init(
        time: Float,
        value: SimVec3,
        inTangent: SimVec3 = .zero,
        outTangent: SimVec3 = .zero
    ) {
        self.time = time
        self.value = value
        self.inTangent = inTangent
        self.outTangent = outTangent
    }
}

/// A keyframe for a quaternion rotation value.
@frozen
public struct RotationKeyframe: Sendable, Codable, Hashable {
    /// Time of this keyframe in seconds.
    public let time: Float

    /// Rotation value at this keyframe.
    public let value: SimQuaternion

    public init(time: Float, value: SimQuaternion) {
        self.time = time
        self.value = value
    }
}

/// Animation curve for a single bone, containing position, rotation, and scale tracks.
@frozen
public struct BoneCurve: Sendable, Codable, Hashable {
    /// Position keyframes over time.
    public var positionKeys: [VectorKeyframe]

    /// Rotation keyframes over time.
    public var rotationKeys: [RotationKeyframe]

    /// Scale keyframes over time.
    public var scaleKeys: [VectorKeyframe]

    /// Interpolation mode for position.
    public var positionInterpolation: KeyframeInterpolation

    /// Interpolation mode for rotation.
    public var rotationInterpolation: KeyframeInterpolation

    /// Interpolation mode for scale.
    public var scaleInterpolation: KeyframeInterpolation

    public init(
        positionKeys: [VectorKeyframe] = [],
        rotationKeys: [RotationKeyframe] = [],
        scaleKeys: [VectorKeyframe] = [],
        positionInterpolation: KeyframeInterpolation = .linear,
        rotationInterpolation: KeyframeInterpolation = .linear,
        scaleInterpolation: KeyframeInterpolation = .linear
    ) {
        self.positionKeys = positionKeys
        self.rotationKeys = rotationKeys
        self.scaleKeys = scaleKeys
        self.positionInterpolation = positionInterpolation
        self.rotationInterpolation = rotationInterpolation
        self.scaleInterpolation = scaleInterpolation
    }

    /// Evaluates the bone transform at a specific time.
    public func evaluate(at time: Float) -> BoneTransform {
        BoneTransform(
            position: evaluatePosition(at: time),
            rotation: evaluateRotation(at: time),
            scale: evaluateScale(at: time)
        )
    }

    /// Evaluates position at a specific time.
    public func evaluatePosition(at time: Float) -> SimVec3 {
        evaluateVector(keys: positionKeys, at: time, interpolation: positionInterpolation, defaultValue: .zero)
    }

    /// Evaluates rotation at a specific time.
    public func evaluateRotation(at time: Float) -> SimQuaternion {
        guard !rotationKeys.isEmpty else { return .identity }

        // Find surrounding keyframes
        var prevIndex = 0
        var nextIndex = 0

        for (index, key) in rotationKeys.enumerated() {
            if key.time <= time {
                prevIndex = index
            }
            if key.time >= time {
                nextIndex = index
                break
            }
            nextIndex = index
        }

        let prevKey = rotationKeys[prevIndex]
        let nextKey = rotationKeys[nextIndex]

        if prevIndex == nextIndex || rotationInterpolation == .step {
            return prevKey.value
        }

        let t = (time - prevKey.time) / (nextKey.time - prevKey.time)
        return prevKey.value.slerp(to: nextKey.value, t: t)
    }

    /// Evaluates scale at a specific time.
    public func evaluateScale(at time: Float) -> SimVec3 {
        evaluateVector(keys: scaleKeys, at: time, interpolation: scaleInterpolation, defaultValue: .one)
    }

    private func evaluateVector(
        keys: [VectorKeyframe],
        at time: Float,
        interpolation: KeyframeInterpolation,
        defaultValue: SimVec3
    ) -> SimVec3 {
        guard !keys.isEmpty else { return defaultValue }

        // Find surrounding keyframes
        var prevIndex = 0
        var nextIndex = 0

        for (index, key) in keys.enumerated() {
            if key.time <= time {
                prevIndex = index
            }
            if key.time >= time {
                nextIndex = index
                break
            }
            nextIndex = index
        }

        let prevKey = keys[prevIndex]
        let nextKey = keys[nextIndex]

        if prevIndex == nextIndex {
            return prevKey.value
        }

        switch interpolation {
        case .step:
            return prevKey.value

        case .linear:
            let t = (time - prevKey.time) / (nextKey.time - prevKey.time)
            return prevKey.value.lerp(to: nextKey.value, t: t)

        case .cubic:
            let t = (time - prevKey.time) / (nextKey.time - prevKey.time)
            return cubicInterpolate(
                p0: prevKey.value,
                p1: nextKey.value,
                m0: prevKey.outTangent,
                m1: nextKey.inTangent,
                t: t
            )
        }
    }

    private func cubicInterpolate(
        p0: SimVec3,
        p1: SimVec3,
        m0: SimVec3,
        m1: SimVec3,
        t: Float
    ) -> SimVec3 {
        let t2 = t * t
        let t3 = t2 * t

        // Hermite basis functions
        let h00 = 2 * t3 - 3 * t2 + 1
        let h10 = t3 - 2 * t2 + t
        let h01 = -2 * t3 + 3 * t2
        let h11 = t3 - t2

        return p0 * h00 + m0 * h10 + p1 * h01 + m1 * h11
    }
}

/// An animation event that fires at a specific time during playback.
@frozen
public struct AnimationEvent: Sendable, Codable, Hashable {
    /// Time at which this event fires (in seconds).
    public let time: Float

    /// Name of the event (e.g., "footstep_left", "swing_start").
    public let name: String

    /// Optional string parameter for the event.
    public var stringParameter: String?

    /// Optional float parameter for the event.
    public var floatParameter: Float?

    public init(
        time: Float,
        name: String,
        stringParameter: String? = nil,
        floatParameter: Float? = nil
    ) {
        self.time = time
        self.name = name
        self.stringParameter = stringParameter
        self.floatParameter = floatParameter
    }
}

/// A complete animation clip containing curves for multiple bones.
@frozen
public struct AnimationClip: Sendable, Codable, Hashable {
    /// Unique identifier for this clip.
    public let id: AnimationClipID

    /// Human-readable name of the animation.
    public let name: String

    /// Duration of the animation in seconds.
    public let duration: Float

    /// Bone curves keyed by bone name.
    public var curves: [String: BoneCurve]

    /// Events that fire during playback.
    public var events: [AnimationEvent]

    /// Default loop mode for this clip.
    public var defaultLoopMode: AnimationLoopMode

    public init(
        id: AnimationClipID,
        name: String,
        duration: Float,
        curves: [String: BoneCurve] = [:],
        events: [AnimationEvent] = [],
        defaultLoopMode: AnimationLoopMode = .loop
    ) {
        precondition(duration > 0, "Animation duration must be positive")
        self.id = id
        self.name = name
        self.duration = duration
        self.curves = curves
        self.events = events.sorted { $0.time < $1.time }
        self.defaultLoopMode = defaultLoopMode
    }

    /// Evaluates the animation at a specific time, returning a pose.
    ///
    /// The skeleton is needed to map bone names to indices.
    public func evaluate(at time: Float, skeleton: Skeleton) -> Pose {
        var transforms = skeleton.bones.map { $0.bindPose }

        for (boneName, curve) in curves {
            guard let boneIndex = skeleton.boneIndex(named: boneName) else { continue }
            transforms[boneIndex] = curve.evaluate(at: time)
        }

        return Pose(boneTransforms: transforms)
    }

    /// Returns all events that occur between two time points.
    ///
    /// Useful for triggering events during playback. The `wrapDuration` parameter
    /// is used for looping animations where `toTime` may wrap around.
    public func eventsBetween(from fromTime: Float, to toTime: Float) -> [AnimationEvent] {
        if fromTime <= toTime {
            return events.filter { $0.time > fromTime && $0.time <= toTime }
        } else {
            // Handle wraparound for looping
            return events.filter { $0.time > fromTime || $0.time <= toTime }
        }
    }

    /// Applies the given loop mode to a time value.
    public func loopedTime(_ time: Float, mode: AnimationLoopMode) -> Float {
        guard duration > 0 else { return 0 }

        switch mode {
        case .once:
            return SimMath.clamp(time, min: 0, max: duration)

        case .loop:
            var t = time
            while t < 0 { t += duration }
            while t > duration { t -= duration }
            return t

        case .pingPong:
            var t = time
            let cycleDuration = duration * 2
            while t < 0 { t += cycleDuration }
            t = Float(Double(t).truncatingRemainder(dividingBy: Double(cycleDuration)))
            if t > duration {
                t = cycleDuration - t
            }
            return t
        }
    }
}

/// Registry for shared animation clip definitions.
public final class AnimationClipRegistry: @unchecked Sendable {
    public static let shared = AnimationClipRegistry()

    private var clips: [AnimationClipID: AnimationClip] = [:]
    private let lock = NSLock()

    public init() {}

    /// Registers an animation clip.
    public func register(_ clip: AnimationClip) {
        lock.lock()
        defer { lock.unlock() }
        clips[clip.id] = clip
    }

    /// Retrieves a clip by ID.
    public func clip(id: AnimationClipID) -> AnimationClip? {
        lock.lock()
        defer { lock.unlock() }
        return clips[id]
    }

    /// Removes a clip from the registry.
    @discardableResult
    public func unregister(id: AnimationClipID) -> AnimationClip? {
        lock.lock()
        defer { lock.unlock() }
        return clips.removeValue(forKey: id)
    }

    /// Removes all clips from the registry.
    public func clear() {
        lock.lock()
        defer { lock.unlock() }
        clips.removeAll()
    }

    /// Returns all registered clip IDs.
    public var registeredIDs: [AnimationClipID] {
        lock.lock()
        defer { lock.unlock() }
        return Array(clips.keys)
    }
}
