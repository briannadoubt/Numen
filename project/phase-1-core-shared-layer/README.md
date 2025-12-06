# Phase 1 — Core Types & Shared Layer

**Overview**
Define the shared vocabulary for IDs, commands, math utilities, and serialization helpers that every subsystem depends on.

**Current Status**
Not started (blocked on Phase 0 completion).

**Key Deliverables**
- Identifier wrappers for `EntityID`, `PlayerID`, `Tick`, `SimTime`
- Canonical `PlayerCommand` schema aligned with Axis
- Deterministic math utilities (Vec2/Vec3, transforms, angles)
- `WorldSnapshot` and `DeltaUpdate` shell types
- Engine configuration structs for tick, networking, runtime
- Serialization helpers covering JSON and binary stubs

**Milestone Signals**
- NumenCore is stable and imported everywhere; later phases depend on these types.

**Workstreams**
- `backlog/` – capture planned deliverables sourced from project/ROADMAP.md.
- `in-progress/` – move cards here once active work starts for this phase.
- `done/` – archive completed artifacts plus follow-up notes.

**Task Sequencing**
- Always select the backlog card with the lowest leading numeral (e.g., `01-...`, `02-...`) before starting new work.
- Do not branch off a higher-numbered card if a lower-numbered file still lives in `backlog/`.
- If the lowest-numbered card is already in `in-progress/`, finish it (move to `done/`) before beginning the next numeral.

**References**
- project/ROADMAP.md
- project/ARCHITECTURE.md
