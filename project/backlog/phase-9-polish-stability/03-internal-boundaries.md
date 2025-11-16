# Cleaned-Up Internal Boundaries

- **Phase:** Phase 9 — Polishing & Stability
- **Goal Reference:** Prepare Numen as a reusable engine for multiple shipped games
- **Status:** Not started
- **Owner:** TBD

## Objective
Refine module boundaries, remove lingering cross-module imports, and ensure each layer depends only on permitted lower layers, matching the architecture vision.

## Acceptance Criteria
- Dependency graph (generated via `swift package describe` or custom tooling) shows no cycles or unauthorized edges.
- Shared utilities either move into `NumenCore` or dedicated helper modules; duplication eliminated.
- Build settings enforce restricted imports (e.g., conditional compilation checks) or lint rules.
- Documentation outlines boundary policies for contributors.

## Implementation Notes
- Consider adding static analyzers or swiftformat rules to guard boundaries.
- Update READMEs to reflect finalized layering.

## References
- project/ROADMAP.md#phase-9-—-polishing--stability
- project/ARCHITECTURE.md layering diagram
