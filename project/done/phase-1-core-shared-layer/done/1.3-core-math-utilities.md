# Core Math Utilities

- **Phase:** Phase 1 — Core Types & Shared Layer
- **Goal Reference:** Define the shared vocabulary of the engine
- **Status:** In progress (2025-11-17)
- **Owner:** Core Shared Layer

## Objective
Ship reusable math primitives (Vec2, Vec3, angles, transforms) that power deterministic simulation and interpolation while remaining lightweight and pure Swift.

## Acceptance Criteria
- Vector and transform structs support basic arithmetic, normalization, dot/cross products, and interpolation functions needed by later phases.
- All math functions are deterministic across Apple Silicon and Linux toolchains (avoid SIMD instructions that change behavior across platforms unless guarded).
- Unit tests validate operations using known inputs/outputs.
- Documentation explains coordinate system conventions and units, referencing the architecture doc’s layering between simulation and rendering.

## Deliverables
1. `SimdFreeVec2` / `SimdFreeVec3` structs with `add/sub`, scalar multiply/divide, `length`, `normalized`, `dot`, `cross`, and `lerp` helpers.
2. `SimAngle` type that stores radians, exposes conversion helpers (radians↔degrees), wrapping, and epsilon-aware equality for determinism.
3. `SimTransform` (`position`, `rotation`, `scale`) plus composition and inverse helpers scoped to the simulation layer.
4. Bridging extensions hidden behind `#if canImport(RealityKit)` so future RealityKit adapters can be layered without polluting the deterministic core.
5. Swift Testing coverage mirroring the API surface (vector arithmetic tables, angle conversions, transform composition) with Linux-friendly deterministic fixtures.

## Work Plan
- **Math API sketch:** Align with `project/ARCHITECTURE.md` §3.1 + §5 so the runtime/rendering layers consume the same semantics. Document coordinate frame (right-handed, Y-up) inside code comments.
- **Implementation:** Add new files under `Sources/NumenCore/Math/` to keep the module organized. Focus on `@frozen` structs, value semantics, and `Sendable` conformance.
- **Determinism audit:** Avoid `simd` module and `Darwin`-only functions; prefer `Double` for accumulators with well-defined rounding, falling back to `Float` storage only when documented. Provide `@inline(__always)` wrappers where it improves clarity.
- **Testing:** Expand `Tests/NumenCoreTests` with numeric fixtures (e.g., known cross product results) and tolerance helpers (default epsilon `1e-5`). Ensure tests run on macOS + Linux.
- **Docs & checklist:** Update this artifact with scope/outcomes and add inline doc comments referencing the Phase 1 goals.

## Risks & Mitigations
- **Floating-point drift:** Provide optional `rounded(decimalPlaces:)` helpers for serialization boundaries and warn about accumulation in docs.
- **Platform divergence:** Use `#if os(Linux)` guards if `Foundation` math differs; rely on `Double` versions of `atan2`, `cos`, etc., which are consistent between Glibc/Darwin.
- **Future SIMD optimizations:** Note in the README that a Phase 3+ optimization pass may add SIMD behind feature flags, so current APIs should remain general-purpose.

## Open Questions
1. Should quaternions be included now or deferred until the RealityKit integration? (Leaning defer; track under Phase 5 backlog.)
2. Do we need deterministic random helpers bundled with the math utilities or leave them for the simulation phase?
3. How do we want to represent 2D vs 3D transforms for pad/phone UIs vs headless server—single struct with mode flag or separate types?

## Implementation Notes
- Consider providing `SimTransform` abstractions separate from RealityKit’s types to keep the core platform-agnostic.
- Provide helper extensions for bridging to RealityKit when Phase 5 arrives.

## References
- project/ROADMAP.md#phase-1-—-core-types--shared-layer
- project/ARCHITECTURE.md (simulation math rationale)

## Outcome
- Added deterministic `SimVec2`, `SimVec3`, `SimAngle`, and `SimTransform` types under `Sources/NumenCore/Math/` with exhaustive arithmetic helpers, interpolation, and doc comments tying back to the Y-up, right-handed simulation frame.
- Provided optional RealityKit bridging extensions (guarded by `#if canImport(RealityKit)`) so runtime layers can map these primitives onto renderer transforms without affecting Linux builds.
- Introduced shared tolerance utilities (`SimMath`) plus inline docs that explain why we stick to pure Swift math rather than SIMD intrinsics for this phase.

## Validation
- 2025-11-17 — `swift test --filter NumenCoreTests`
