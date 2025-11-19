# Minimal Movement & Basic Collision Framework

- **Phase:** Phase 2 — Deterministic Simulation Kernel
- **Goal Reference:** Build NumenSimulation as a headless, pure, deterministic runtime
- **Status:** Done/Complete
- **Owner:** TBD

## Objective
Implement a starter movement system (velocity integration, simple acceleration) plus axis-aligned collision primitives so entities remain within deterministic bounds and can interact with level geometry.

## Acceptance Criteria
- Movement integrates velocity using the fixed timestep and clamps/normalizes speeds per config.
- Collision framework supports AABB checks or simple shapes and resolves overlaps deterministically.
- Systems run entirely inside `NumenSimulation` with no RealityKit dependencies.
- Tests cover collision scenarios (head-on, stacked entities) and confirm identical outcomes across runs.

## Work Checklist
- [x] Movement integrates velocity using fixed timestep with config clamps.
- [x] Deterministic AABB collision detection and resolution exists.
- [x] Logic stays within `NumenSimulation` layer.
- [x] Tests cover collision and deterministic runs.

## Implementation Notes
- Provide hooks for future expansion (swept volumes, continuous collision) without over-engineering now.
- Keep floating-point operations consistent; consider using doubles with explicit rounding.

## References
- project/ROADMAP.md#phase-2-—-deterministic-simulation-kernel
- README.md (NumenSimulation responsibilities)
