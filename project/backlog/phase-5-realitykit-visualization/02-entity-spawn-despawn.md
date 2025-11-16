# Entity Spawn/Despawn Management

- **Phase:** Phase 5 — RealityKit Visualization Layer
- **Goal Reference:** Build a stable presentation layer for simulation output
- **Status:** Not started
- **Owner:** TBD

## Objective
Create systems that listen to snapshot/delta data and spawn or remove RealityKit entities to match simulation lifecycle events without leaks or duplicates.

## Acceptance Criteria
- Renderer tracks mapping from `EntityID` to RealityKit entities and ensures uniqueness.
- Despawn logic handles both explicit removals and implicit timeouts.
- Pooling/caching considered to avoid expensive allocations each tick.
- Tests or sample instrumentation confirm entity counts stay in sync with simulation data.

## Implementation Notes
- Provide delegate hooks for custom entity creation so games can override default visuals.
- Keep operations off the main thread when possible, but ensure RealityKit APIs are called on the correct queue.

## References
- project/ROADMAP.md#phase-5-—-realitykit-visualization-layer
- project/ARCHITECTURE.md RealityKit layer description
