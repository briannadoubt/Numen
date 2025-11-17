# Axis Linked Into NumenCore & NumenSimulation

- **Phase:** Phase 0 — Foundation & Scaffolding
- **Goal Reference:** Establish the project structure and shared infrastructure
- **Status:** Completed — 2025-11-17
- **Owner:** TBD

## Objective
Reference the Axis dependency inside `NumenCore` (for `PlayerCommand`) and `NumenSimulation` (for consuming input) so that subsequent phases can build on the shared schema outlined in the docs.

## Acceptance Criteria
- `Package.swift` declares Axis as a dependency and wires it only to `NumenCore` and `NumenSimulation` targets.
- Placeholder Swift files in both modules compile and can import Axis types without unused-import warnings.
- `swift package resolve` locks Axis to the expected version, checked into `Package.resolved` as required by security guidance.
- No other targets depend on Axis yet, preserving the clean architecture layering.

## Implementation Notes
- Expose minimal shims or typealiases from `NumenCore` so downstream modules do not need to import Axis directly.
- Ensure deterministic builds by using version pins rather than branch references.

## References
- project/ROADMAP.md#phase-0-—-foundation--scaffolding
- project/ARCHITECTURE.md sections 3.1 & 3.2
