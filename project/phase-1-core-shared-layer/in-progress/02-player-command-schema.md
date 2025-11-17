# PlayerCommand Schema Aligned With Axis

- **Phase:** Phase 1 — Core Types & Shared Layer
- **Goal Reference:** Define the shared vocabulary of the engine
- **Status:** In progress (2025-11-17)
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

## References
- project/ROADMAP.md#phase-1-—-core-types--shared-layer
- project/ARCHITECTURE.md sections 3.1 & 5
- README.md (`NumenCore` responsibilities)
