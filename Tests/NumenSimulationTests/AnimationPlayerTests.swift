import Foundation
import Testing
@testable import NumenCore
@testable import NumenSimulation

@Test func animationPlayerPlaysPausesStops() async throws {
    var player = AnimationPlayer()

    player.play(clipID: "idle")
    #expect(player.isPlaying)
    #expect(player.baseLayer.state == .playing)

    player.pause()
    #expect(!player.isPlaying)
    #expect(player.baseLayer.state == .paused)

    player.resume()
    #expect(player.isPlaying)
    #expect(player.baseLayer.state == .playing)

    player.stop()
    #expect(!player.isPlaying)
    #expect(player.baseLayer.state == .stopped)
    #expect(player.baseLayer.currentTime == 0)
}

@Test func animationPlayerAdvancesTime() async throws {
    var player = AnimationPlayer()
    let registry = AnimationClipRegistry()

    let clip = AnimationClip(
        id: "walk",
        name: "Walk",
        duration: 2.0
    )
    registry.register(clip)

    player.play(clipID: "walk")
    _ = player.advance(deltaTime: 0.5, clipRegistry: registry)

    #expect(abs(player.currentTime - 0.5) < 0.001)
}

@Test func animationPlayerLoopsCorrectly() async throws {
    var player = AnimationPlayer()
    let registry = AnimationClipRegistry()

    let clip = AnimationClip(
        id: "run",
        name: "Run",
        duration: 1.0
    )
    registry.register(clip)

    player.play(clipID: "run", loopMode: .loop)
    _ = player.advance(deltaTime: 1.5, clipRegistry: registry)

    #expect(abs(player.currentTime - 0.5) < 0.001)
    #expect(player.isPlaying)
}

@Test func animationPlayerOnceModeStops() async throws {
    var player = AnimationPlayer()
    let registry = AnimationClipRegistry()

    let clip = AnimationClip(
        id: "attack",
        name: "Attack",
        duration: 1.0
    )
    registry.register(clip)

    player.play(clipID: "attack", loopMode: .once)
    _ = player.advance(deltaTime: 1.5, clipRegistry: registry)

    #expect(abs(player.currentTime - 1.0) < 0.001)
    #expect(!player.isPlaying)
    #expect(player.baseLayer.state == .stopped)
}

@Test func animationPlayerPingPongMode() async throws {
    var player = AnimationPlayer()
    let registry = AnimationClipRegistry()

    let clip = AnimationClip(
        id: "sway",
        name: "Sway",
        duration: 1.0
    )
    registry.register(clip)

    player.play(clipID: "sway", loopMode: .pingPong)
    _ = player.advance(deltaTime: 1.25, clipRegistry: registry)

    #expect(player.baseLayer.isReversing)
    #expect(player.currentTime < 1.0)
    #expect(player.currentTime > 0.5)
}

@Test func animationPlayerSpeedControl() async throws {
    var player = AnimationPlayer()
    let registry = AnimationClipRegistry()

    let clip = AnimationClip(
        id: "walk",
        name: "Walk",
        duration: 2.0
    )
    registry.register(clip)

    player.play(clipID: "walk", speed: 2.0)
    _ = player.advance(deltaTime: 0.5, clipRegistry: registry)

    #expect(abs(player.currentTime - 1.0) < 0.001)
}

@Test func animationPlayerEventsFireDuringPlayback() async throws {
    var player = AnimationPlayer()
    let registry = AnimationClipRegistry()

    let clip = AnimationClip(
        id: "footsteps",
        name: "Footsteps",
        duration: 1.0,
        events: [
            AnimationEvent(time: 0.25, name: "left_foot"),
            AnimationEvent(time: 0.75, name: "right_foot")
        ]
    )
    registry.register(clip)

    player.play(clipID: "footsteps")
    let events = player.advance(deltaTime: 0.5, clipRegistry: registry)

    #expect(events.count == 1)
    #expect(events[0].event.name == "left_foot")
}

@Test func animationPlayerMultipleLayers() async throws {
    var player = AnimationPlayer()

    player.play(clipID: "idle", layer: 0)
    player.play(clipID: "breathe", layer: 1)
    player.setWeight(0.5, layer: 1)

    #expect(player.layers.count == 2)
    #expect(player.layers[0].clipID?.rawValue == "idle")
    #expect(player.layers[1].clipID?.rawValue == "breathe")
    #expect(abs(player.layers[1].weight - 0.5) < 0.001)
}

@Test func animationPlayerEvaluatesPose() async throws {
    let skeleton = Skeleton(
        id: "test_skeleton",
        bones: [
            Bone(name: "root", parentIndex: nil, bindPose: .identity),
            Bone(name: "arm", parentIndex: 0, bindPose: BoneTransform(position: SimVec3(x: 1, y: 0, z: 0)))
        ]
    )

    let clipRegistry = AnimationClipRegistry()
    let clip = AnimationClip(
        id: "wave",
        name: "Wave",
        duration: 1.0,
        curves: [
            "arm": BoneCurve(
                positionKeys: [
                    VectorKeyframe(time: 0, value: SimVec3(x: 1, y: 0, z: 0)),
                    VectorKeyframe(time: 1, value: SimVec3(x: 1, y: 1, z: 0))
                ]
            )
        ]
    )
    clipRegistry.register(clip)

    var player = AnimationPlayer(skeletonID: "test_skeleton")
    player.play(clipID: "wave")
    _ = player.advance(deltaTime: 0.5, clipRegistry: clipRegistry)

    let pose = player.evaluatePose(skeleton: skeleton, clipRegistry: clipRegistry)

    #expect(pose.boneCount == 2)
    let armTransform = pose.boneTransforms[1]
    #expect(abs(armTransform.position.y - 0.5) < 0.001)
}

@Test func animationPlayerNormalizedTime() async throws {
    var player = AnimationPlayer()
    let registry = AnimationClipRegistry()

    let clip = AnimationClip(
        id: "test",
        name: "Test",
        duration: 2.0
    )
    registry.register(clip)

    player.play(clipID: "test")
    _ = player.advance(deltaTime: 1.0, clipRegistry: registry)

    let normalized = player.normalizedTime(clipRegistry: registry)
    #expect(abs(normalized - 0.5) < 0.001)
}

@Test func animationPlayerInterpolation() async throws {
    var playerA = AnimationPlayer()
    var playerB = AnimationPlayer()
    let registry = AnimationClipRegistry()

    let clip = AnimationClip(
        id: "test",
        name: "Test",
        duration: 2.0
    )
    registry.register(clip)

    playerA.play(clipID: "test")
    playerB.play(clipID: "test")
    _ = playerB.advance(deltaTime: 1.0, clipRegistry: registry)

    let interpolated = playerA.interpolated(to: playerB, t: 0.5)
    #expect(abs(interpolated.currentTime - 0.5) < 0.001)
}

@Test func animationPlayerComponentConformance() async throws {
    #expect(AnimationPlayer.identifier.rawValue == "numen.animation.player")

    let player = AnimationPlayer()
    let encoded = try JSONEncoder().encode(player)
    let decoded = try JSONDecoder().decode(AnimationPlayer.self, from: encoded)

    #expect(decoded.layers.count == player.layers.count)
}
