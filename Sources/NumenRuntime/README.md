# NumenRuntime

**Overview**
Coordinator that ties input, simulation, networking, and rendering together via `NumenEngine`.

**Responsibilities**
- Implement `NumenEngine` lifecycle, scheduling, and diagnostics
- Route commands to the simulation and snapshots to renderers/network transports
- Provide hooks for host/client/server authority modes

**Dependencies**
- Depends on NumenCore, NumenSimulation, NumenNetwork (and indirectly Axis via Core/Simulation)
- Exposes renderer callbacks but should not import RealityKit directly

**Key APIs & Types**
- `NumenEngine` and its configuration surface
- `NumenEngine.Hooks` + `RendererCallbacks`/`RendererDelegate` for lifecycle + renderer callbacks
- `DiagnosticsCallbacks` + `RuntimeDiagnosticsSnapshot` for metrics + logging
- `NumenEngine.SubsystemStatus` snapshots
- Tick scheduler + logging/diagnostics interfaces

**Testing Notes**
Use `Tests/NumenRuntimeTests` for scheduler/unit coverage and `Tests/NumenIntegrationTests` for full-loop scenarios.

**Sample Usage**

```swift
import Numen

let renderer = LoggingRenderer(label: "phase-4-sample")
let hooks = NumenEngine.Hooks(
    onStateChanged: { state, _ in print("Engine transitioned to \(state)") },
    renderer: .init(delegate: renderer),
    diagnostics: .init { snapshot in
        print("Frame \(snapshot.loopSample.frameIndex) lag=\(snapshot.loopSample.lagAfterFrame.rawValue)µs")
    }
)

let engine = NumenEngine(config: .singlePlayer, hooks: hooks)
await engine.enqueueInput(.button(playerID: UUID(), key: .w, pressed: true))

await engine.start()

let status = await engine.subsystemStatus()
print("Renderer enabled: \(status.renderer.isRendererEnabled)")

// Drive a few deterministic frames without waiting on wall-clock time.
_ = await engine.runTestFrames(3)
await engine.stop()

// Renderer callbacks dispatch according to `EngineConfiguration.renderer.callbackDispatch`:
// - `.mainActor` ensures callbacks run on the main actor (recommended for RealityKit).
// - `.detached` hops to a detached task.
// - `.automatic` uses the main actor when `automaticallyCreatesDefaultScene` is true.
```

**High-Level Configuration Builder**

```swift
let configuration = NumenEngine.Configuration.client
    .tickRate(90)
    .transport(.commands, endpoint: .init(host: "192.168.0.42", port: 9_000))
    .rendererEnabled(true, callbackDispatch: .mainActor)
    .diagnosticsVerbosity(.debug)

let engine = NumenEngine(configuration: configuration)
```

**References**
- project/ARCHITECTURE.md
- project/ROADMAP.md
