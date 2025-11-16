# Round-Trip Encoding Tests

- **Phase:** Phase 3 — Networking Protocol & Packets
- **Goal Reference:** Formalize how the simulation state moves between peers
- **Status:** Not started
- **Owner:** TBD

## Objective
Build automated tests that encode/decode all packet types through the binary codec, ensuring lossless transformation and compatibility with snapshot/delta application.

## Acceptance Criteria
- Tests cover success cases plus malformed/old-version payloads.
- Harness compares original packet structs to decoded results using `XCTAssertEqual`.
- Includes performance regression checks or asserts for maximum payload sizes.
- Runs as part of `make ACTION=test` and CI.

## Implementation Notes
- Reuse fixtures generated from real simulation data to avoid artificial cases.
- Capture golden files for future compatibility checks.

## References
- project/ROADMAP.md#phase-3-—-networking-protocol--packets
- README.md (Testing guidelines)
