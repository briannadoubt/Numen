# Transform Interpolation System

- **Phase:** Phase 5 — RealityKit Visualization Layer
- **Goal Reference:** Build a stable presentation layer for simulation output
- **Status:** Not started
- **Owner:** TBD

## Objective
Smoothly interpolate between authoritative snapshots/deltas to hide network jitter, using interpolation buffers that feed RealityKit transforms.

## Acceptance Criteria
- System buffers a few ticks of transform data and applies interpolation/extrapolation governed by runtime config.
- Supports position, rotation (quaternion), and scale for each entity.
- Handles rewinds when corrections arrive from the network.
- Hooks connect to diagnostics so developers can visualize interpolation state.

## Implementation Notes
- Consider using Hermite/Slerp for rotations, linear for positions.
- Provide fallbacks for devices without high frame rates.

## References
- project/ROADMAP.md#phase-5-—-realitykit-visualization-layer
- project/ARCHITECTURE.md (Rendering is optional section)
