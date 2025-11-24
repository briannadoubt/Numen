// RealityKit UI tests are expensive and crash in headless SwiftPM runners; enable with -DNUMEN_ENABLE_REALITYKIT_TESTS.
#if NUMEN_ENABLE_REALITYKIT_TESTS
import Foundation
import NumenCore
import NumenRuntime
import Testing
@testable import NumenRealityKit
@testable import NumenSimulation
#if NUMEN_ENABLE_REALITYKIT_TESTS && canImport(RealityKit)
import RealityKit
import Metal
#endif

enum RealityKitTestSupport {
    static func isAvailable() -> Bool {
        #if canImport(RealityKit)
        guard ProcessInfo.processInfo.environment["NUMEN_ENABLE_REALITYKIT_TESTS"] == "1" else { return false }
        guard MTLCreateSystemDefaultDevice() != nil else { return false }
        return true
        #else
        return false
        #endif
    }
}
@MainActor
@Test func rendererForwardsFramesToSceneManager() async throws {
    guard RealityKitTestSupport.isAvailable() else { return }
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
    guard RealityKitTestSupport.isAvailable() else { return }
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
    guard RealityKitTestSupport.isAvailable() else { return }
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
    guard RealityKitTestSupport.isAvailable() else { return }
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
    guard RealityKitTestSupport.isAvailable() else { return }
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
    guard RealityKitTestSupport.isAvailable() else { return }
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
    guard RealityKitTestSupport.isAvailable() else { return }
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
    guard RealityKitTestSupport.isAvailable() else { return }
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

@MainActor
@Test func rendererUsesProvidedAnchorWhenAutoSceneCreationDisabled() async throws {
    guard RealityKitTestSupport.isAvailable() else { return }
    let config = RealityKitHookConfiguration(isRendererEnabled: true, automaticallyCreatesDefaultScene: false)
    let renderer = NumenRKRenderer(configuration: config)

    let anchor = AnchorEntity(world: .zero)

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

@MainActor
@Test func prototypeProviderBuildsLabeledEntities() async throws {
    guard RealityKitTestSupport.isAvailable() else { return }
    let palette = PrototypePalette(
        player: PrototypeStyle(
            mesh: .capsule(height: 0.22, radius: 0.06),
            color: PrototypeColor(red: 0.9, green: 0.2, blue: 0.3)
        ),
        npc: .npc,
        neutral: .neutral,
        labelStrategy: { context in
            guard let player = context.simulation.controllingPlayer else { return nil }
            return "P\(player.rawValue)"
        }
    )

    let provider = PrototypeEntityProvider(palette: palette)
    let simState = EntityState(id: 3, transform: .identity, flags: [.isPlayerControlled], controllingPlayer: 11)
    let snapshotState = WorldSnapshot.EntityState(entity: simState.id, components: simState.makeSnapshotComponents())

    let entity = provider.makeEntity(for: snapshotState, reusing: nil)

    #expect(entity.name == "entity-3")

    let body = entity.findEntity(named: "Numen.Prototype.body") as? ModelEntity
    #expect(body != nil)
    #expect(body?.model?.materials.isEmpty == false)

    let label = entity.findEntity(named: "Numen.Prototype.label") as? ModelEntity
    #expect(label != nil)
    #expect(label?.components[BillboardComponent.self] != nil)
}

@MainActor
@Test func selectionOverlayAttachesWhenMetadataPresent() async throws {
    guard RealityKitTestSupport.isAvailable() else { return }
    let config = RealityKitHookConfiguration(
        isRendererEnabled: true,
        visuals: VisualOverlayConfiguration(
            showsSelectionOutlines: true,
            showsHitFlashes: false,
            showsTrajectoryLines: false,
            showsDebugOverlay: false
        )
    )

    let renderer = NumenRKRenderer(configuration: config)
    let anchor = AnchorEntity(world: .zero)
    renderer.attach(to: anchor)

    let selection = SelectionVisual(isSelected: true, color: VisualColor(red: 0.2, green: 0.9, blue: 0.6))
    let selectionComponent = try makeVisualComponent(selection, id: VisualComponentIdentifier.selection)

    let snapshot = WorldSnapshot(
        tick: Tick(rawValue: 12),
        timestamp: .seconds(0.4),
        entities: [WorldSnapshot.EntityState(entity: 42, components: [selectionComponent])]
    )
    let metrics = SnapshotDeltaGenerator.SnapshotMetrics(snapshot: snapshot)
    let frame = RendererFrame(
        snapshot: snapshot,
        delta: nil,
        reason: .manual("selection-test"),
        metrics: metrics,
        deltaMetrics: nil,
        predictionWindow: nil,
        provenance: .authoritative
    )

    renderer.receive(frame: frame)

    let entity = anchor.findEntity(named: "entity-42")
    let overlay = entity?.findEntity(named: "Numen.Visual.selection")

    #expect(entity != nil)
    #expect(overlay != nil)
}

@MainActor
@Test func debugOverlayIncludesIdentifiersAndReason() async throws {
    guard RealityKitTestSupport.isAvailable() else { return }
    let config = RealityKitHookConfiguration(
        isRendererEnabled: true,
        visuals: VisualOverlayConfiguration(
            showsSelectionOutlines: false,
            showsHitFlashes: false,
            showsTrajectoryLines: false,
            showsDebugOverlay: true
        )
    )

    let renderer = NumenRKRenderer(configuration: config)
    let anchor = AnchorEntity(world: .zero)
    renderer.attach(to: anchor)

    let debug = DebugOverlayVisual(command: "dash", note: "queued")
    let debugComponent = try makeVisualComponent(debug, id: VisualComponentIdentifier.debug)

    let snapshot = WorldSnapshot(
        tick: Tick(rawValue: 21),
        timestamp: .seconds(0.9),
        entities: [WorldSnapshot.EntityState(entity: 7, components: [debugComponent])]
    )
    let metrics = SnapshotDeltaGenerator.SnapshotMetrics(snapshot: snapshot)
    let frame = RendererFrame(
        snapshot: snapshot,
        delta: nil,
        reason: .manual("input"),
        metrics: metrics,
        deltaMetrics: nil,
        predictionWindow: nil,
        provenance: .authoritative
    )

    renderer.receive(frame: frame)

    let entity = anchor.findEntity(named: "entity-7")
    let overlay = entity?.findEntity(named: "Numen.Visual.debug")
    let text = overlay?.components[DebugTextComponent.self]?.text

    #expect(text?.contains("E#7") == true)
    #expect(text?.contains("T#21") == true)
    #expect(text?.contains("dash") == true)
}

@MainActor
@Test func overlaysRespectConfigurationToggles() async throws {
    guard RealityKitTestSupport.isAvailable() else { return }
    let config = RealityKitHookConfiguration(
        isRendererEnabled: true,
        visuals: VisualOverlayConfiguration(
            showsSelectionOutlines: false,
            showsHitFlashes: false,
            showsTrajectoryLines: false,
            showsDebugOverlay: false
        )
    )

    let renderer = NumenRKRenderer(configuration: config)
    let anchor = AnchorEntity(world: .zero)
    renderer.attach(to: anchor)

    let selection = SelectionVisual(isSelected: true)
    let component = try makeVisualComponent(selection, id: VisualComponentIdentifier.selection)

    let snapshot = WorldSnapshot(
        tick: Tick(rawValue: 2),
        timestamp: .seconds(0.1),
        entities: [WorldSnapshot.EntityState(entity: 3, components: [component])]
    )
    let metrics = SnapshotDeltaGenerator.SnapshotMetrics(snapshot: snapshot)
    let frame = RendererFrame(
        snapshot: snapshot,
        delta: nil,
        reason: .manual("disabled"),
        metrics: metrics,
        deltaMetrics: nil,
        predictionWindow: nil,
        provenance: .authoritative
    )

    renderer.receive(frame: frame)

    let entity = anchor.findEntity(named: "entity-3")
    let overlay = entity?.findEntity(named: "Numen.Visual.selection")

    #expect(overlay == nil)
}

@MainActor
@Test func sceneManagerRefreshesEntityProviderOnUpserts() async throws {
    guard RealityKitTestSupport.isAvailable() else { return }
    let provider = UpdatingEntityProvider()
    let anchor = AnchorEntity(world: .zero)
    let manager = RealityKitSceneManager(sceneProvider: { nil }, initialAnchor: anchor, entityProvider: provider)
    let renderer = NumenRKRenderer()
    renderer.attachSceneManager(manager)

    let descriptor = NumenEngine.RendererEndpointDescriptor(
        configuration: RealityKitHookConfiguration(isRendererEnabled: true),
        state: .ready
    )
    renderer.receive(endpoint: descriptor)

    let player = EntityState(id: 99, transform: SimTransform(position: SimVec3(x: 0.1, y: 0, z: 0.2)))
    let snapshot = WorldSnapshot(
        tick: Tick(rawValue: 1),
        timestamp: .seconds(0.1),
        entities: [
            WorldSnapshot.EntityState(entity: player.id, components: player.makeSnapshotComponents())
        ]
    )
    let metrics = SnapshotDeltaGenerator.SnapshotMetrics(snapshot: snapshot)
    let frame = RendererFrame(
        snapshot: snapshot,
        delta: nil,
        reason: .manual("first"),
        metrics: metrics,
        deltaMetrics: nil,
        predictionWindow: nil,
        provenance: .authoritative
    )

    renderer.receive(frame: frame)

    #expect(provider.makeCalls == 1)
    #expect(provider.updateCalls == 1)

    let updatedPlayer = EntityState(
        id: 99,
        transform: SimTransform(position: SimVec3(x: 0.2, y: 0, z: 0.25)),
        flags: [.isDynamic]
    )
    let updatedSnapshot = WorldSnapshot(
        tick: Tick(rawValue: 2),
        timestamp: .seconds(0.2),
        entities: [
            WorldSnapshot.EntityState(entity: updatedPlayer.id, components: updatedPlayer.makeSnapshotComponents())
        ]
    )
    let updatedMetrics = SnapshotDeltaGenerator.SnapshotMetrics(snapshot: updatedSnapshot)
    let updatedFrame = RendererFrame(
        snapshot: updatedSnapshot,
        delta: nil,
        reason: .manual("update"),
        metrics: updatedMetrics,
        deltaMetrics: nil,
        predictionWindow: nil,
        provenance: .authoritative
    )

    renderer.receive(frame: updatedFrame)

    #expect(provider.makeCalls == 1)
    #expect(provider.updateCalls == 2)
}

@MainActor
final class UpdatingEntityProvider: RealityKitEntityProviding {
    private(set) var makeCalls: Int = 0
    private(set) var updateCalls: Int = 0

    func makeEntity(for state: WorldSnapshot.EntityState, reusing candidate: Entity?) -> Entity {
        makeCalls += 1
        return candidate ?? Entity()
    }

    func updateEntity(_ entity: Entity, for state: WorldSnapshot.EntityState) {
        updateCalls += 1
    }
}

private func makeVisualComponent<T: Encodable>(_ value: T, id: ComponentIdentifier) throws -> WorldSnapshot.ComponentState {
    let data = try NumenCodec.JSON.encoder().encode(value)
    return WorldSnapshot.ComponentState(identifier: id, payload: WorldSnapshot.ComponentPayload(bytes: Array(data)))
}
#endif
