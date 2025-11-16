# Expanded Test Coverage

- **Phase:** Phase 9 — Polishing & Stability
- **Goal Reference:** Prepare Numen as a reusable engine for multiple shipped games
- **Status:** Not started
- **Owner:** TBD

## Objective
Broaden test suites across all modules (unit + integration) to cover edge cases discovered during development, ensuring engine stability for multiple shipped projects.

## Acceptance Criteria
- Test plan enumerates coverage gaps per module and adds new cases (stress, soak, fuzz) accordingly.
- CI enforces running `make ACTION=test` plus scenario-specific suites (determinism, networking, headless server, renderer).
- Code coverage reports generated and tracked over time.
- Flaky tests identified and fixed or quarantined with follow-up issues.

## Implementation Notes
- Use replay system to feed deterministic scenarios into tests for reproducibility.
- Document how contributors should add new tests and update coverage metrics.

## References
- project/ROADMAP.md#phase-9-—-polishing--stability
- project/ARCHITECTURE.md testing strategy
