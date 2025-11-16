# Fixed-Timestep Stepping System

- **Phase:** Phase 2 — Deterministic Simulation Kernel
- **Goal Reference:** Build NumenSimulation as a headless, pure, deterministic runtime
- **Status:** Not started
- **Owner:** TBD

## Objective
Implement a deterministic fixed-delta stepper that advances `WorldState` based on `SimTime` inputs and produces predictable tick updates regardless of host platform frame rate.

## Acceptance Criteria
- Stepper accepts `deltaTime`, accumulates lag, and processes fixed ticks while exporting leftover time for the runtime loop.
- Hooks emit tick events for logging/testing.
- Behavior validated via unit tests that feed varying `deltaTime` sequences and confirm tick counts.
- Integrates with config structs to honor target tick rates.

## Implementation Notes
- Consider pure functions for easier determinism testing.
- Provide instrumentation (metrics/tracing) for later diagnostics.

## References
- project/ROADMAP.md#phase-2-—-deterministic-simulation-kernel
- project/ARCHITECTURE.md engine flow diagrams
