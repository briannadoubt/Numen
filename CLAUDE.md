# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Related Projects

- **NumenDemo** (`/Users/bri/dev/NumenDemo`): Example game app that demonstrates Numen engine features. Update this when adding new engine capabilities to ensure features are properly integrated and tested in a real game context.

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
