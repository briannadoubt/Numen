# Logging & Diagnostics

- **Phase:** Phase 4 — Engine Runtime (Coordinator)
- **Goal Reference:** Connect input, simulation, networking, and rendering
- **Status:** Not started
- **Owner:** TBD

## Objective
Add lightweight instrumentation to the runtime loop, including structured logging, tick timing stats, and hooks for surfacing issues (dropped packets, long frames) to developers.

## Acceptance Criteria
- Logging subsystem emits categorized messages (simulation, network, renderer) with tick/timestamp metadata.
- Optional diagnostics delegate receives aggregated metrics for UI layers to visualize later (Phase 8 debug UI).
- Logs integrate with SwiftLog or similar so server builds can redirect output.
- Tests or sample code demonstrate capturing metrics during single-player and host-authority runs.

## Implementation Notes
- Ensure instrumentation can be disabled for shipping builds without incurring cost.
- Consider bridging to os_log on Apple platforms while keeping fallback for Linux.

## References
- project/ROADMAP.md#phase-4-—-engine-runtime-coordinator
- project/ARCHITECTURE.md (Diagnostics mentions)
