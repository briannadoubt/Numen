# Initial Test Targets Set Up

- **Phase:** Phase 0 — Foundation & Scaffolding
- **Goal Reference:** Establish the project structure and shared infrastructure (project/ROADMAP.md)
- **Status:** Not started
- **Owner:** TBD

## Objective
Create baseline `NumenTests` (or module-scoped) bundles plus the integration harness under `Tests/NumenIntegrationTests` so that future work can add coverage aligned with the roadmap testing guidelines.

## Acceptance Criteria
- `Tests/NumenIntegrationTests` target exists in `Package.swift` and compiles a placeholder test referencing `import Numen`.
- Each library target has an associated empty test target or placeholder as appropriate for the current Swift Package manifest.
- `make ACTION=test` runs without build errors and executes at least the placeholder test cases.
- XCTest plan `Numen.xctestplan` (if used) references the new targets or is updated to match the package manifest.

## Implementation Notes
- Mirror the integration-test philosophy documented in project instructions by focusing on facade-level coverage rather than per-module detail for now.
- Keep tests deterministic so they can later verify simulation outputs.

## References
- project/ROADMAP.md#phase-0-—-foundation--scaffolding
- README.md (Testing guidelines section)
