# Phase 3 — Networking Protocol & Packets

**Overview**
Formalize packet schemas, binary codecs, compression, and transport abstractions to move simulation state between peers.

**Current Status**
Not started (awaiting simulation data structures).

**Key Deliverables**
- Packet structs for `CommandPacket`, `SnapshotPacket`, `DeltaPacket`, `TimeSyncPacket`
- Lossless, versioned binary encoding/decoding
- Delta compression layer leveraging struct-level diffs
- `NetworkTransport` protocol
- Mock transport implementation for tests
- Round-trip encoding/decoding tests

**Milestone Signals**
- Packets encode/decode correctly and deltas reconstruct snapshots through the mock transport.

**Workstreams**
- `backlog/` – capture planned deliverables sourced from project/ROADMAP.md.
- `in-progress/` – move cards here once active work starts for this phase.
- `done/` – archive completed artifacts plus follow-up notes.

**References**
- project/ROADMAP.md
- project/ARCHITECTURE.md
