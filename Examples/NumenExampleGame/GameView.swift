#if canImport(SwiftUI) && canImport(RealityKit)
import SwiftUI
import RealityKit
import Numen
#if os(macOS)
import AppKit
#else
import UIKit
#endif

@MainActor
final class GameViewModel: ObservableObject {
    @Published var mode: ExampleGameMode = .singlePlayer
    @Published var status: String = "Not started"

    let renderer = NumenRKRenderer()

    private var bootstrap = ExampleGameBootstrap(mode: .singlePlayer)
    private var engine: NumenEngine?
    private var inputDriver: ExampleInputDriver?

    func start() {
        Task { await rebuildEngine() }
    }

    func rebuildEngine() async {
        inputDriver?.stopPulsing()
        if let engine { await engine.stop() }

        bootstrap = ExampleGameBootstrap(mode: mode)
        let hooks = renderer.mergedHooks()
        let engine = bootstrap.makeEngine(rendererHooks: hooks)
        self.engine = engine
        let inputDriver = ExampleInputDriver(engine: engine, playerUUID: bootstrap.playerUUID)
        self.inputDriver = inputDriver

        await bootstrap.seedWorld(engine)
        await engine.start()
        status = "Running (\(mode.title))"
    }

    func move(_ direction: ExampleInputDriver.Direction) {
        inputDriver?.pulse(direction)
    }

    func stopMovement() {
        inputDriver?.stopPulsing()
    }

    func interact() {
        inputDriver?.triggerInteract()
    }
}

struct GameView: View {
    @StateObject private var model = GameViewModel()

    var body: some View {
        ZStack(alignment: .bottom) {
            RendererView(renderer: model.renderer)
                .ignoresSafeArea()

            VStack(spacing: 12) {
                modePicker
                controls
            }
            .padding()
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
            .padding()
        }
        .task { model.start() }
    }

    private var modePicker: some View {
        HStack {
            Text(model.status)
                .font(.headline)
                .frame(maxWidth: .infinity, alignment: .leading)
            Picker("Mode", selection: $model.mode) {
                ForEach(ExampleGameMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 320)
            Button("Apply") { Task { await model.rebuildEngine() } }
                .buttonStyle(.borderedProminent)
        }
    }

    private var controls: some View {
        HStack(spacing: 16) {
            VStack(spacing: 8) {
                Button { model.move(.forward) } label: { controlLabel("Forward", systemName: "arrow.up") }
                HStack(spacing: 8) {
                    Button { model.move(.left) } label: { controlLabel("Left", systemName: "arrow.left") }
                    Button { model.move(.right) } label: { controlLabel("Right", systemName: "arrow.right") }
                }
                Button { model.move(.backward) } label: { controlLabel("Back", systemName: "arrow.down") }
            }

            VStack(spacing: 8) {
                Button { model.interact() } label: { controlLabel("Interact", systemName: "hand.point.up.left.fill") }
                Button { model.stopMovement() } label: { controlLabel("Stop", systemName: "pause.fill") }
            }
        }
        .buttonStyle(.bordered)
    }

    private func controlLabel(_ title: String, systemName: String) -> some View {
        Label(title, systemImage: systemName)
            .frame(minWidth: 90)
    }
}

struct RendererView: View {
    let renderer: NumenRKRenderer

    var body: some View {
        RealityKitView(renderer: renderer)
            .onDisappear { renderer.detachFromScene() }
    }
}

private struct RealityKitView: View {
    let renderer: NumenRKRenderer

    var body: some View {
        #if os(iOS)
        IOSView(renderer: renderer)
        #elseif os(macOS)
        MacView(renderer: renderer)
        #else
        Text("RealityKit view not supported on this platform")
        #endif
    }

    #if os(iOS)
    @MainActor
    private struct IOSView: UIViewRepresentable {
        let renderer: NumenRKRenderer

        func makeUIView(context: Context) -> ARView {
            let view = ARView(frame: .zero)
            renderer.attach(to: view)
            return view
        }

        func updateUIView(_ uiView: ARView, context: Context) {}
    }
    #endif

    #if os(macOS)
    @MainActor
    private struct MacView: NSViewRepresentable {
        let renderer: NumenRKRenderer

        func makeNSView(context: Context) -> ARView {
            let view = ARView(frame: .zero)
            renderer.attach(to: view)
            return view
        }

        func updateNSView(_ nsView: ARView, context: Context) {}
    }
    #endif
}
#endif
