# Serialization Helpers (JSON + Binary Stubs)

- **Phase:** Phase 1 — Core Types & Shared Layer
- **Goal Reference:** Define the shared vocabulary of the engine
- **Status:** In Progress
- **Owner:** TBD

## Objective
Implement reusable coders/decoders that can serialize engine data models (IDs, player commands, snapshots) to JSON for debugging and to an efficient binary stub for future network packets.

## Acceptance Criteria
- Shared encoder/decoder utilities live in `NumenCore` with protocols that other modules can adopt.
- JSON helpers provide human-readable dumps for debugging CLI tools.
- Binary stubs specify byte order, version numbers, and reserved fields so Phase 3 can optimize without breaking compatibility.
- Unit tests verify deterministic byte generation across platforms.

## Implementation Notes
- Consider namespacing under `NumenCodec` to avoid collisions.
- Document tradeoffs and extension points for compression algorithms planned for Phase 3.

## Working Notes
- [ ] Shared encoder/decoder utilities live in `NumenCore` under a `NumenCodec` namespace.
- [ ] JSON helpers provide readable dumps for CLI + debugging tools.
- [ ] Binary stub descriptors capture byte order, versioning, and reserved bits.
- [ ] Unit tests prove deterministic serialization for example payloads.
- [ ] Extension points for compression documented for Phase 3 follow-ups.

## References
- project/ROADMAP.md#phase-1-—-core-types--shared-layer
- project/ARCHITECTURE.md (Networking + Serialization discussions)
