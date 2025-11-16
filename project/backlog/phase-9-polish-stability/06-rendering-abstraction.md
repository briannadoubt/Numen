# Rendering Abstraction Points For Future Non-RealityKit Frontends

- **Phase:** Phase 9 — Polishing & Stability
- **Goal Reference:** Prepare Numen as a reusable engine for multiple shipped games
- **Status:** Not started
- **Owner:** TBD

## Objective
Generalize renderer interfaces so alternative frontends (Metal, SceneKit, custom GPU) can integrate without modifying simulation/runtime layers, ensuring NumenRealityKit is just one implementation.

## Acceptance Criteria
- Renderer protocol extracted from existing RealityKit callbacks, defining required data flows (snapshots, deltas, interpolation hooks).
- Reference implementation updated to conform without losing functionality.
- Documentation/examples guide developers through building their own renderer modules.
- Tests or sample plugin verifies the abstraction works by rendering via a stub/CLI visualization.

## Implementation Notes
- Maintain high performance and deterministic update ordering across renderers.
- Provide dependency injection points in runtime config to swap renderers at startup.

## References
- project/ROADMAP.md#phase-9-—-polishing--stability
- project/ARCHITECTURE.md (Rendering is optional section)
