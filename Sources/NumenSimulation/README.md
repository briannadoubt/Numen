# NumenSimulation

## Purpose
Deterministic, headless simulation kernel that owns authoritative world state, applies player commands, and emits snapshots/deltas for networking and rendering consumers.

## Dependency Graph
- Depends on NumenCore (ticks, IDs, snapshots, configs) and AxisCore for raw input payloads.
- Feeds NumenNetwork with deltas/snapshots and NumenRuntime with stepping hooks.
- No RealityKit, UI, or transport dependencies.

## Key Types & APIs
- State containers: `WorldState`, `EntityState`, `CollisionSpace`, `ComponentRegistry`.
- Deterministic stepping: `FixedTimeStepStepper` with `Hooks` + `Metrics` for lag budgeting.
- Input ingestion: `SimulationInputBuffer` plus `InputApplication` to turn Axis-derived payloads into `PlayerCommand` batches.
- Delta + snapshot utilities: `SnapshotDeltaGenerator` for diff-friendly networking/replay.

## Extension Points
- Add new gameplay systems by conforming to `ComponentSystem` and registering with the `ComponentRegistry` inside `WorldState`.
- Extend `InputApplication` to translate richer input schemas into authoritative commands.
- Customize stepper hooks (`FixedTimeStepStepper.Hooks`) to surface per-tick telemetry into the runtime’s diagnostics or replay recorder.

## Typical Usage
```swift
import NumenCore
import NumenSimulation

var world = WorldState()
var stepper = FixedTimeStepStepper(configuration: SimulationConfiguration())
let input = SimulationInputBuffer()
input.enqueueKeyboardEvent(playerID: UUID(), key: .space, pressed: true)

let hostDelta = SimTime.seconds(1.0 / 60.0)
let _ = stepper.step(worldState: &world, deltaTime: hostDelta)
// Feed emitted snapshots/deltas to networking or renderer hooks via NumenRuntime.
```

## Testing Guidance
- Keep determinism-focused suites in `Tests/NumenSimulationTests` (stepper lag math, delta generation, system side effects).
- Integration flows that combine runtime + renderer belong in `Tests/NumenIntegrationTests`.
- Seed randomness via `WorldState.parameters.randomSeed` so replay/debug captures stay reproducible.

## Tooling & References
- See `project/ARCHITECTURE.md` for simulation boundaries and world data model.
- See `project/ROADMAP.md#phase-8-—-tools-extensibility--developer-experience` for debug UI/replay expectations.
- Debug dashboard + replay streams originate from the tick hooks here and are consumed by NumenRuntime/RealityKit.
