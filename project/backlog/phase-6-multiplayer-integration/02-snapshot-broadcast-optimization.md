# Snapshot Broadcast + Delta Optimization

- **Phase:** Phase 6 — Multiplayer Integration
- **Goal Reference:** Full round-trip multiplayer prototype
- **Status:** Not started
- **Owner:** TBD

## Objective
Optimize how hosts send snapshots/deltas by batching, prioritizing nearby entities, and using compression streams tailored to each client’s baseline state.

## Acceptance Criteria
- Runtime tracks per-client baselines/acks to decide whether to send full snapshots or compressed deltas.
- Broadcast scheduler enforces bandwidth budgets and prioritizes critical entities.
- Metrics reported (bytes per tick, compression ratios) for tuning.
- Tests simulate multiple clients with differing latencies to ensure fairness.

## Implementation Notes
- Build on Phase 3 compression layer; this deliverable integrates it with runtime policies.
- Provide configuration knobs for snapshot cadence and LOD.

## References
- project/ROADMAP.md#phase-6-—-multiplayer-integration
- README.md (Networking + Runtime sections)
