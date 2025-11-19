# Input Application (`apply(_:to:)`)

- **Phase:** Phase 2 — Deterministic Simulation Kernel
- **Goal Reference:** Build NumenSimulation as a headless, pure, deterministic runtime
- **Status:** Done/Complete
- **Owner:** Codex

## Working Notes
- [x] API surface matches `apply(_:to:)` expectations
- [x] Deterministic batching + ordering documented
- [x] Command log replay tests cover deterministic expectations

## Objective
Create deterministic routines that apply `PlayerCommand` instances to `EntityState`/`WorldState`, producing predictable results for identical command sequences.

## Acceptance Criteria
- Public API resembles `func apply(_ command: PlayerCommand, to world: inout WorldState)` (or entity-level variants).
- Logic is deterministic and side-effect free beyond provided state mutation.
- Supports batching of commands per tick and resolves order consistently.
- Tests feed identical command logs twice and assert resulting states match byte-for-byte.

## Implementation Notes
- Use config-driven tuning parameters (acceleration, damping) so runtime profiles can adjust without rewriting logic.
- Keep dependencies limited to `NumenCore` math utilities and Axis data.

## References
- project/ROADMAP.md#phase-2-—-deterministic-simulation-kernel
- project/ARCHITECTURE.md (input → simulation pipeline)
