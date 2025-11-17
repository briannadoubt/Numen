# PlayerCommand Schema Aligned With Axis

- **Phase:** Phase 1 — Core Types & Shared Layer
- **Goal Reference:** Define the shared vocabulary of the engine
- **Status:** Complete (2025-11-17)
- **Owner:** Core Shared Layer

## Objective
Define the canonical `PlayerCommand` struct (and related enums) that mirror Axis’s normalized input events, enabling NumenSimulation to consume deterministically ordered inputs from local and remote players.

## Acceptance Criteria
- `PlayerCommand` exposes slots for movement vectors, action buttons, timestamps/ticks, and metadata required by Axis.
- Schema provides serialization helpers for JSON/binary formats anticipated by Phase 3.
- Axis adapters or conversions exist so incoming Axis events map directly into `PlayerCommand` without loss.
- Placeholder validation ensures commands reference valid `PlayerID` values.

## Implementation Notes
- Include versioning fields (e.g., `schemaVersion`) to support future protocol upgrades.
- Keep `PlayerCommand` pure-data; no runtime references.

## Outcome
- Implemented `Sources/NumenCore/PlayerCommand.swift`, defining the canonical schema with `schemaVersion`, deterministic `Vector` slots for movement/look, `Actions` option set, and persistent `AxisMetadata` per the Phase 1 roadmap.
- Added adapters (`PlayerCommand.fromAxisEvent`/`fromAxisPayload`) plus a `PlayerCommandPayload.canonicalCommand` helper so Axis events convert directly into deterministic commands.
- Introduced placeholder validation that asserts a command’s `PlayerID` exists before it flows into simulation/networking.
- Extended `Tests/NumenCoreTests/NumenCoreTests.swift` to validate Codable round-trips, Axis translation heuristics, metadata preservation, and validation behavior.

## Validation
- `swift test --filter NumenCoreTests` (2025-11-17)

## References
- project/ROADMAP.md#phase-1-—-core-types--shared-layer
- project/ARCHITECTURE.md sections 3.1 & 5
- README.md (`NumenCore` responsibilities)
