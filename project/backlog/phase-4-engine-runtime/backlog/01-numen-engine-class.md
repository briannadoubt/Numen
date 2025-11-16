# `NumenEngine` Main Class

- **Phase:** Phase 4 — Engine Runtime (Coordinator)
- **Goal Reference:** Connect input, simulation, networking, and rendering
- **Status:** Not started
- **Owner:** TBD

## Objective
Implement the central runtime facade (`NumenEngine`) that wires configs, manages lifecycle (start/stop), and exposes high-level APIs for games to integrate via `import Numen`.

## Acceptance Criteria
- `NumenEngine` lives in `Sources/NumenRuntime` (re-exported through the facade) with initializers that take configuration objects from Phase 1.
- Provides lifecycle methods (`start`, `stop`, `pause`, `resume`) plus delegate/callback hooks.
- Owns references to simulation, networking, and renderer endpoints without leaking module internals.
- Documented threading expectations for the engine loop and callbacks.

## Implementation Notes
- Keep API surface minimal but future-proof for additional runners (server mode, background tasks).
- Provide sample usage snippet in README or integration tests.

## References
- project/ROADMAP.md#phase-4-—-engine-runtime-coordinator
- project/ARCHITECTURE.md sections 3.4 & 4
- README.md (NumenRuntime overview)
