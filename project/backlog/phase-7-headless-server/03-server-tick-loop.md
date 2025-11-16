# Server Tick Loop Parity

- **Phase:** Phase 7 — Headless Server Support
- **Goal Reference:** Support dedicated authoritative servers
- **Status:** Not started
- **Owner:** TBD

## Objective
Adapt the runtime tick scheduler so NumenServer runs the exact same stepping logic as host-authority peers, ensuring determinism and simplifying debugging between desktop and server builds.

## Acceptance Criteria
- Shared tick loop abstraction extracted from Phase 4 and reused by both client host and server entries.
- Server build exposes metrics/logging tailored for headless environments (no UI dependencies).
- Load testing demonstrates consistent tick cadence under server workloads.
- Documentation highlights any configuration differences (e.g., CPU pinning, thread priorities).

## Implementation Notes
- Consider enabling multi-core scaling via Swift Concurrency while keeping deterministic ordering.
- Provide feature flags for server-only functionality (metrics endpoints, admin commands).

## References
- project/ROADMAP.md#phase-7-—-headless-server-support
- project/ARCHITECTURE.md host vs server modes
