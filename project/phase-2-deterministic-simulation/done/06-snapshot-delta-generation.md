# Snapshot & Delta Generation Logic

- **Phase:** Phase 2 — Deterministic Simulation Kernel
- **Goal Reference:** Build NumenSimulation as a headless, pure, deterministic runtime
- **Status:** Done/Complete
- **Owner:** TBD

## Objective
Add APIs within `NumenSimulation` to capture full snapshots from `WorldState`, compute deltas between ticks, and feed the results to networking/runtime layers.

## Acceptance Criteria
- Snapshot exporter converts the live world into the Phase 1 `WorldSnapshot` structure without leaking references.
- Delta builder compares snapshots deterministically and outputs `DeltaUpdate` objects ready for encoding (no compression yet).
- Hooks exist to request snapshots at configurable intervals or on demand (for debugging, replay, or networking needs).
- Unit/integration tests validate that applying deltas onto baseline snapshots reconstructs later states exactly.

## Implementation Notes
- Optimize for structural sharing to keep CPU/memory budgets in check.
- Provide instrumentation to measure snapshot sizes for future compression work.

## References
- project/ROADMAP.md#phase-2-—-deterministic-simulation-kernel
- project/ARCHITECTURE.md data-flow diagrams

## Work Notes
- [x] Snapshot exporter emits detached `WorldSnapshot` instances via `SnapshotDeltaGenerator`.
- [x] Delta builder produces deterministic `DeltaUpdate` payloads derived from prior snapshots.
- [x] Snapshot hooks support interval + on-demand triggers (see generator configuration + `requestSnapshotNow`).
- [x] Tests confirm deltas replay later states exactly (unit + integration suites).
- [x] Instrumentation captures snapshot sizing metrics (entity/components/payload byte counts).
