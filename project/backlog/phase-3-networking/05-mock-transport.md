# Mock Transport For Testing

- **Phase:** Phase 3 — Networking Protocol & Packets
- **Goal Reference:** Formalize how the simulation state moves between peers
- **Status:** Not started
- **Owner:** TBD

## Objective
Create an in-memory implementation of `NetworkTransport` that simulates latency, packet loss, and ordering so integration tests can exercise the networking stack without real sockets.

## Acceptance Criteria
- Mock transport lives under `Sources/NumenNetwork` (or Tests) and conforms fully to the transport protocol.
- Supports configurable latency/ping, jitter, drops, and bandwidth limits for scenario testing.
- Integrates with simulation/runtime tests to prove snapshot/command round-trips.
- Provides diagnostic hooks/logging for debugging.

## Implementation Notes
- Keep deterministic by seeding pseudo-random choices for packet loss so tests are reproducible.
- Potentially expose metrics struct to be reused by the runtime diagnostics deliverables.

## References
- project/ROADMAP.md#phase-3-—-networking-protocol--packets
- project/ARCHITECTURE.md networking module description
