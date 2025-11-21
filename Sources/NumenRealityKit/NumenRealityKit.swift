import Foundation
import NumenCore
import NumenRuntime

/// Internal abstraction over the actual RealityKit scene so tests can validate
/// renderer behavior without depending on platform frameworks.
@MainActor
protocol SceneManaging: AnyObject {
    func prepareScene(automaticallyCreatesDefaultScene: Bool)
    func apply(snapshot: WorldSnapshot)
    func reset()
}

/// Primary bridge between `NumenEngine` renderer callbacks and the RealityKit
/// scene graph. The renderer owns no simulation authority; it simply mirrors
/// authoritative snapshots into a RealityKit scene while cleaning up entities
/// deterministically as the runtime starts, stops, or resets.
@MainActor
public final class NumenRKRenderer: @unchecked Sendable {
    private var sceneManager: SceneManaging?
    private var lastSnapshot: WorldSnapshot?
    private var pendingScenePreparation: Bool = true
    private var configuration: RealityKitHookConfiguration
    private(set) var endpoint: NumenEngine.RendererEndpointDescriptor?

    /// Callbacks to install into `NumenEngine.Hooks.renderer`.
    public private(set) lazy var callbacks: RendererCallbacks = {
        RendererCallbacks(
            onEndpointChanged: { [weak self] descriptor in
                guard let self else { return }
                Task { @MainActor in
                    self.receive(endpoint: descriptor)
                }
            },
            onFrame: { [weak self] frame in
                guard let self else { return }
                Task { @MainActor in
                    self.receive(frame: frame)
                }
            }
        )
    }()

    public init(configuration: RealityKitHookConfiguration = RealityKitHookConfiguration()) {
        self.configuration = configuration
    }

    /// Convenience helper that merges the renderer callbacks into an existing hook
    /// set while leaving other callbacks untouched.
    public func mergedHooks(with hooks: NumenEngine.Hooks = NumenEngine.Hooks()) -> NumenEngine.Hooks {
        var updated = hooks
        let existing = hooks.renderer
        let rendererCallbacks = callbacks

        let combinedEndpoint: RendererCallbacks.EndpointHandler?
        if existing.onEndpointChanged == nil && rendererCallbacks.onEndpointChanged == nil {
            combinedEndpoint = nil
        } else {
            combinedEndpoint = { descriptor in
                existing.onEndpointChanged?(descriptor)
                rendererCallbacks.onEndpointChanged?(descriptor)
            }
        }

        let combinedFrame: RendererCallbacks.FrameHandler?
        if existing.onFrame == nil && rendererCallbacks.onFrame == nil {
            combinedFrame = nil
        } else {
            combinedFrame = { frame in
                existing.onFrame?(frame)
                rendererCallbacks.onFrame?(frame)
            }
        }

        updated.renderer = RendererCallbacks(
            onEndpointChanged: combinedEndpoint,
            onFrame: combinedFrame
        )
        return updated
    }

    /// Attaches a scene manager (RealityKit-backed or test double) to receive
    /// snapshot updates. The renderer replays the most recent snapshot when one
    /// exists so late attachments can catch up immediately.
    func attachSceneManager(_ manager: SceneManaging) {
        sceneManager = manager
        prepareSceneIfNeeded()
        if let snapshot = lastSnapshot, isRendererEnabled {
            manager.apply(snapshot: snapshot)
        }
    }

    /// Detaches the current scene manager, clearing tracked entities to keep
    /// lifecycle transitions deterministic.
    public func detachScene() {
        sceneManager?.reset()
        sceneManager = nil
        pendingScenePreparation = true
    }

    /// Explicitly clears tracked entities and cached snapshots. Useful for
    /// UI-driven resets that should clean the visual scene without touching the
    /// simulation state.
    public func resetScene() {
        lastSnapshot = nil
        pendingScenePreparation = true
        sceneManager?.reset()
    }

    // MARK: - Runtime Event Handling

    func receive(endpoint descriptor: NumenEngine.RendererEndpointDescriptor) {
        let wasRendererEnabled = isRendererEnabled
        let previousAutomaticallyCreatesDefaultScene = automaticallyCreatesDefaultScene
        endpoint = descriptor
        configuration = descriptor.configuration

        guard descriptor.isRendererEnabled && descriptor.state != .inactive else {
            resetScene()
            return
        }

        if pendingScenePreparation
            || !wasRendererEnabled
            || descriptor.configuration.automaticallyCreatesDefaultScene != previousAutomaticallyCreatesDefaultScene {
            pendingScenePreparation = true
        }
        prepareSceneIfNeeded()
    }

    func receive(frame: RendererFrame) {
        guard isRendererEnabled else { return }
        lastSnapshot = frame.snapshot
        prepareSceneIfNeeded()
        sceneManager?.apply(snapshot: frame.snapshot)
    }

    // MARK: - Helpers

    private var isRendererEnabled: Bool {
        endpoint?.isRendererEnabled ?? configuration.isRendererEnabled
    }

    private var automaticallyCreatesDefaultScene: Bool {
        endpoint?.configuration.automaticallyCreatesDefaultScene
            ?? configuration.automaticallyCreatesDefaultScene
    }

    private func prepareSceneIfNeeded() {
        guard let manager = sceneManager else {
            pendingScenePreparation = true
            return
        }

        guard pendingScenePreparation else { return }
        manager.prepareScene(automaticallyCreatesDefaultScene: automaticallyCreatesDefaultScene)
        pendingScenePreparation = false
    }
}
