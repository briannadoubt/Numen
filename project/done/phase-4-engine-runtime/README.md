# Phase 4 — Engine Runtime (Coordinator)

**Overview**
Connect input, simulation, networking, and rendering via the NumenEngine coordinator, tick scheduler, and diagnostics hooks.

**Current Status**
Not started (depends on networking + simulation readiness).

**Key Deliverables**
- `NumenEngine` façade class
- Deterministic tick scheduling/game loop
- Single-player runtime mode
- Host-authority multiplayer wiring (commands, snapshots, reconciliation)
- Renderer callback/delegate surface
- Logging and diagnostics plumbing

**Milestone Signals**
- Sample app runs simulation plus mock network while renderer stub receives snapshots.

**Workstreams**
- `backlog/` – capture planned deliverables sourced from project/ROADMAP.md.
- `in-progress/` – move cards here once active work starts for this phase.
- `done/` – archive completed artifacts plus follow-up notes.

**References**
- project/ROADMAP.md
- project/ARCHITECTURE.md
