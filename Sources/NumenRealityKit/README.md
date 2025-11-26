# NumenRealityKit

## Purpose
RealityKit-based renderer that visualizes authoritative snapshots without owning game logic. It translates runtime callbacks into RealityKit entities, debug overlays, and camera rigs for local previews, capture, and replay review.

## Dependency Graph
- Depends on NumenCore + NumenRuntime; isolates all RealityKit/SwiftUI imports here.
- Consumed by the Numen facade via renderer hooks; does not depend on NumenNetwork or NumenSimulation directly.
- Debug UI (SwiftUI overlay) consumes diagnostics emitted by `DebugDashboardRecorder` in NumenRuntime.

## Key Types & APIs
- `NumenRKRenderer`: main renderer; exposes `attach(to:)`, `detachFromScene()`, `receive(frame:)`, and `mergedHooks()` for runtime wiring.
- Configuration: `RealityKitHookConfiguration` (callback dispatch, renderer enablement) surfaced via the runtime configuration builder.
- Prototype + palette: `PrototypePalette`, `PrototypeStyle`, and helpers to spawn placeholder meshes for early previews.
- Camera rigs: `CameraRigHelper` + `CameraRigConfiguration` for orbit/chase/free-fly presets driven by runtime snapshots.
- Debug UI: `DebugDashboardView` (SwiftUI overlay) that renders state from `DebugDashboardRecorder` even when RealityKit is disabled.

## Extension Points
- Provide custom art by conforming to `RealityKitEntityProviding` and passing the provider into `renderer.attach(to:entityProvider:)`.
- Toggle overlays (selection outlines, hit flashes, trajectory lines, debug billboards) via `RealityKitHookConfiguration.visuals` to drive debug UI/replay sessions.
- Implement additional camera behaviors by wrapping `CameraRigHelper` or swapping configs at runtime.

## Typical Usage
Attach a renderer + camera rig to an ARView:
```swift
import SwiftUI
import RealityKit
import Numen

@MainActor
final class PreviewCoordinator {
    let renderer = NumenRKRenderer()
    let rig = CameraRigHelper(configuration: .orbit())
    lazy var engine = NumenEngine(configuration: .singlePlayer, hooks: renderer.mergedHooks())

    func start(in arView: ARView) {
        renderer.attach(to: arView)
        rig.install(in: arView.scene)
        Task { await engine.start() }
    }
}
```

Preview prototype meshes without a running runtime:
```swift
let palette = PrototypePalette(player: .player, npc: .neutral)
renderer.attachPrototypes(to: arView, palette: palette)
renderer.receive(frame: PrototypeSceneDemo.sampleFrame())
```

Add the SwiftUI debug dashboard to inspect snapshots, transports, and tick timing during replay or live runs:
```swift
let dashboard = DebugDashboardRecorder(isEnabled: true)
let hooks = dashboard.mergedHooks(with: renderer.mergedHooks())
let engine = NumenEngine(configuration: .singlePlayer, hooks: hooks)

DebugDashboardView(stateStream: dashboard.stream())
```

## Testing Guidance
- Cover renderer bindings, ID registry behavior, and hook dispatch in `Tests/NumenRealityKitTests`.
- Visual/manual validation lives in sample app targets; keep deterministic data paths so replay captures stay stable.

## Tooling & References
- See `project/ARCHITECTURE.md` for renderer boundaries and callback flow.
- See `project/ROADMAP.md` (Phase 8) for debug UI + replay milestones; overlays and dashboard features align with those goals.
- Debug UI + replay plumbing relies on runtime hooks and stable snapshots emitted by lower layers.
