# EntityState Baseline Schema

- **Phase:** Phase 2 — Deterministic Simulation Kernel
- **Goal Reference:** Build NumenSimulation as a headless, pure, deterministic runtime
- **Status:** Done/Complete
- **Owner:** TBD

## Objective
Define the core `EntityState` data model capturing positions, velocities, attributes, and any gameplay flags required for the MVP simulation.

## Acceptance Criteria
- `EntityState` and related component structs live in `NumenSimulation` but depend only on `NumenCore` types and math utilities.
- Schema supports deterministic ordering (stable arrays or ID-indexed maps).
- Codable + Equatable conformances allow states to be recorded, diffed, and reloaded.
- Inline documentation explains how new components should extend the schema.

## Working Notes
- [x] Place `EntityState` scaffolding in `NumenSimulation` with only `NumenCore` dependencies.
- [x] Ensure deterministic ordering support for collection storage.
- [x] Add Codable + Equatable conformance plus diff/reload helpers.
- [x] Document schema extension guidance inline.

## Implementation Notes
- Keep component data minimal for now; Phase 5 will add rendering metadata through RealityKit.
- Provide helper methods for interpolation-friendly data (quaternions, velocities, etc.).

## References
- project/ROADMAP.md#phase-2-—-deterministic-simulation-kernel
- README.md (NumenSimulation section)
