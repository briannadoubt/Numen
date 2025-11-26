# NumenRuntime

## Purpose
Runtime coordinator that wires input, simulation, networking, and rendering together behind the `NumenEngine` API. Provides lifecycle management, scheduling, diagnostics, replay hooks, and renderer/transport integration points.

## Dependency Graph
- Depends on NumenCore, NumenSimulation, NumenNetwork (and Axis indirectly through Core/Simulation).
- Emits callbacks consumed by NumenRealityKit or other renderers; exports facade symbols through `Numen`.
- Does not import RealityKit directly to keep renderers pluggable.

## Key Types & APIs
- `NumenEngine`: public entry point with `start()`, `stop()`, `enqueueInput`, `runTestFrames`, and `subsystemStatus()`.
- Configuration: value-type `EngineConfiguration` plus fluent builder `NumenEngine.Configuration` (`.singlePlayer`, `.host`, `.client`, `.dedicatedServer`).
- Hooks: `NumenEngine.Hooks` with `RendererCallbacks`, `RendererDelegate`, `DiagnosticsCallbacks`, and scheduling hints for transports/renderers.
- Diagnostics & Replay: `RuntimeDiagnosticsSnapshot`, `DebugConfiguration`, `ReplayConfiguration`, `DebugDashboardRecorder` for debug UI/export, and `SubsystemStatus` snapshots for health.

## Extension Points
- Supply custom renderers by populating `hooks.renderer` (RealityKit, headless logging, capture replay frames).
- Attach transports or authority strategies by mutating `NetworkConfiguration` in the fluent builder; transports advertise scheduling via `NetworkTransportConfiguration`.
- Pipe diagnostics into dashboards or CI by installing `DebugDashboardRecorder` hooks or by consuming `RuntimeDiagnosticsSnapshot` in tests.
- Toggle replay/recording (`ReplayConfiguration`) to capture deterministic sessions for later inspection or visualization.

## Typical Usage
Create a single-player engine and attach a renderer + debug dashboard:
```swift
import Numen

let renderer = NumenRKRenderer()
let dashboard = DebugDashboardRecorder(isEnabled: true)

let rendererHooks = renderer.mergedHooks()
let hooks = dashboard.mergedHooks(with: rendererHooks)
let engine = NumenEngine(configuration: .singlePlayer, hooks: hooks)

Task {
    await engine.start()
    _ = await engine.runTestFrames(3)
    print(await engine.subsystemStatus())
}
```

Configure multiplayer transports + replay recording:
```swift
let configuration = NumenEngine.Configuration.host
    .transport(.commands, endpoint: .init(host: "10.0.0.12", port: 9_000, transport: .udp))
    .transport(.snapshots, endpoint: .init(host: "10.0.0.12", port: 9_001, transport: .udp))
    .transport(.timeSync, endpoint: .init(host: "10.0.0.12", port: 9_002, transport: .udp))
    .rendererEnabled(true, callbackDispatch: .mainActor)
    .replay { $0.isRecordingEnabled = true }

let engine = NumenEngine(configuration: configuration)
```

## Testing Guidance
- Scheduler/unit coverage in `Tests/NumenRuntimeTests` (tick cadence, status snapshots, hook ordering).
- Cross-module flows in `Tests/NumenIntegrationTests` (input → simulation → networking → renderer).
- When adding hooks or config fields, extend tests to assert DebugDashboard/Replayer still receive consistent metadata.

## Tooling & References
- See `project/ARCHITECTURE.md` for runtime orchestration and renderer boundaries.
- See `project/ROADMAP.md#phase-8-—-tools-extensibility--developer-experience` for debug UI + replay goals.
- Debug UI: `DebugDashboardRecorder` (headless) and RealityKit overlays consume runtime hooks for live inspection.
