# Runtime Callbacks For Renderers

- **Phase:** Phase 4 — Engine Runtime (Coordinator)
- **Goal Reference:** Connect input, simulation, networking, and rendering
- **Status:** Not started
- **Owner:** TBD

## Objective
Expose a clean callback/delegate API that feeds authoritative snapshots/deltas into rendering layers (RealityKit now, other front ends later) without coupling them to simulation internals.

## Acceptance Criteria
- `NumenEngine` accepts a renderer delegate or closure interface defined in `NumenRuntime`.
- Callbacks deliver consistent data (snapshot, delta, tick metadata) and indicate whether data is authoritative or predicted.
- Threading expectations documented so RealityKit integration knows which queue to use.
- Sample stub renderer (Phase 4 sample app) logs callback invocations.

## Implementation Notes
- Keep interface abstract enough for additional renderers (Metal, headless visualizers) to plug in.
- Provide default no-op implementation so engine runs without a renderer for dedicated servers.

## References
- project/ROADMAP.md#phase-4-—-engine-runtime-coordinator
- project/ARCHITECTURE.md rendering flow
