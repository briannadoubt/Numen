# Complete Client/Host Networking Wiring

- **Phase:** Phase 6 — Multiplayer Integration
- **Goal Reference:** Full round-trip multiplayer prototype
- **Status:** Not started
- **Owner:** TBD

## Objective
Connect `NumenRuntime`, `NumenNetwork`, and `NumenSimulation` so that hosts and clients exchange commands and snapshots using real transports (mock or actual), enabling two peers to stay synchronized.

## Acceptance Criteria
- Host runtime instantiates transports, registers listeners, and pushes encoded packets out to all clients.
- Client runtime receives packets, decodes them, and queues commands/snapshots for reconciliation.
- APIs support connecting/disconnecting peers dynamically.
- Integration tests spin up two runtimes in-process and verify shared world state progression.

## Implementation Notes
- Build atop Phase 4 host-authority hooks; this deliverable wires both sides end-to-end.
- Instrumentation should capture connection state machine transitions for diagnostics deliverable.

## References
- project/ROADMAP.md#phase-6-—-multiplayer-integration
- project/ARCHITECTURE.md authority modes section
