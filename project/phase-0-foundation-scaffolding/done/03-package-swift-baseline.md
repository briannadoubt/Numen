# Basic Package.swift Configured

- **Phase:** Phase 0 — Foundation & Scaffolding
- **Goal Reference:** Establish the project structure and shared infrastructure
- **Status:** Completed — 2025-11-17
- **Owner:** TBD

## Objective
Author the initial `Package.swift` manifest capturing all modules, platform minimums, Axis dependency pins, and Swift tools version needed to compile on Apple platforms plus Linux as called out in AGENTS.md.

## Acceptance Criteria
- `swift package describe` reports every target expected by the architecture, with dependencies declared as Core → Simulation → Network → Runtime → RealityKit → Facade.
- The manifest pins Axis (and any supporting libraries) to explicit versions in `Package.resolved`.
- Supported platforms list includes macOS plus any planned targets (iOS/iPadOS/tvOS/visionOS/Linux) with matching deployment versions used by the Makefile.
- Running `swift build` succeeds on a clean checkout using only the manifest (no Xcode project files required).

## Implementation Notes
- Keep future-proof allowances (e.g., `NumenServer` binary target placeholder) behind comments to avoid build warnings.
- Align product definitions with the `Makefile` defaults for ACTION/TARGET to avoid drift.

## References
- project/ROADMAP.md#phase-0-—-foundation--scaffolding
- README.md (`Numen` module overview)
- Makefile usage guidance in AGENTS.md instructions
