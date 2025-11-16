# Performance Tuning

- **Phase:** Phase 9 — Polishing & Stability
- **Goal Reference:** Prepare Numen as a reusable engine for multiple shipped games
- **Status:** Not started
- **Owner:** TBD

## Objective
Optimize simulation, networking, runtime, and rendering layers for predictable frame/tick times on target platforms, supported by profiling data and benchmarks.

## Acceptance Criteria
- Profiling plan executed (Instruments, Time Profiler, Linux perf) across representative scenarios (single-player, multiplayer, server).
- Identified hotspots addressed with measurable improvements (document before/after numbers).
- Regression tests/benchmarks added to CI to detect future slowdowns.
- Performance guidelines documented for engine integrators (e.g., recommended entity counts, network budgets).

## Implementation Notes
- Coordinate with replay system to capture repeatable workloads for profiling.
- Ensure optimizations preserve determinism; add tests if needed.

## References
- project/ROADMAP.md#phase-9-—-polishing--stability
- README.md (Goals + Testing)
