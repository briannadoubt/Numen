# Simulation Determinism Test Suite

- **Phase:** Phase 2 — Deterministic Simulation Kernel
- **Goal Reference:** Build NumenSimulation as a headless, pure, deterministic runtime
- **Status:** In Progress
- **Owner:** TBD

## Objective
Author automated tests proving that identical command sequences applied to the simulation produce identical world states, ensuring regressions are caught before networking/runtime layers integrate.

## Acceptance Criteria
- New tests live under `Tests/NumenSimulationTests` (or integration equivalent) and run via `make ACTION=test`.
- Harness feeds recorded command logs and compares serialized snapshots/deltas for equality.
- Tests run deterministically on macOS and Linux in CI.
- Failures emit useful diffs (entity IDs, component mismatches) to speed debugging.

## Implementation Notes
- Consider CLI fixtures for recorded logs that future phases can reuse.
- Document seeding strategy for any pseudo-random elements.

## Working Notes
- [ ] Tests live under `Tests/NumenSimulationTests` or integration equivalent
- [ ] Harness replays recorded command logs and diffs serialized snapshots/deltas
- [ ] Deterministic across macOS + Linux (document seed handling)
- [ ] Failure messaging highlights entity/component mismatches

## References
- project/ROADMAP.md#phase-2-—-deterministic-simulation-kernel
- project/ARCHITECTURE.md (Testing strategy section)
