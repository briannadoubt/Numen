# Camera Rig Helpers

- **Phase:** Phase 5 — RealityKit Visualization Layer
- **Goal Reference:** Build a stable presentation layer for simulation output
- **Status:** Not started
- **Owner:** TBD

## Objective
Implement reusable camera rigs (orbit, chase, free-fly) that track simulation entities and expose ergonomic APIs for games to customize perspective/controls.

## Acceptance Criteria
- Camera helpers live in `NumenRealityKit`, with presets referencing `WorldSnapshot` data for target selection.
- Supports both device motion (AR) and manual controls (keyboard/controller) based on config.
- Smooths camera movement with interpolation consistent with entity transforms.
- Sample app demonstrates swapping between presets at runtime.

## Implementation Notes
- Keep ARKit-specific logic gated so macOS builds remain viable.
- Provide delegate hooks for games to implement their own camera policies.

## References
- project/ROADMAP.md#phase-5-—-realitykit-visualization-layer
- project/ARCHITECTURE.md sections on visualization
