# Tick Scheduling (Game Loop)

- **Phase:** Phase 4 — Engine Runtime (Coordinator)
- **Goal Reference:** Connect input, simulation, networking, and rendering
- **Status:** Not started
- **Owner:** TBD

## Objective
Develop the runtime scheduler that repeatedly polls input, advances the fixed-timestep simulation, pumps networking, and dispatches renderer updates according to configuration.

## Acceptance Criteria
- Scheduler honors desired tick rates and reconciles host frame time drift via sleep/spin strategies.
- Loop integrates simulation stepping API from Phase 2 and triggers packet send/receive operations between ticks.
- Supports instrumentation (timing metrics, warnings on overruns) feeding into diagnostics deliverable.
- Unit/integration tests simulate multiple ticks verifying ordering of subsystems.

## Implementation Notes
- Evaluate Swift Concurrency vs. manual threading; initial version may run on a single thread for determinism.
- Provide hooks for headless/server mode reuse in Phase 7.

## References
- project/ROADMAP.md#phase-4-—-engine-runtime-coordinator
- project/ARCHITECTURE.md engine flow diagrams
