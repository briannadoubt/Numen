import NumenCore
import NumenRuntime
import Testing
@testable import NumenRealityKit
@testable import NumenSimulation
#if canImport(RealityKit)
import RealityKit
#endif

@MainActor
@Test func rendererForwardsFramesToSceneManager() async throws {
    let renderer = NumenRKRenderer()
    let manager = RecordingSceneManager()
    renderer.attachSceneManager(manager)

    let descriptor = NumenEngine.RendererEndpointDescriptor(
        configuration: RealityKitHookConfiguration(isRendererEnabled: true),
        state: .ready
    )
    renderer.receive(endpoint: descriptor)

    let snapshot = WorldSnapshot(
        tick: Tick(rawValue: 1),
        timestamp: .seconds(0.5),
        entities: [WorldSnapshot.EntityState(entity: 1)]
    )
    let metrics = SnapshotDeltaGenerator.SnapshotMetrics(snapshot: snapshot)
    let frame = RendererFrame(
        snapshot: snapshot,
        delta: nil,
        reason: .manual("test-frame"),
        metrics: metrics,
        deltaMetrics: nil,
        predictionWindow: nil,
        provenance: .authoritative
    )

    renderer.receive(frame: frame)

    #expect(manager.prepareCount >= 1)
    #expect(manager.appliedSnapshots.count == 1)
    #expect(manager.appliedSnapshots.first?.tick == snapshot.tick)
}

@MainActor
@Test func rendererResetsOnInactiveEndpoint() async throws {
    let renderer = NumenRKRenderer()
    let manager = RecordingSceneManager()
    renderer.attachSceneManager(manager)

    let activeDescriptor = NumenEngine.RendererEndpointDescriptor(
        configuration: RealityKitHookConfiguration(isRendererEnabled: true),
        state: .ready
    )
    renderer.receive(endpoint: activeDescriptor)

    let snapshot = WorldSnapshot(
        tick: Tick(rawValue: 2),
        timestamp: .seconds(1.0),
        entities: [WorldSnapshot.EntityState(entity: 2)]
    )
    let metrics = SnapshotDeltaGenerator.SnapshotMetrics(snapshot: snapshot)
    let frame = RendererFrame(
        snapshot: snapshot,
        delta: nil,
        reason: .manual("visible"),
        metrics: metrics,
        deltaMetrics: nil,
        predictionWindow: nil,
        provenance: .authoritative
    )
    renderer.receive(frame: frame)

    let inactiveDescriptor = NumenEngine.RendererEndpointDescriptor(
        configuration: RealityKitHookConfiguration(isRendererEnabled: false),
        state: .inactive
    )
    renderer.receive(endpoint: inactiveDescriptor)

    #expect(manager.resetCount == 1)
    #expect(manager.appliedSnapshots.isEmpty)
}

@MainActor
@Test func rendererPreparesSceneAfterDetachingManagerWhileActive() async throws {
    let renderer = NumenRKRenderer()
    let initialManager = RecordingSceneManager()
    renderer.attachSceneManager(initialManager)

    let descriptor = NumenEngine.RendererEndpointDescriptor(
        configuration: RealityKitHookConfiguration(isRendererEnabled: true),
        state: .ready
    )
    renderer.receive(endpoint: descriptor)

    let snapshot = WorldSnapshot(
        tick: Tick(rawValue: 6),
        timestamp: .seconds(0.2),
        entities: [WorldSnapshot.EntityState(entity: 8)]
    )
    let metrics = SnapshotDeltaGenerator.SnapshotMetrics(snapshot: snapshot)
    let frame = RendererFrame(
        snapshot: snapshot,
        delta: nil,
        reason: .manual("detach-replay"),
        metrics: metrics,
        deltaMetrics: nil,
        predictionWindow: nil,
        provenance: .authoritative
    )

    renderer.receive(frame: frame)

    #expect(initialManager.prepareCount == 1)
    #expect(initialManager.appliedSnapshots.count == 1)

    renderer.detachScene()

    let replacementManager = RecordingSceneManager()
    renderer.attachSceneManager(replacementManager)

    #expect(replacementManager.prepareCount == 1)
    #expect(replacementManager.appliedSnapshots.count == 1)
    #expect(replacementManager.appliedSnapshots.first?.tick == snapshot.tick)
}

@MainActor
@Test func mergedHooksPreserveExistingCallbacks() async throws {
    let existing = NumenEngine.Hooks(onStateChanged: { _, _ in })
    let renderer = NumenRKRenderer()

    let merged = renderer.mergedHooks(with: existing)
    #expect(merged.onStateChanged != nil)
    #expect(merged.renderer.onFrame != nil)
    #expect(merged.renderer.onEndpointChanged != nil)

    // Ensure original struct is unchanged
    #expect(existing.renderer.onFrame == nil)
}

@MainActor
@Test func mergedHooksComposeRendererCallbacks() async throws {
    let renderer = NumenRKRenderer()
    let manager = RecordingSceneManager()
    renderer.attachSceneManager(manager)

    let counter = Counter()
    let existing = NumenEngine.Hooks(renderer: .init(onFrame: { _ in
        Task { @MainActor in
            counter.increment()
        }
    }))

    let merged = renderer.mergedHooks(with: existing)

    let snapshot = WorldSnapshot(
        tick: Tick(rawValue: 3),
        timestamp: .seconds(0.1),
        entities: [WorldSnapshot.EntityState(entity: 9)]
    )
    let metrics = SnapshotDeltaGenerator.SnapshotMetrics(snapshot: snapshot)
    let frame = RendererFrame(
        snapshot: snapshot,
        delta: nil,
        reason: .manual("compose"),
        metrics: metrics,
        deltaMetrics: nil,
        predictionWindow: nil,
        provenance: .authoritative
    )

    merged.renderer.onFrame?(frame)
    let deadline = ContinuousClock.now.advanced(by: .milliseconds(200))
    while counter.value < 1, ContinuousClock.now < deadline {
        try await Task.sleep(for: .milliseconds(10))
    }

    #expect(counter.value == 1)
    #expect(manager.appliedSnapshots.count == 1)
}

@MainActor
final class RecordingSceneManager: SceneManaging {
    private(set) var prepareCount: Int = 0
    private(set) var resetCount: Int = 0
    private(set) var appliedSnapshots: [WorldSnapshot] = []

    func prepareScene(automaticallyCreatesDefaultScene: Bool) {
        if automaticallyCreatesDefaultScene {
            prepareCount += 1
        }
    }

    func apply(snapshot: WorldSnapshot) {
        appliedSnapshots.append(snapshot)
    }

    func reset() {
        resetCount += 1
        appliedSnapshots.removeAll()
    }
}

@MainActor
final class Counter {
    private(set) var value: Int = 0

    func increment() {
        value += 1
    }
}

#if canImport(RealityKit)
@MainActor
@Test func rendererUsesProvidedAnchorWhenAutoSceneCreationDisabled() async throws {
    let config = RealityKitHookConfiguration(isRendererEnabled: true, automaticallyCreatesDefaultScene: false)
    let renderer = NumenRKRenderer(configuration: config)

    let arView = ARView(frame: .zero)
    let anchor = AnchorEntity(world: .zero)
    arView.scene.addAnchor(anchor)

    renderer.attach(to: anchor)

    let descriptor = NumenEngine.RendererEndpointDescriptor(configuration: config, state: .ready)
    renderer.receive(endpoint: descriptor)

    let snapshot = WorldSnapshot(
        tick: Tick(rawValue: 10),
        timestamp: .seconds(0.25),
        entities: [WorldSnapshot.EntityState(entity: 4)]
    )
    let metrics = SnapshotDeltaGenerator.SnapshotMetrics(snapshot: snapshot)
    let frame = RendererFrame(
        snapshot: snapshot,
        delta: nil,
        reason: .manual("manual-anchor"),
        metrics: metrics,
        deltaMetrics: nil,
        predictionWindow: nil,
        provenance: .authoritative
    )

    renderer.receive(frame: frame)

    #expect(anchor.children.count == 1)
}
#endif
