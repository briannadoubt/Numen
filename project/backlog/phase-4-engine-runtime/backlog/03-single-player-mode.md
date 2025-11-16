# Single-Player Mode

- **Phase:** Phase 4 — Engine Runtime (Coordinator)
- **Goal Reference:** Connect input, simulation, networking, and rendering
- **Status:** Not started
- **Owner:** TBD

## Objective
Enable `NumenEngine` to run entirely locally without network synchronization, driving simulation and optional renderer from host input.

## Acceptance Criteria
- Engine configuration exposes `.singlePlayer` preset wiring mock/local transports only as needed.
- Gameplay loop polls Axis input (or stub) and advances simulation/delivers snapshots to renderer callbacks.
- Integration sample (CLI or minimal app) demonstrates the flow.
- Tests verify that disabling networking paths does not crash and that runtime still emits deterministic ticks.

## Implementation Notes
- This mode forms the baseline for regression testing; keep dependencies minimal.
- Provide toggles for enabling instrumentation even in single-player for debugging.

## References
- project/ROADMAP.md#phase-4-—-engine-runtime-coordinator
- project/ARCHITECTURE.md sections 6 & 7
