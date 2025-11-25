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
- Prototype palette helpers for quick unlit capsule/cube placeholders
- Visual overlay system (selection outlines, hit flashes, trajectory lines, debug billboards) that
  reads snapshot metadata without mutating authoritative state. Toggle via
  `RealityKitHookConfiguration.visuals`.
- Debug dashboard: `DebugDashboardRecorder` (headless metrics stream) + `DebugDashboardView`
  (SwiftUI overlay) to inspect entities, snapshot history, network stats, and tick timelines on
  macOS/iOS. The recorder also emits JSON for external web dashboards when RealityKit is absent.
- Camera rig helpers (`CameraRigHelper`) for orbit/chase/free-fly rigs backed by `WorldSnapshot` targets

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

To preview placeholder meshes without spinning up the runtime, attach the prototype palette and replay
the built-in sample frame:

```swift
let palette = PrototypePalette(
    player: .player,
    npc: PrototypeStyle(mesh: .cube(edge: 0.12), color: PrototypeColor(red: 0.98, green: 0.58, blue: 0.25)),
    neutral: .neutral
)

renderer.attachPrototypes(to: arView, palette: palette)
renderer.receive(frame: PrototypeSceneDemo.sampleFrame())
```

Swap in custom art later by implementing `RealityKitEntityProviding` and passing your provider into
`renderer.attach(to:entityProvider:)`. The scene manager calls `updateEntity(_:for:)` on every upsert,
so you can retint or relabel entities as gameplay flags change.

On visionOS, call `renderer.attach(to: realityView.scene)` inside your `RealityView` content builder instead of using `ARView`.

**Camera Rigs + Runtime Swapping**
Attach a camera rig to the RealityKit scene and toggle presets at runtime. Manual controls can be driven by keyboard/controller input, while ARView-backed device motion can be passed via `deviceMotionTransform`.

```swift
let orbitRig = CameraRigHelper(configuration: .orbit())

struct RigDemoView: View {
    @State private var rigConfig = CameraRigConfiguration.orbit()
    private let renderer = NumenRKRenderer()
    private let engine = NumenEngine(config: .singlePlayer)
    private let rig = orbitRig

    var body: some View {
        ARViewContainer { arView in
            renderer.attach(to: arView)
            rig.install(in: arView.scene)
            Task { await engine.start(hooks: renderer.mergedHooks()) }
        }
        .toolbar {
            Button("Orbit") { rig.updateConfiguration(.orbit()) }
            Button("Chase") { rig.updateConfiguration(.chase()) }
            Button("Free Fly") { rig.updateConfiguration(.freeFly()) }
        }
    }
}

// Feed snapshots from renderer callbacks
renderer.callbacks.onFrame = { frame in
    Task { @MainActor in
        rig.update(with: frame.snapshot)
    }
}
```

**Testing Notes**
`Tests/NumenRealityKitTests` should cover renderer bindings and ID registry behavior; visual inspection lives in sample apps

**References**
- project/ARCHITECTURE.md
- project/ROADMAP.md
