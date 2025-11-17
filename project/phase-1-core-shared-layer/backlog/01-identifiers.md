# Entity & Timing Identifiers

- **Phase:** Phase 1 — Core Types & Shared Layer
- **Goal Reference:** Define the shared vocabulary of the engine
- **Status:** Not started
- **Owner:** TBD

## Objective
Implement strongly typed wrappers for `EntityID`, `PlayerID`, `Tick`, and `SimTime` inside `NumenCore`, ensuring they are lightweight, Sendable, Hashable, Codable, and ready for cross-module use per the roadmap.

## Acceptance Criteria
- Types live in `Sources/NumenCore` with inline documentation referencing their semantics.
- Each type provides deterministic initialization helpers (e.g., `zero`, `invalid`, `advance()`).
- Codable conformance produces stable serialized names for use by NumenNetwork.
- Unit tests validate equality, hashing, and round-tripping through encoders.
- All downstream modules import these definitions rather than duplicating ID logic.

## Implementation Notes
- Consider using `struct` wrappers around primitive integers for clarity.
- Keep APIs minimal to prevent coupling before later phases fill in behavior.

## References
- project/ROADMAP.md#phase-1-—-core-types--shared-layer
- project/ARCHITECTURE.md section 3.1
