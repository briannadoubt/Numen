# Debug UI (Entity Lists, Snapshots, Network Stats, Tick Timelines)

- **Phase:** Phase 8 — Tools, Extensibility & Developer Experience
- **Goal Reference:** Solidify the experience for developers building games on Numen
- **Status:** Not started
- **Owner:** TBD

## Objective
Deliver an in-engine debug interface (overlay or external window) visualizing live simulation data: active entities, snapshot contents, network metrics, and tick timelines to accelerate debugging.

## Acceptance Criteria
- UI can run on macOS/iOS and optionally as a headless web dashboard, ingesting diagnostics from runtime hooks.
- Panels display sortable entity lists, inspect component data, show snapshot/delta history, and chart latency/tick drift.
- Toggling the UI has minimal performance overhead and can be disabled in production builds.
- Integration tests (or manual verification script) confirm UI updates in sync with the simulation.

## Implementation Notes
- Reuse diagnostics metrics from Phases 4 & 6; expose transport-agnostic APIs so RealityKit overlay or external app can subscribe.
- Consider SwiftUI for rapid iteration but keep platform separation so server builds remain unaffected.

## References
- project/ROADMAP.md#phase-8-—-tools-extensibility--developer-experience
- README.md (Goals & Testing sections)
