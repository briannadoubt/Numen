# WorldState Container

- **Phase:** Phase 2 — Deterministic Simulation Kernel
- **Goal Reference:** Build NumenSimulation as a headless, pure, deterministic runtime
- **Status:** Not started
- **Owner:** TBD

## Objective
Implement the top-level `WorldState` struct/class that owns entity collections, global simulation parameters, and tick metadata for the deterministic loop.

## Acceptance Criteria
- `WorldState` lives inside `NumenSimulation` and imports only `NumenCore` plus Axis types as needed.
- Provides APIs for querying/storing entities, global simulation time, and pending events.
- Supports copy-on-write or snapshotting semantics compatible with delta generation.
- Documented invariants cover determinism requirements (e.g., ordering, randomness sources).

## Implementation Notes
- Consider using value types plus dedicated storage objects for performance.
- Hook into serialization scaffolding to export entire state for debugging.

## References
- project/ROADMAP.md#phase-2-—-deterministic-simulation-kernel
- project/ARCHITECTURE.md sections 3.2 & 5
