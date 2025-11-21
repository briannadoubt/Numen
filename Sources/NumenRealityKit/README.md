# NumenRealityKit

**Overview**
RealityKit-based rendering layer that visualizes simulation snapshots without becoming authoritative.

**Responsibilities**
- Implement `NumenRKRenderer` and entity spawn/despawn logic
- Handle interpolation, smoothing, and RealityKit camera helpers
- Maintain ID registry mapping simulation entities to RealityKit instances

**Dependencies**
- Depends on NumenCore + NumenRuntime; isolates RealityKit imports here
- No linkage back into simulation/networking to preserve separation

**Key APIs & Types**
- Renderer delegates/adapters exposed to runtime callbacks
- Utility factories for prototype entities and visual-only components

**Sample RealityKit App**
A minimal local preview looks like this:

```swift
import SwiftUI
import RealityKit
import Numen

@MainActor
final class PreviewCoordinator {
    let renderer = NumenRKRenderer()
    lazy var engine = NumenEngine(config: .singlePlayer, hooks: renderer.mergedHooks())

    func start(in arView: ARView) {
        renderer.attach(to: arView)
        Task { await engine.start() }
    }

    func stop() {
        Task { await engine.stop() }
        renderer.detachFromScene()
    }
}

struct LocalSimulationView: View {
    @State private var coordinator = PreviewCoordinator()

    var body: some View {
        ARViewContainer { arView in
            coordinator.start(in: arView)
        }
        .onDisappear {
            coordinator.stop()
        }
    }
}

struct ARViewContainer: UIViewRepresentable {
    let onReady: (ARView) -> Void

    func makeUIView(context: Context) -> ARView {
        let view = ARView(frame: .zero)
        onReady(view)
        return view
    }

    func updateUIView(_ uiView: ARView, context: Context) {}
}
```

Drop `LocalSimulationView` into a demo app target to see RealityKit entities follow authoritative snapshots emitted by `NumenEngine`.
On visionOS, call `renderer.attach(to: realityView.scene)` inside your `RealityView` content builder instead of using `ARView`.

**Testing Notes**
`Tests/NumenRealityKitTests` should cover renderer bindings and ID registry behavior; visual inspection lives in sample apps

**References**
- project/ARCHITECTURE.md
- project/ROADMAP.md
