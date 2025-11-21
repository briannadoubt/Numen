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
- `NumenEngine.Hooks` for lifecycle/renderer callbacks
- `NumenEngine.SubsystemStatus` snapshots
- Tick scheduler + logging/diagnostics interfaces

**Testing Notes**
Use `Tests/NumenRuntimeTests` for scheduler/unit coverage and `Tests/NumenIntegrationTests` for full-loop scenarios.

**Sample Usage**

```swift
import Numen

let hooks = NumenEngine.Hooks(
    onStateChanged: { state, _ in print("Engine transitioned to \(state)") },
    onRendererEvent: { event in
        if case let .snapshotEmitted(emission) = event {
            print("Renderer received snapshot at tick \(emission.snapshot.tick.rawValue)")
        }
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
```

**References**
- project/ARCHITECTURE.md
- project/ROADMAP.md
