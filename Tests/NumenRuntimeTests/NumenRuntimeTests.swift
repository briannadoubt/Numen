import Testing
@testable import NumenRuntime

@Test func desktopPresetHooksRealityKit() async throws {
    let config = NumenEngine.Config.defaultDesktop
    #expect(config.renderer.isRendererEnabled)
    #expect(config.networking.authorityMode == .hostAuthority)
    #expect(config.networking.endpoint(for: .commands)?.host == "127.0.0.1")
}

@Test func dedicatedServerPresetDisablesRenderer() async throws {
    let config = NumenEngine.Config.defaultDedicatedServer
    #expect(config.renderer.isRendererEnabled == false)
    #expect(config.networking.authorityMode == .dedicatedServer)
    #expect(config.networking.dedicatedServer?.regionHint == "iad")
    #expect(config.networking.endpoint(for: .discovery)?.usesTLS == true)
}

@Test func engineDescriptorReflectsConfiguration() async throws {
    let engine = NumenEngine(config: .defaultDesktop)
    let descriptor = await engine.descriptor()
    #expect(descriptor.state == .idle)
    #expect(descriptor.authorityMode == .hostAuthority)
    #expect(descriptor.predictionEnabled)
    #expect(descriptor.tickRate == 60)
    #expect(descriptor.networkEndpoints.count == 3)
}

@Test func engineStateTransitions() async throws {
    let engine = NumenEngine(config: .defaultDevice)
    await engine.start()
    await engine.pause()
    var state = await engine.state
    #expect(state == .paused)
    await engine.resume()
    await engine.stop()
    state = await engine.state
    #expect(state == .stopped)
}

@Test func hooksRelayLifecycleNotifications() async throws {
    let recorder = LifecycleRecorder()
    let hooks = NumenEngine.Hooks(onStateChanged: { state, _ in
        Task { await recorder.append(state) }
    })
    let engine = NumenEngine(config: .defaultDesktop, hooks: hooks)

    await engine.start()
    await engine.stop()
    try await Task.sleep(for: .milliseconds(10))

    let recorded = await recorder.states
    #expect(recorded == [.running, .stopped])
}

@Test func subsystemStatusReflectsConfiguration() async throws {
    let engine = NumenEngine(config: .defaultDedicatedServer)
    let status = await engine.subsystemStatus()
    #expect(status.simulation.tickRate == 30)
    #expect(status.networking.authorityMode == .dedicatedServer)
    let configuredEndpoints = status.networking.endpoints.compactMap { $0.endpoint }
    #expect(configuredEndpoints.count == 4)
    #expect(status.renderer.isRendererEnabled == false)

    let descriptor = await engine.rendererEndpointDescriptor()
    #expect(descriptor.state == .inactive)
}

actor LifecycleRecorder {
    private var storage: [NumenEngine.State] = []

    func append(_ state: NumenEngine.State) {
        storage.append(state)
    }

    var states: [NumenEngine.State] {
        storage
    }
}
