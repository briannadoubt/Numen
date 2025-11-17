# Phase 0 — Foundation & Scaffolding

**Overview**
Establish the Swift package structure, shared infrastructure, and CI scaffolding so every module target exists and the facade builds cleanly.

**Current Status**
Planning (backlog seeded; awaiting initial scaffolding work).

**Key Deliverables**
- All module targets created (`Numen`, `NumenCore`, `NumenSimulation`, `NumenNetwork`, `NumenRuntime`, `NumenRealityKit`)
- Initial test targets configured, including `Tests/NumenIntegrationTests` placeholder
- Baseline `Package.swift` manifest with pinned dependencies
- Axis dependency wired into NumenCore and NumenSimulation
- Placeholder README files per module
- Optional CI pipeline invoking `make ACTION=build|test`

**Milestone Signals**
- Project builds with empty modules while `import Numen` re-exports internal targets.

**Workstreams**
- `backlog/` – capture planned deliverables sourced from project/ROADMAP.md.
- `in-progress/` – move cards here once active work starts for this phase.
- `done/` – archive completed artifacts plus follow-up notes.

**References**
- project/ROADMAP.md
- project/ARCHITECTURE.md
