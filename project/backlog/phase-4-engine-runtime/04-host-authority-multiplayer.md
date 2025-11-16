# Host-Authority Multiplayer Wiring

- **Phase:** Phase 4 — Engine Runtime (Coordinator)
- **Goal Reference:** Connect input, simulation, networking, and rendering
- **Status:** Not started
- **Owner:** TBD

## Objective
Extend `NumenEngine` to operate as the authoritative host: accepting local commands, distributing them plus snapshots/deltas to connected peers, and exposing reconciliation hooks for clients.

## Acceptance Criteria
- Runtime ingests local commands, tags them with tick metadata, and forwards them through `NetworkTransport` instances.
- Host broadcasts authoritative snapshots/deltas at configured cadences while tracking per-client baselines.
- Clients receive reconciliation callbacks to correct diverged simulations (API hooks only; client logic arrives later).
- Logging exposes per-peer command queues, last acked tick, and connection health.

## Implementation Notes
- Keep prediction/resimulation knobs accessible for the multiplayer integration phase.
- Consider modeling host/client roles explicitly so headless server work can reuse the code.

## References
- project/ROADMAP.md#phase-4-—-engine-runtime-coordinator
- project/ARCHITECTURE.md authority modes section
