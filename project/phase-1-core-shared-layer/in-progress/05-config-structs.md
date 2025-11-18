# Engine Configuration Structs

- **Phase:** Phase 1 — Core Types & Shared Layer
- **Goal Reference:** Define the shared vocabulary of the engine
- **Status:** In Progress
- **Owner:** TBD

## Objective
Create reusable configuration containers (tick rate, networking config, runtime config) to describe how the engine should run across single-player, host-authority, and dedicated-server modes.

## Acceptance Criteria
- Config structs cover simulation cadence, prediction toggles, network endpoints, RealityKit hooks, and debug flags as described in the architecture goals.
- Defaults exist for macOS development via `NumenEngine.Config.defaultDesktop`, etc.
- Types conform to Codable and Equatable so they can be persisted or diffed in tooling.
- Runtime module APIs accept these configs rather than loose parameter bags.

## Implementation Notes
- Keep server-only options (Phase 7) behind optional sections but document them now so future work can extend the structs without breaking compatibility.
- Align naming with Swift API guidelines (per AGENTS.md instructions).

## Working Notes
- [ ] Simulation cadence struct exposes tick rate + cadence knobs.
- [ ] Prediction toggles + reconciliation window captured.
- [ ] Networking endpoints + authority mode stored in one container.
- [ ] RealityKit hook toggles captured without importing RealityKit.
- [ ] Debug flags + verbosity captured alongside defaults.
- [ ] Runtime `NumenEngine` consumes the new config and exposes defaults (desktop/device/server).
- [ ] Tests exercise Codable/Equatable + runtime defaults.

## References
- project/ROADMAP.md#phase-1-—-core-types--shared-layer
- project/ARCHITECTURE.md sections 6 & 9
