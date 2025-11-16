# Replay System (Record Snapshots + Commands)

- **Phase:** Phase 8 — Tools, Extensibility & Developer Experience
- **Goal Reference:** Solidify the experience for developers building games on Numen
- **Status:** Not started
- **Owner:** TBD

## Objective
Implement infrastructure to record commands and snapshots to disk, then replay them deterministically for debugging, regression tests, and highlight capture.

## Acceptance Criteria
- Runtime hooks allow recording sessions with minimal overhead and writing data to a portable format.
- Replay runner re-injects recorded inputs into the simulation and verifies resulting states against stored snapshots.
- Tooling/CLI commands manage capture files, trimming, annotation, and sharing.
- Tests ensure recorded sessions play back identically across devices/OS versions.

## Implementation Notes
- Consider chunked storage plus metadata to support long sessions.
- Provide integration with debug UI (scrubbing through ticks, comparing states).

## References
- project/ROADMAP.md#phase-8-—-tools-extensibility--developer-experience
- project/ARCHITECTURE.md testing strategy and determinism goals
