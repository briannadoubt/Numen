# RealityKit-to-Simulation ID Registry

- **Phase:** Phase 5 — RealityKit Visualization Layer
- **Goal Reference:** Build a stable presentation layer for simulation output
- **Status:** Not started
- **Owner:** TBD

## Objective
Maintain a bi-directional registry mapping `EntityID` (from simulation) to RealityKit entity references, enabling the renderer, runtime, and diagnostics to coordinate without leaking references.

## Acceptance Criteria
- Registry stores strong/weak references as appropriate to avoid retain cycles.
- Provides lookup APIs in both directions plus iteration for debugging overlays.
- Handles ID reuse safely when entities despawn.
- Thread-safe or documented queue usage to prevent race conditions when ticks arrive quickly.

## Implementation Notes
- Consider structuring as a dedicated service injected into renderer components.
- Surface metrics (counts, pooled vs active) for Phase 8 debug UI.

## References
- project/ROADMAP.md#phase-5-—-realitykit-visualization-layer
- project/ARCHITECTURE.md (RealityKit layer responsibilities)
