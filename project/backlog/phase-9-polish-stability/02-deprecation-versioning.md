# Deprecation & Versioning Strategy

- **Phase:** Phase 9 — Polishing & Stability
- **Goal Reference:** Prepare Numen as a reusable engine for multiple shipped games
- **Status:** Not started
- **Owner:** TBD

## Objective
Establish policies and supporting infrastructure for deprecating APIs, communicating changes, and tagging releases (starting with v1.0) so downstream games can upgrade safely.

## Acceptance Criteria
- Documented semantic versioning strategy (Major/Minor/Patch) stored in repo.
- Deprecation annotations used with clear replacement guidance and timelines.
- Tooling (scripts or CI checks) enforces version bumps when API changes occur.
- Release checklist includes updating changelog, roadmap links, and notifying stakeholders.

## Implementation Notes
- Consider auto-generating release notes from conventional commit metadata.
- Provide templates for PRs introducing breaking changes to capture migration steps.

## References
- project/ROADMAP.md#phase-9-—-polishing--stability
- AGENTS instructions (commit guidelines)
