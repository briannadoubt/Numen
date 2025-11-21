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

@Test func lifecycleTrackerExpiresEntitiesAfterGracePeriod() async throws {
    var tracker = EntityLifecycleTracker()
    let populatedSnapshot = WorldSnapshot(
        tick: Tick(rawValue: 1),
        timestamp: .seconds(0.0),
        entities: [WorldSnapshot.EntityState(entity: 1)]
    )

    let initialChanges = tracker.reconcile(
        snapshot: populatedSnapshot,
        explicitRemovals: [],
        graceTicks: 2
    )

    #expect(initialChanges.upserts.map(\.entity) == [1])
    #expect(initialChanges.despawned.isEmpty)

    let missingSnapshot = WorldSnapshot(tick: Tick(rawValue: 2), timestamp: .seconds(0.1), entities: [])
    _ = tracker.reconcile(snapshot: missingSnapshot, explicitRemovals: [], graceTicks: 2)

    let expiredSnapshot = WorldSnapshot(tick: Tick(rawValue: 4), timestamp: .seconds(0.2), entities: [])
    let expiredChanges = tracker.reconcile(
        snapshot: expiredSnapshot,
        explicitRemovals: [],
        graceTicks: 2
    )

    #expect(expiredChanges.despawned == [1])
    #expect(expiredChanges.upserts.isEmpty)
}

@Test func lifecycleTrackerRemovesExplicitDespawnImmediately() async throws {
    var tracker = EntityLifecycleTracker()
    let seededSnapshot = WorldSnapshot(
        tick: Tick(rawValue: 5),
        timestamp: .seconds(0.3),
        entities: [WorldSnapshot.EntityState(entity: 7)]
    )

    _ = tracker.reconcile(snapshot: seededSnapshot, explicitRemovals: [], graceTicks: 3)

    let removalSnapshot = WorldSnapshot(tick: Tick(rawValue: 6), timestamp: .seconds(0.4), entities: [])
    let removalChanges = tracker.reconcile(
        snapshot: removalSnapshot,
        explicitRemovals: [7],
        graceTicks: 3
    )

    #expect(removalChanges.despawned == [7])
    #expect(removalChanges.upserts.isEmpty)
}

@MainActor
@Test func rendererUpdatesSceneConfiguration() async throws {
    let initialConfig = RealityKitHookConfiguration(isRendererEnabled: true, despawnGraceTicks: 4)
    let renderer = NumenRKRenderer(configuration: initialConfig)
    let manager = RecordingSceneManager()
    renderer.attachSceneManager(manager)

    #expect(manager.latestConfiguration?.despawnGraceTicks == initialConfig.despawnGraceTicks)

    let updatedConfiguration = RealityKitHookConfiguration(
        isRendererEnabled: true,
        automaticallyCreatesDefaultScene: false,
        interpolationDelayTicks: 1,
        callbackDispatch: .mainActor,
        hookIdentifier: "test-hook",
        despawnGraceTicks: 1
    )

    renderer.receive(endpoint: NumenEngine.RendererEndpointDescriptor(configuration: updatedConfiguration, state: .ready))

    #expect(manager.latestConfiguration?.despawnGraceTicks == updatedConfiguration.despawnGraceTicks)
}

@MainActor
final class RecordingSceneManager: SceneManaging {
    private(set) var prepareCount: Int = 0
    private(set) var resetCount: Int = 0
    private(set) var appliedFrames: [RendererFrame] = []
    private(set) var latestConfiguration: RealityKitHookConfiguration?

    func prepareScene(automaticallyCreatesDefaultScene: Bool) {
        if automaticallyCreatesDefaultScene {
            prepareCount += 1
        }
    }

    func apply(frame: RendererFrame) {
        appliedFrames.append(frame)
    }

    func updateConfiguration(_ configuration: RealityKitHookConfiguration) {
        latestConfiguration = configuration
    }

    func reset() {
        resetCount += 1
        appliedFrames.removeAll()
    }
}

extension RecordingSceneManager {
    var appliedSnapshots: [WorldSnapshot] { appliedFrames.map { $0.snapshot } }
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
