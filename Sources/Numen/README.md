# Numen Facade

## Purpose
Single import surface that re-exports the underlying engine modules so games interact with a concise, stable API: `import Numen` exposes core types, simulation, networking, runtime, and RealityKit renderer hooks.

## Dependency Graph
- Re-exports NumenCore → NumenSimulation → NumenNetwork → NumenRuntime → NumenRealityKit.
- No direct Axis, UIKit/AppKit, or RealityKit usage; facade stays dependency-light.

## Key Types & APIs
- `NumenEngine` lifecycle plus fluent `NumenEngine.Configuration` presets.
- Renderer hooks via `NumenRKRenderer` (RealityKit) and diagnostics (`DebugDashboardRecorder`, `DebugDashboardView`).
- Shared types from Core (IDs, ticks, snapshots), Simulation (world/state stepping), and Network (transports, packets).

## Extension Points
- Provide custom renderers or transports while keeping the game code pointed at `NumenEngine` and facade exports.
- Add game-specific helpers as facade utilities without leaking downhill module details.

## Typical Usage
```swift
import Numen

let renderer = NumenRKRenderer()
let hooks = renderer.mergedHooks()

let engine = NumenEngine(configuration: .singlePlayer, hooks: hooks)
Task {
    await engine.start()
    await engine.enqueueInput(.button(playerID: UUID(), key: .w, pressed: true))
}
```

## Testing Guidance
- Exercise facade-level flows in `Tests/NumenIntegrationTests` to ensure re-exported APIs stay wired correctly.
- When adding facade helpers, mirror coverage with integration scenarios that include renderer + transport hooks.

## Tooling & References
- See `project/ARCHITECTURE.md` for module layering and facade responsibilities.
- See `project/ROADMAP.md` (Phase 8) for documentation + developer experience goals.
- Debug UI/replay helpers live in NumenRuntime/RealityKit and are reachable through the facade imports.
