# API Stabilization Across Modules

- **Phase:** Phase 9 — Polishing & Stability
- **Goal Reference:** Prepare Numen as a reusable engine for multiple shipped games
- **Status:** Not started
- **Owner:** TBD

## Objective
Audit and finalize all public APIs (Numen facade plus module exports), ensuring naming consistency, documentation completeness, and source-stability for version 1.0.

## Acceptance Criteria
- Public symbols annotated with availability and documentation comments.
- Breaking changes catalogued and resolved; semantic versioning policy documented.
- DocC or Markdown reference generated from final APIs and linked from README/project docs.
- API surface reviewed for binary compatibility (where relevant) and unnecessary exposure trimmed.

## Implementation Notes
- Consider introducing `@_spi` gates for internals to avoid over-exposing.
- Use Swift's API breakage tooling (swift-api-digester) to compare snapshots during review.

## References
- project/ROADMAP.md#phase-9-—-polishing--stability
- README.md module descriptions
