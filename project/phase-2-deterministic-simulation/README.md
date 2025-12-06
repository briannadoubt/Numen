# Phase 2 — Deterministic Simulation Kernel

**Overview**
Implement the headless simulation runtime including world/entity state, fixed-timestep stepping, input application, and determinism tests.

**Current Status**
Not started (requires Phase 1 types).

**Key Deliverables**
- `WorldState` container with authoritative data
- `EntityState` schema capturing transforms/attributes
- Fixed-timestep stepping system
- Deterministic command application APIs
- Minimal movement and collision framework
- Snapshot/delta generation logic
- Simulation determinism test suite

**Milestone Signals**
- Same inputs always yield identical states; standalone simulation harness passes deterministic tests.

**Workstreams**
- `backlog/` – capture planned deliverables sourced from project/ROADMAP.md.
- `in-progress/` – move cards here once active work starts for this phase.
- `done/` – archive completed artifacts plus follow-up notes.

**References**
- project/ROADMAP.md
- project/ARCHITECTURE.md
