# WorldSnapshot & DeltaUpdate Shells

- **Phase:** Phase 1 — Core Types & Shared Layer
- **Goal Reference:** Define the shared vocabulary of the engine
- **Status:** Done
- **Owner:** TBD

## Objective
Introduce placeholder `WorldSnapshot` and `DeltaUpdate` structs that describe authoritative simulation state and per-tick changes so that networking and runtime layers have stable type contracts ahead of their implementations.

## Acceptance Criteria
- Types capture metadata (tick, timestamp, version) plus collections for entities/components, even if payloads are empty shells initially.
- Provide APIs for applying deltas to snapshots (even if internals are TODO) with doc comments that define semantics.
- Codable/Equatable conformance ensures compatibility with the upcoming networking layer.
- Tests confirm that serialization preserves ordering of entity data.

## Implementation Notes
- Keep data layout cache-friendly—e.g., contiguous arrays keyed by `EntityID` rather than dictionaries where possible.
- Annotate extension points for compression/diffing planned in Phase 3.

## References
- project/ROADMAP.md#phase-1-—-core-types--shared-layer
- project/ARCHITECTURE.md sections 3.2 & 5

## Working Notes
- [x] Stub WorldSnapshot/DeltaUpdate structs with tick/timestamp/version metadata
- [x] Provide doc-commented APIs for applying deltas to snapshots
- [x] Ensure Codable/Equatable conformance plus contiguous entity/component storage
- [x] Add tests proving serialization preserves entity ordering
