# Visual-Only Components (Effects, Highlights, Debug Overlays)

- **Phase:** Phase 5 — RealityKit Visualization Layer
- **Goal Reference:** Build a stable presentation layer for simulation output
- **Status:** Not started
- **Owner:** TBD

## Objective
Develop a library of renderer-side components (selection outlines, hit flashes, trajectory lines, debug overlays) that respond to simulation metadata without modifying authoritative state.

## Acceptance Criteria
- Components attach to RealityKit entities via a lightweight system or component protocol.
- All effects are driven by snapshot/delta data but never write back to the simulation.
- Debug overlay exposes at least entity IDs, tick numbers, and command highlights.
- Performance-tested to ensure overlays do not disrupt 60 FPS targets on modern hardware.

## Implementation Notes
- Keep toggles accessible through runtime config or diagnostics delegate.
- Provide hooks for future visual scripting/extensions in Phase 8.

## References
- project/ROADMAP.md#phase-5-—-realitykit-visualization-layer
- project/ARCHITECTURE.md (Visualization is optional section)
