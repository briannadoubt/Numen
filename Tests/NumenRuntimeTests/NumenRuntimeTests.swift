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
    #expect(descriptor.authorityMode == .hostAuthority)
    #expect(descriptor.predictionEnabled)
    #expect(descriptor.tickRate == 60)
    #expect(descriptor.networkEndpoints.count == 3)
}

@Test func engineStateTransitions() async throws {
    let engine = NumenEngine(config: .defaultDevice)
    await engine.start()
    await engine.stop()
    let state = await engine.state
    #expect(state == .stopped)
}
