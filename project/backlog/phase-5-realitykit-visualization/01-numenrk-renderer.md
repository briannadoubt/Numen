# `NumenRKRenderer`

- **Phase:** Phase 5 — RealityKit Visualization Layer
- **Goal Reference:** Build a stable presentation layer for simulation output
- **Status:** Not started
- **Owner:** TBD

## Objective
Implement the primary RealityKit renderer class that receives runtime callbacks, spawns RealityKit entities, and keeps the visual scene synchronized with authoritative simulation data.

## Acceptance Criteria
- Renderer lives inside `Sources/NumenRealityKit` and is exposed via the facade.
- Provides APIs to attach to an existing `ARView`/`RealityView` and register with `NumenEngine` callbacks.
- Handles lifecycle events (start/stop, reset) and cleans up entities deterministically.
- Sample RealityKit app demonstrates hooking the renderer up to a local simulation.

## Implementation Notes
- Keep renderer modular so it can be swapped or mocked for UI previews.
- Document requirements for RealityKit version/platform support.

## References
- project/ROADMAP.md#phase-5-—-realitykit-visualization-layer
- project/ARCHITECTURE.md sections 3.5 & 7
