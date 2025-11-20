# Packet Structures (`CommandPacket`, `SnapshotPacket`, `DeltaPacket`, `TimeSyncPacket`)

- **Phase:** Phase 3 — Networking Protocol & Packets
- **Goal Reference:** Formalize how the simulation state moves between peers
- **Status:** Done/Complete
- **Owner:** TBD

## Objective
Design Swift structs/enums for all multiplayer packets, capturing headers (version, tick, player IDs) and payloads that wrap the Phase 1/2 data models.

## Acceptance Criteria
- Four packet types live under `Sources/NumenNetwork` with doc comments describing their role in host/client/server flows.
- Packets embed `WorldSnapshot`, `DeltaUpdate`, and `PlayerCommand` data without duplicating schema definitions.
- Include metadata for reliability/prediction (tick numbers, acknowledgements, latency markers for `TimeSyncPacket`).
- Provide ergonomic initializers and validation helpers.

## Implementation Notes
- Keep binary layout alignment-friendly to ease serialization.
- Reserve fields for future compatibility.

## Work Notes
- [x] Define four packet structs in `Sources/NumenNetwork` with doc comments
- [x] Reference `WorldSnapshot`, `DeltaUpdate`, `PlayerCommand` without duplicating schemas
- [x] Include tick/ack/latency metadata, esp. for `TimeSyncPacket`
- [x] Provide initializer/validation helpers covered by tests

## References
- project/ROADMAP.md#phase-3-—-networking-protocol--packets
- project/ARCHITECTURE.md networking module description
