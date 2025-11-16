# `NumenServer` Standalone Executable Target

- **Phase:** Phase 7 — Headless Server Support
- **Goal Reference:** Support dedicated authoritative servers
- **Status:** Not started
- **Owner:** TBD

## Objective
Introduce a Swift package executable target (`NumenServer`) that boots the runtime in headless mode, loads configs, and exposes CLI flags for deployment environments.

## Acceptance Criteria
- `Package.swift` defines the executable with dependencies on NumenCore/Simulation/Network/Runtime (no RealityKit).
- Entry point supports configuration via CLI arguments or config files (tick rate, transport endpoints, logging level).
- Build/test commands (`make ACTION=run TARGET=NumenServer PLATFORM=linux`) compile under macOS and Linux.
- README or docs detail deployment steps for macOS/Linux servers.

## Implementation Notes
- Keep dependencies minimal to reduce container size.
- Provide sample systemd or launchd scripts in documentation when ready.

## References
- project/ROADMAP.md#phase-7-—-headless-server-support
- project/ARCHITECTURE.md dedicated server mode
