# Delta Compression (Struct-Level Diffing)

- **Phase:** Phase 3 — Networking Protocol & Packets
- **Goal Reference:** Formalize how the simulation state moves between peers
- **Status:** Not started
- **Owner:** TBD

## Objective
Design compression routines that shrink `DeltaPacket` payloads by emitting only changed components/entities, leveraging struct-level comparisons against the last acknowledged snapshot.

## Acceptance Criteria
- Compression layer plugs into delta generation so that unchanged entities are omitted or bit-packed.
- System tracks baselines per peer to know what data each client has acknowledged.
- Includes fallbacks to send full snapshots when divergence is detected.
- Metrics collected (size before/after) and reported for tuning.

## Implementation Notes
- Consider using run-length encoding or bit masks keyed by component type for clarity.
- Ensure deterministic ordering across compression/decompression to avoid mismatched states.

## References
- project/ROADMAP.md#phase-3-—-networking-protocol--packets
- project/ARCHITECTURE.md networking protocol overview
