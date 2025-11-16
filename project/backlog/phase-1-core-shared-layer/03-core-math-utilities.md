# Core Math Utilities

- **Phase:** Phase 1 — Core Types & Shared Layer
- **Goal Reference:** Define the shared vocabulary of the engine
- **Status:** Not started
- **Owner:** TBD

## Objective
Ship reusable math primitives (Vec2, Vec3, angles, transforms) that power deterministic simulation and interpolation while remaining lightweight and pure Swift.

## Acceptance Criteria
- Vector and transform structs support basic arithmetic, normalization, dot/cross products, and interpolation functions needed by later phases.
- All math functions are deterministic across Apple Silicon and Linux toolchains (avoid SIMD instructions that change behavior across platforms unless guarded).
- Unit tests validate operations using known inputs/outputs.
- Documentation explains coordinate system conventions and units, referencing the architecture doc’s layering between simulation and rendering.

## Implementation Notes
- Consider providing `SimTransform` abstractions separate from RealityKit’s types to keep the core platform-agnostic.
- Provide helper extensions for bridging to RealityKit when Phase 5 arrives.

## References
- project/ROADMAP.md#phase-1-—-core-types--shared-layer
- project/ARCHITECTURE.md (simulation math rationale)
