# Phase 5 — RealityKit Visualization Layer

**Overview**
Deliver the RealityKit renderer, entity lifecycle management, and interpolation systems to visualize authoritative snapshots.

**Current Status**
Not started (blocked on runtime callbacks).

**Key Deliverables**
- `NumenRKRenderer` implementation
- Entity spawn/despawn management tied to `EntityID`
- Transform interpolation buffers with correction awareness
- Prototype visual entities (capsules, cubes, placeholders)
- Camera rig helpers for AR/desktop modes
- RealityKit-to-simulation ID registry
- Visual-only components and debug overlays

**Milestone Signals**
- Sample RealityKit app shows local sim ticking with snapshot-driven entity motion.

**Workstreams**
- `backlog/` – capture planned deliverables sourced from project/ROADMAP.md.
- `in-progress/` – move cards here once active work starts for this phase.
- `done/` – archive completed artifacts plus follow-up notes.

**References**
- project/ROADMAP.md
- project/ARCHITECTURE.md
