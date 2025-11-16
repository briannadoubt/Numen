# Vapor/WebSocket Transport Implementation

- **Phase:** Phase 7 — Headless Server Support
- **Goal Reference:** Support dedicated authoritative servers
- **Status:** Not started
- **Owner:** TBD

## Objective
Implement a production-grade `NetworkTransport` backed by Vapor’s WebSocket server/client stack, enabling NumenServer to communicate with remote clients over standard web protocols.

## Acceptance Criteria
- Transport conforms to `NetworkTransport`, handling connection lifecycle, message framing, and binary payload delivery.
- Supports TLS configuration and authentication hooks.
- Includes integration tests leveraging Vapor’s testing utilities to simulate client connections.
- Documentation covers deployment considerations (port selection, security, scaling).

## Implementation Notes
- Keep API surface abstract so other transports (UDP, native sockets) can coexist.
- Evaluate backpressure handling to avoid overwhelming the server.

## References
- project/ROADMAP.md#phase-7-—-headless-server-support
- README.md (NumenNetwork responsibilities)
