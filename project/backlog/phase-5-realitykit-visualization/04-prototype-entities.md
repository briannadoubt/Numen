# Simple Visual Prototype Entities

- **Phase:** Phase 5 — RealityKit Visualization Layer
- **Goal Reference:** Build a stable presentation layer for simulation output
- **Status:** Not started
- **Owner:** TBD

## Objective
Create lightweight RealityKit entity prefabs (capsules, cubes, placeholder meshes) developers can use while core systems mature, enabling quick validation of simulation data without bespoke assets.

## Acceptance Criteria
- Prefabs live in `Sources/NumenRealityKit` (or asset catalog) with helper factories exposed through the renderer API.
- Entities support color/label configuration for debugging player vs NPC states.
- Sample scene demonstrates spawning these prototypes in response to snapshots.
- Documentation clarifies how teams swap in custom assets later.

## Implementation Notes
- Keep materials unlit/simple to maintain deterministic visuals across devices.
- Provide fallback geometry for platforms lacking specific mesh features.

## References
- project/ROADMAP.md#phase-5-—-realitykit-visualization-layer
- README.md (NumenRealityKit responsibilities)
