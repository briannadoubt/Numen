# Input Acknowledgement & Sequence Tracking

- **Phase:** Phase 6 — Multiplayer Integration
- **Goal Reference:** Full round-trip multiplayer prototype
- **Status:** Not started
- **Owner:** TBD

## Objective
Ensure every command sent by a client receives acknowledgement from the host, enabling prediction correction and resend logic when packets drop.

## Acceptance Criteria
- Clients attach monotonically increasing sequence numbers/ticks to each command batch.
- Host echoes acknowledgements and tracks per-client last-seen sequence for reliability.
- Retransmission policy handles lost acks gracefully without flooding.
- Tests simulate dropped packets verifying clients eventually receive confirmation or resend.

## Implementation Notes
- Integrate with Phase 4 reconciliation hooks to trigger correction when acks lag.
- Provide visibility via diagnostics for debugging high-latency environments.

## References
- project/ROADMAP.md#phase-6-—-multiplayer-integration
- project/ARCHITECTURE.md networking flow
