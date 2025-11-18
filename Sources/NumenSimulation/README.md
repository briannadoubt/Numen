# NumenSimulation

**Overview**
Deterministic, headless simulation kernel responsible for maintaining world state and applying player commands.

**Responsibilities**
- Own `WorldState`, `EntityState`, and deterministic stepping system
- Consume Axis-derived commands (via NumenCore) and mutate authoritative state
- Emit snapshots/deltas consumed by networking/runtime

**Dependencies**
- Depends on NumenCore and AxisCore
- Remains free of RealityKit, UIKit/AppKit, and networking concerns

**Key APIs & Types**
- `SimulationInputBuffer` scaffolding (to be replaced by full tick pipeline)
- `FixedTimeStepStepper` deterministic loop controller that accumulates host deltas and advances `WorldState`

**Testing Notes**
Use `Tests/NumenSimulationTests` for determinism suites and headless harnesses; integration flows live in `Tests/NumenIntegrationTests`.

**References**
- project/ARCHITECTURE.md
- project/ROADMAP.md
