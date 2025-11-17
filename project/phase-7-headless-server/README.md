# Phase 7 — Headless Server Support

**Overview**
Build the dedicated NumenServer executable, Vapor/WebSocket transport, and session management so authoritative servers can run headless.

**Current Status**
Not started (awaiting multiplayer runtime maturity).

**Key Deliverables**
- `NumenServer` standalone executable target
- Vapor/WebSocket transport conforming to `NetworkTransport`
- Server tick loop parity with client host
- Message routing plus player session management
- Headless simulation testing harness

**Milestone Signals**
- Clients join the dedicated server, which runs identically to host builds and scales beyond device limits.

**Workstreams**
- `backlog/` – capture planned deliverables sourced from project/ROADMAP.md.
- `in-progress/` – move cards here once active work starts for this phase.
- `done/` – archive completed artifacts plus follow-up notes.

**References**
- project/ROADMAP.md
- project/ARCHITECTURE.md
