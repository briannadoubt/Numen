# Entity & Timing Identifiers

- **Phase:** Phase 1 — Core Types & Shared Layer
- **Goal Reference:** Define the shared vocabulary of the engine
- **Status:** Complete (2025-11-17)
- **Owner:** Core Shared Layer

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

## Outcome
- Added `EntityID`, `PlayerID`, `Tick`, and `SimTime` as documented wrappers over integer primitives in `Sources/NumenCore/Identifiers.swift`, matching the architecture contract across modules.
- Helpers such as `zero`, `invalid`, `advanced(by:)`, and `SimTime.seconds(_:)` give deterministic construction paths for snapshots, ticks, and runtime coordination.
- Codable support is implemented via single-value containers to maintain the stable numeric field names expected by `NumenNetwork`.
- `Tests/NumenCoreTests/NumenCoreTests.swift` now covers helper behavior, hashing via `Set`, and round-trips through `JSONEncoder`/`JSONDecoder`.
- Downstream packages can import `NumenCore` to access the canonical definitions; no other modules ship parallel identifier types.

## Validation
- `swift test --target NumenCoreTests` (2025-11-17)

## References
- project/ROADMAP.md#phase-1-—-core-types--shared-layer
- project/ARCHITECTURE.md section 3.1
