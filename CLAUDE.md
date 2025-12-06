# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Related Projects

- **NumenDemo** (`/Users/bri/dev/NumenDemo`): Example game app that demonstrates Numen engine features. Update this when adding new engine capabilities to ensure features are properly integrated and tested in a real game context.

## Review instructions
Always check the name of the branch and find the corresponding task file and make sure that all the acceptance criteria is completed.

## Task Execution Workflow
- Backlog sequencing is numeric: always work on the card whose filename in `project/**/backlog/` has the lowest leading numeral. If that card is already in `in-progress/`, finish it (move to `done/`) before selecting the next numeral. See `project/phase-1-core-shared-layer/README.md` for per-phase reminders.
- When given a backlog file path as the first message of a conversation, resolve it relative to the repo root, ensure it still lives under `project/**/backlog/`, and abort if it moved elsewhere.
    - Create a branch named `implement/<kebab-slug>` (kebab slug = filename without extension, lowercased, non-alphanumeric collapsed to `-`).
    - Run the standard lane progression for that card:
      1. `git checkout main && git pull --ff-only origin main`.
      2. `git checkout -b implement/<slug>`.
      3. `git mv` the card to the sibling `in-progress/` directory and change its Status to “In Progress.” Capture checklist notes locally so acceptance criteria stay visible.
      4. Implement the requirements in the appropriate module(s), respecting the downhill dependency flow called out above. Check off the working notes as the work is completed.
      5. Add/adjust Swift Testing test suites (unit + `Tests/NumenIntegrationTests` when behavior crosses module boundaries).
      6. Build frequently via `make ACTION=build TARGET=Numen`.
      7. Stage all related files (code, docs, backlog card) and commit `Implement <slug>`.
      8. Run `make ACTION=test` (or backlog-specified tests) and fix failures, amending the prior commit if necessary.
      9. Stop here and ask the user to review the work before moving anything to done.
      10. Move the backlog file to `done/`, update its Status to “Done/Complete,” check off the working notes, and commit `Complete <slug>`.
    - Always `git status` before finishing to confirm no extra files are touched. Pushing/PRs happen outside the automation.

## Build Commands

```bash
# Build (macOS, default target)
make ACTION=build

# Build specific target
make ACTION=build TARGET=NumenCore

# Run all tests (macOS)
make ACTION=test

# Run tests for a specific module
make ACTION=test TARGET=NumenSimulationTests

# Run a single test (use --filter with test class or method name)
swift test --filter DeterminismTests/testReplayProducesSameResult

# Run tests via xcodebuild with test plan (used by CI)
make ACTION=test-xcode PLAN=Numen

# Run the headless server
make ACTION=run TARGET=NumenServer

# Build/test for other platforms
make ACTION=build PLATFORM=vision   # visionOS
make ACTION=build PLATFORM=pad      # iPadOS
make ACTION=build PLATFORM=phone    # iOS
make ACTION=test PLATFORM=linux     # Linux (runs in container on macOS)
```

Swift 6.2 is required. Warnings are treated as errors in debug configuration.

## Architecture

Numen is a modular real-time simulation and multiplayer engine. The dependency graph flows downward:

```
NumenCore (shared types, math, identifiers, input model)
    ↓
NumenSimulation (deterministic headless simulation, no RealityKit)
    ↓
NumenNetwork (protocol, packets, transport abstraction)
    ↓
NumenRuntime (NumenEngine actor - orchestrates simulation, networking, rendering)
    ↓
NumenDSL (declarative scene builder, modifiers, lifecycle events)
    ↓
NumenRealityKit (visualization layer, no game logic)
```

Additional targets:
- **Numen**: Umbrella module that re-exports all public APIs via `@_exported import`
- **NumenNetworkVapor**: Vapor-based WebSocket transport implementation
- **NumenServer**: Headless server executable for dedicated server mode

### Key Concepts

- **NumenEngine** (`NumenRuntime/NumenRuntime.swift`): Main actor-based entry point. Manages state machine (idle → running → paused → stopped), tick scheduling, and subsystem coordination.

- **EngineConfiguration** (`NumenCore/EngineConfiguration.swift`): Nested configuration structs for simulation tick rate, prediction, networking, rendering, replay, and debug options. Supports JSON serialization.

- **Determinism**: NumenSimulation is designed for deterministic replay. Same inputs at same ticks produce identical world state. No RealityKit or platform frameworks in simulation code.

- **Authority modes**: `singlePlayer`, `hostAuthority`, `dedicatedServer` - configured via `EngineAuthorityMode` in network config.

- **Component System** (`NumenSimulation/ComponentSystem.swift`): ECS-style architecture for entity state management.

## Test Structure

Test targets mirror source modules:
- `NumenCoreTests`, `NumenSimulationTests`, `NumenNetworkTests`, `NumenRuntimeTests`, `NumenRealityKitTests`, `NumenDSLTests`
- `NumenServerTests`, `NumenServerHarness` - server-specific tests
- `NumenNetworkVaporTests` - Vapor transport tests
- `NumenIntegrationTests` - cross-module integration tests

Golden packet files for network serialization tests are in `Tests/NumenNetworkTests/Resources/GoldenPackets/`.

## External Dependencies

- **Axis** (private): Input normalization framework (`AxisCore` for input schema)
- **swift-log**: Logging facade
- **Vapor**: HTTP/WebSocket server (NumenNetworkVapor only)

## Module Boundaries

These constraints are enforced to maintain separation of concerns:
- **NumenCore**: No RealityKit, no networking implementation, no simulation logic
- **NumenSimulation**: No RealityKit or platform frameworks (pure deterministic logic)
- **NumenNetwork**: No simulation stepping, no rendering
- **NumenRuntime**: No direct RealityKit (only via renderer callbacks)
- **NumenRealityKit**: No game logic, no authority decisions
