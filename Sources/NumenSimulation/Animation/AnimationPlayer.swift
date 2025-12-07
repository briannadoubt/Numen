import Foundation
import NumenCore

/// State of an animation layer within the player.
@frozen
public enum AnimationLayerState: String, Sendable, Codable, Hashable {
    /// Animation is stopped and will not advance.
    case stopped

    /// Animation is playing and advancing each tick.
    case playing

    /// Animation is paused but retains its current time.
    case paused
}

/// Represents a single animation layer that can be blended with other layers.
@frozen
public struct AnimationLayer: Sendable, Codable, Hashable {
    /// The ID of the animation clip being played.
    public var clipID: AnimationClipID?

    /// Current playback time in seconds.
    public var currentTime: Float

    /// Playback speed multiplier (1.0 = normal, 2.0 = double speed, -1.0 = reverse).
    public var speed: Float

    /// Blend weight for this layer (0.0 = no contribution, 1.0 = full contribution).
    public var weight: Float

    /// Current loop mode for playback.
    public var loopMode: AnimationLoopMode

    /// Current playback state.
    public var state: AnimationLayerState

    /// True if playing in reverse due to ping-pong mode.
    public var isReversing: Bool

    public init(
        clipID: AnimationClipID? = nil,
        currentTime: Float = 0,
        speed: Float = 1.0,
        weight: Float = 1.0,
        loopMode: AnimationLoopMode = .loop,
        state: AnimationLayerState = .stopped,
        isReversing: Bool = false
    ) {
        self.clipID = clipID
        self.currentTime = currentTime
        self.speed = speed
        self.weight = weight
        self.loopMode = loopMode
        self.state = state
        self.isReversing = isReversing
    }

    /// Returns the normalized time (0.0 to 1.0) within the clip duration.
    public func normalizedTime(duration: Float) -> Float {
        guard duration > 0 else { return 0 }
        return SimMath.clamp01(currentTime / duration)
    }
}

/// Animation player component that manages animation playback for an entity.
///
/// The animation player supports multiple layers for blending animations,
/// speed control, and various loop modes. It is designed as a deterministic
/// simulation component that can be synchronized across the network.
@frozen
public struct AnimationPlayer: Sendable, Codable, Hashable {
    /// The skeleton ID this player is animating.
    public var skeletonID: SkeletonID?

    /// Animation layers, from lowest to highest priority.
    /// Layer 0 is the base layer, additional layers are blended on top.
    public var layers: [AnimationLayer]

    /// IDs of events that fired since the last tick (for game logic to process).
    public var pendingEvents: [AnimationEventNotification]

    public init(
        skeletonID: SkeletonID? = nil,
        layers: [AnimationLayer] = [AnimationLayer()],
        pendingEvents: [AnimationEventNotification] = []
    ) {
        self.skeletonID = skeletonID
        self.layers = layers.isEmpty ? [AnimationLayer()] : layers
        self.pendingEvents = pendingEvents
    }

    /// Returns the base layer (layer 0).
    public var baseLayer: AnimationLayer {
        get { layers[0] }
        set { layers[0] = newValue }
    }

    /// Plays an animation on the specified layer.
    public mutating func play(
        clipID: AnimationClipID,
        layer: Int = 0,
        loopMode: AnimationLoopMode? = nil,
        speed: Float = 1.0,
        startTime: Float = 0
    ) {
        ensureLayer(layer)
        layers[layer].clipID = clipID
        layers[layer].currentTime = startTime
        layers[layer].speed = speed
        layers[layer].state = .playing
        layers[layer].isReversing = false

        if let mode = loopMode {
            layers[layer].loopMode = mode
        }
    }

    /// Pauses playback on the specified layer.
    public mutating func pause(layer: Int = 0) {
        guard layer < layers.count else { return }
        if layers[layer].state == .playing {
            layers[layer].state = .paused
        }
    }

    /// Resumes playback on the specified layer.
    public mutating func resume(layer: Int = 0) {
        guard layer < layers.count else { return }
        if layers[layer].state == .paused {
            layers[layer].state = .playing
        }
    }

    /// Stops playback on the specified layer and resets to the beginning.
    public mutating func stop(layer: Int = 0) {
        guard layer < layers.count else { return }
        layers[layer].state = .stopped
        layers[layer].currentTime = 0
        layers[layer].isReversing = false
    }

    /// Sets the blend weight for a layer.
    public mutating func setWeight(_ weight: Float, layer: Int = 0) {
        guard layer < layers.count else { return }
        layers[layer].weight = SimMath.clamp01(weight)
    }

    /// Sets the playback speed for a layer.
    public mutating func setSpeed(_ speed: Float, layer: Int = 0) {
        guard layer < layers.count else { return }
        layers[layer].speed = speed
    }

    /// Advances all playing layers by the given delta time.
    ///
    /// Call this once per simulation tick. Returns the events that fired during this update.
    public mutating func advance(
        deltaTime: Float,
        clipRegistry: AnimationClipRegistry = .shared
    ) -> [AnimationEventNotification] {
        pendingEvents.removeAll()

        for layerIndex in layers.indices {
            guard layers[layerIndex].state == .playing,
                  let clipID = layers[layerIndex].clipID,
                  let clip = clipRegistry.clip(id: clipID) else {
                continue
            }

            let previousTime = layers[layerIndex].currentTime
            var effectiveSpeed = layers[layerIndex].speed
            if layers[layerIndex].isReversing {
                effectiveSpeed = -effectiveSpeed
            }

            layers[layerIndex].currentTime += deltaTime * effectiveSpeed

            // Handle loop modes
            switch layers[layerIndex].loopMode {
            case .once:
                if layers[layerIndex].currentTime >= clip.duration {
                    layers[layerIndex].currentTime = clip.duration
                    layers[layerIndex].state = .stopped
                } else if layers[layerIndex].currentTime < 0 {
                    layers[layerIndex].currentTime = 0
                    layers[layerIndex].state = .stopped
                }

            case .loop:
                while layers[layerIndex].currentTime >= clip.duration {
                    layers[layerIndex].currentTime -= clip.duration
                }
                while layers[layerIndex].currentTime < 0 {
                    layers[layerIndex].currentTime += clip.duration
                }

            case .pingPong:
                if layers[layerIndex].currentTime >= clip.duration {
                    layers[layerIndex].currentTime = clip.duration - (layers[layerIndex].currentTime - clip.duration)
                    layers[layerIndex].isReversing = true
                } else if layers[layerIndex].currentTime < 0 {
                    layers[layerIndex].currentTime = -layers[layerIndex].currentTime
                    layers[layerIndex].isReversing = false
                }
            }

            // Collect events that fired during this update
            let events = clip.eventsBetween(from: previousTime, to: layers[layerIndex].currentTime)
            for event in events {
                pendingEvents.append(AnimationEventNotification(
                    layerIndex: layerIndex,
                    clipID: clipID,
                    event: event
                ))
            }
        }

        return pendingEvents
    }

    /// Evaluates the current pose by blending all active layers.
    public func evaluatePose(
        skeleton: Skeleton,
        clipRegistry: AnimationClipRegistry = .shared
    ) -> Pose {
        var resultPose = Pose.bindPose(from: skeleton)

        for layer in layers where layer.weight > 0 {
            guard let clipID = layer.clipID,
                  let clip = clipRegistry.clip(id: clipID) else {
                continue
            }

            let layerPose = clip.evaluate(at: layer.currentTime, skeleton: skeleton)

            if layer.weight >= 1.0 {
                resultPose = layerPose
            } else {
                resultPose = resultPose.interpolated(to: layerPose, t: layer.weight)
            }
        }

        return resultPose
    }

    /// Returns true if any layer is currently playing.
    public var isPlaying: Bool {
        layers.contains { $0.state == .playing }
    }

    /// Returns the current time of the base layer.
    public var currentTime: Float {
        baseLayer.currentTime
    }

    /// Returns the normalized time (0-1) of the base layer.
    public func normalizedTime(clipRegistry: AnimationClipRegistry = .shared) -> Float {
        guard let clipID = baseLayer.clipID,
              let clip = clipRegistry.clip(id: clipID) else {
            return 0
        }
        return baseLayer.normalizedTime(duration: clip.duration)
    }

    private mutating func ensureLayer(_ index: Int) {
        while layers.count <= index {
            layers.append(AnimationLayer())
        }
    }
}

/// Notification for an animation event that fired during playback.
@frozen
public struct AnimationEventNotification: Sendable, Codable, Hashable {
    /// Index of the layer that triggered this event.
    public let layerIndex: Int

    /// ID of the clip containing the event.
    public let clipID: AnimationClipID

    /// The event that fired.
    public let event: AnimationEvent

    public init(layerIndex: Int, clipID: AnimationClipID, event: AnimationEvent) {
        self.layerIndex = layerIndex
        self.clipID = clipID
        self.event = event
    }
}

// MARK: - SimulationComponent Conformance

extension AnimationPlayer: SimulationComponent {
    public static var identifier: ComponentIdentifier {
        ComponentIdentifier(rawValue: "numen.animation.player")
    }
}

extension AnimationPlayer {
    /// Interpolates between two animation player states.
    public func interpolated(to other: AnimationPlayer, t: Float) -> AnimationPlayer {
        let clampedT = SimMath.clamp01(t)

        // Interpolate matching layers
        var interpolatedLayers: [AnimationLayer] = []
        let maxLayers = max(layers.count, other.layers.count)

        for i in 0..<maxLayers {
            if i < layers.count && i < other.layers.count {
                // Both have this layer - interpolate
                var interpolatedLayer = layers[i]
                interpolatedLayer.currentTime = layers[i].currentTime +
                    (other.layers[i].currentTime - layers[i].currentTime) * clampedT
                interpolatedLayer.weight = layers[i].weight +
                    (other.layers[i].weight - layers[i].weight) * clampedT

                // For discrete values, snap at t=0.5
                if clampedT >= 0.5 {
                    interpolatedLayer.clipID = other.layers[i].clipID
                    interpolatedLayer.state = other.layers[i].state
                    interpolatedLayer.loopMode = other.layers[i].loopMode
                    interpolatedLayer.speed = other.layers[i].speed
                }

                interpolatedLayers.append(interpolatedLayer)
            } else if i < layers.count {
                interpolatedLayers.append(layers[i])
            } else {
                interpolatedLayers.append(other.layers[i])
            }
        }

        return AnimationPlayer(
            skeletonID: clampedT < 0.5 ? skeletonID : other.skeletonID,
            layers: interpolatedLayers,
            pendingEvents: clampedT < 0.5 ? pendingEvents : other.pendingEvents
        )
    }
}
