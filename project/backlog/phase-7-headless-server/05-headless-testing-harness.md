# Headless Simulation Testing Harness

- **Phase:** Phase 7 — Headless Server Support
- **Goal Reference:** Support dedicated authoritative servers
- **Status:** Not started
- **Owner:** TBD

## Objective
Create tooling/tests that launch `NumenServer` in-process, feed scripted command logs, and verify deterministic outcomes without graphics, ensuring server builds can be CI-tested and profiled.

## Acceptance Criteria
- Harness supports CLI scenarios (e.g., `make ACTION=test TARGET=NumenServerHarness`).
- Tests assert consistent snapshots/deltas and report performance metrics (tick duration, memory)
- Integration with CI ensures headless regressions block merges.
- Documentation instructs developers how to run local load tests.

## Implementation Notes
- May reuse simulation determinism fixtures from Phase 2 but adapt for networking/server context.
- Provide ability to capture network trace logs for debugging.

## References
- project/ROADMAP.md#phase-7-—-headless-server-support
- project/ARCHITECTURE.md testing strategy
