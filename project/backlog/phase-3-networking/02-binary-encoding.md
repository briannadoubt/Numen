# Binary Encoding & Decoding (Lossless, Versioned)

- **Phase:** Phase 3 — Networking Protocol & Packets
- **Goal Reference:** Formalize how the simulation state moves between peers
- **Status:** Not started
- **Owner:** TBD

## Objective
Implement efficient binary encoders/decoders for the packet structures, ensuring deterministic byte layouts, schema versioning, and compatibility safeguards.

## Acceptance Criteria
- Encoder outputs include magic numbers, version fields, and CRC/reserved bytes.
- Decoder validates version compatibility and gracefully rejects unsupported packets.
- Round-trip serialization/deserialization preserves every field of packet structs.
- Performance benchmarks or profiling notes confirm the encoder meets latency budgets for 60 Hz networking.

## Implementation Notes
- Consider streaming APIs to avoid intermediate allocations.
- Integrate with Phase 1 serialization helpers to avoid code duplication.

## References
- project/ROADMAP.md#phase-3-—-networking-protocol--packets
- README.md (NumenNetwork responsibilities)
