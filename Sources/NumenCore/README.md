# NumenCore

## Purpose
Foundation layer shared by every other Numen module. Hosts deterministic math primitives, identifiers, configuration structs, and Axis input shims that higher layers reuse without pulling in rendering or networking dependencies.

## Dependency Graph
- Depends on `AxisCore` for input events.
- Consumed by NumenSimulation → NumenNetwork → NumenRuntime → NumenRealityKit → Numen facade.
- No dependencies on UI frameworks or RealityKit.

## Key Types & APIs
- Time + tick primitives: `Tick`, `SimTime`, `LatencySample`, `PredictionWindow`.
- Identity + serialization: `EntityID`, `PlayerID`, `ComponentIdentifier`, `WorldSnapshot` with stable encoding for deltas/replay.
- Input bridge: `PlayerCommandPayload` and `PlayerCommand.fromAxisPayload` to turn Axis events into canonical commands.
- Configuration surfaces: `EngineConfiguration`, `NetworkConfiguration`, `RealityKitHookConfiguration`, `ReplayConfiguration` shared across modules.

## Extension Points
- Add new command shapes by extending Axis `InputEvent` usage and mapping to `PlayerCommandPayload` before the runtime canonicalizes it.
- Register component identifiers and snapshot metadata that downstream renderers can consume (e.g., debug overlays, replay tags) without mutating authoritative state.
- Introduce config presets by layering on `EngineConfiguration` defaults; higher layers pick them up via the fluent builder in NumenRuntime.

## Typical Usage
```swift
import AxisCore
import NumenCore

let payload = PlayerCommandPayload.button(playerID: UUID(), key: .w, pressed: true)
let command = payload.canonicalCommand(
    playerID: PlayerID(rawValue: UUID()),
    tick: .zero,
    issuedAt: .zero
)
// Feed `command` into the simulation or network pipeline.
```

## Testing Guidance
- Add deterministic unit coverage in `Tests/NumenCoreTests` for math helpers, IDs, serialization, and command validation.
- When introducing new command schemas or snapshot fields, add round-trip tests so replay/debug tools remain stable.

## Tooling & References
- See `project/ARCHITECTURE.md` for the downhill dependency rules and shared type ownership.
- See `project/ROADMAP.md` (Phase 8) for documentation and tooling goals.
- Debug/replay consumers in NumenRuntime and NumenRealityKit rely on the stable snapshots and IDs defined here.
