# Message Routing & Player Session Management

- **Phase:** Phase 7 — Headless Server Support
- **Goal Reference:** Support dedicated authoritative servers
- **Status:** Not started
- **Owner:** TBD

## Objective
Build server-side infrastructure that routes incoming client commands to the simulation, associates them with authenticated player sessions, and returns snapshots/deltas to the correct targets.

## Acceptance Criteria
- Session objects track player identity, connection state, last activity, and ack progress.
- Routing layer ensures commands from a player are processed in-order and rate-limited.
- Supports session lifecycle events (join, auth, disconnect, timeout) with hooks for game-specific logic.
- Tests simulate multiple sessions, verifying isolation and cleanup when connections drop.

## Implementation Notes
- Provide pluggable authenticators so developers can integrate platform-specific auth providers later.
- Expose admin APIs or logs for monitoring active sessions.

## References
- project/ROADMAP.md#phase-7-—-headless-server-support
- project/ARCHITECTURE.md dedicated server narrative
