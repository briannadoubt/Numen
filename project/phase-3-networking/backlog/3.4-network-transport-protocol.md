# NetworkTransport Protocol

- **Phase:** Phase 3 — Networking Protocol & Packets
- **Goal Reference:** Formalize how the simulation state moves between peers
- **Status:** Not started
- **Owner:** TBD

## Objective
Define an abstraction that hides the underlying socket/WebSocket implementation while exposing APIs for sending/receiving encoded packets, handling connection lifecycle, and surfacing metrics to the runtime.

## Acceptance Criteria
- Protocol includes async send/receive methods, connection state callbacks, and hooks for latency/time-sync data.
- Default implementation works in-process (mock) while allowing future transports (Game Center, Vapor) to conform without leaking details.
- Documentation clarifies threading expectations and how runtime should schedule reads/writes.
- Unit tests verify default behaviors (e.g., stub transport) conform to the interface.

## Implementation Notes
- Consider Swift Concurrency for clarity while keeping Linux compatibility.
- Provide error enums for recoverable vs fatal network issues.

## References
- project/ROADMAP.md#phase-3-—-networking-protocol--packets
- project/ARCHITECTURE.md section 3.3
