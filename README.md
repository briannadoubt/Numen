# Numen

A modular, Swift-native real-time simulation and multiplayer engine.

Numen is structured as a single Swift package containing multiple internal library targets. Each target provides a specific layer of the engine. The entire engine is accessible through the top-level `import Numen` facade, which re-exports the public APIs of the underlying modules.

This document outlines the purpose of each module, their dependencies, and their roles within the engine architecture.

---

## Overview

Numen consists of five primary modules:

* **NumenCore** — foundational shared types and utilities
* **NumenSimulation** — deterministic, headless game simulation
* **NumenNetwork** — networking protocol + transport abstraction
* **NumenRuntime** — the engine coordinator and lifecycle manager
* **NumenRealityKit** — RealityKit-based rendering layer

A thin umbrella module named **Numen** re-exports the public interface of these modules, providing a unified import surface for game projects:

```swift
import Numen
```

---

# Module Breakdown

## 1. NumenCore

**Purpose:**
Shared types and foundational utilities used across the entire engine.

**Responsibilities:**

* Basic math types (vectors, transforms, utility functions)
* Identifiers (`EntityID`, `PlayerID`, tick counters, time types)
* Serialization helpers
* Player input model (`PlayerCommand`), integrating with Axis
* Configuration types shared between modules

**Dependencies:**

* External: `Axis` (for normalized input schema)
* Internal: none

**Notes:**
NumenCore contains only pure Swift types—no RealityKit, no platform frameworks.

---

## 2. NumenSimulation

**Purpose:**
Provide a deterministic, headless simulation engine that can run on any platform (device, server, tests).

**Responsibilities:**

* World state representation
* Entity state structs
* Game logic and rules
* Fixed-timestep stepping
* Lightweight collision/physics (AABB, raycasts)
* Snapshot and delta generation for networking
* Simulation math independent from rendering

**Dependencies:**

* `NumenCore`
* External: `Axis` (consumption of `PlayerCommand`)

**Notes:**
NumenSimulation contains *zero* RealityKit references.
It must remain platform-agnostic and able to run entirely in a headless environment.

---

## 3. NumenNetwork

**Purpose:**
Define the multiplayer protocol and abstract the networking layer.

**Responsibilities:**

* Packet types for commands, snapshots, and deltas
* Encoding/decoding
* Time synchronization messages
* `NetworkTransport` protocol
* Optional transport implementations (Game Center, WebSocket/HTTP, UDP)
* Host/client/server role definitions

**Dependencies:**

* `NumenCore`

**Notes:**
NumenNetwork does not depend on the simulation.
It describes how data is moved, not how the game behaves.

---

## 4. NumenRuntime

**Purpose:**
The orchestration layer that connects input, simulation, networking, and rendering.

**Responsibilities:**

* Engine lifecycle (start/stop/restart)
* Tick scheduling
* Feeding local input into the simulation
* Processing remote commands and snapshots
* Dispatching snapshots/deltas to connected transports
* Authoritative host logic for peer-based multiplayer
* Integration point for renderers such as NumenRealityKit

**Dependencies:**

* `NumenCore`
* `NumenSimulation`
* `NumenNetwork`
* External: `Axis` (input polling)

**Notes:**
NumenRuntime is the primary API surface that game apps interact with.
It provides a small set of configuration types and entry points.

---

## 5. NumenRealityKit

**Purpose:**
RealityKit-based rendering, responsible only for visualizing the simulation.

**Responsibilities:**

* Spawn/despawn of visual entities
* Transform and animation updates
* Interpolation and smoothing between authoritative snapshots
* Camera control helpers
* Rendering of particle effects, meshes, and materials
* Mapping from simulation-defined entity representations to RealityKit entities

**Dependencies:**

* `NumenCore`
* `NumenRuntime`
* RealityKit

**Notes:**
NumenRealityKit performs no gameplay logic. It is a presenter of state, not a source of truth.

---

## 6. Numen (Facade Module)

**Purpose:**
Provide a unified import surface by re-exporting the public API of underlying modules.

**Responsibilities:**

* Re-exporting with `@_exported import`
* Surface-level convenience types or aliases

**Dependencies:**

* All public-facing modules

**Notes:**
Game targets should typically `import Numen` instead of depending on submodules directly.

---

# Engine Flow Summary

The engine follows a clear vertical separation of responsibilities:

```
Axis (external input module)
      │
      ▼
NumenCore (shared types, input model)
      │
      ▼
NumenSimulation <─── commands
      │
      ▼
NumenNetwork <────── snapshots/deltas ────► remote clients
      │
      ▼
NumenRuntime (orchestrates everything)
      │
      ▼
NumenRealityKit (presents visual state)
```

A game built on Numen typically interacts only with:

* `NumenEngine` (from NumenRuntime)
* the RealityKit renderer (from NumenRealityKit)
* `Numen` (the unified facade module)

---

# Goals

Numen is designed to support:

* deterministic real-time simulation
* headless server authoritative gameplay
* peer-hosted multiplayer
* seamless RealityKit integration
* replay and rollback capabilities
* local prediction and smoothing
* modular engine evolution over time

This architecture intentionally reflects proven networking and simulation patterns from large-scale engines while remaining Swift-native and lightweight.

---

# Next Steps

This file is meant to serve as the seed reference for further elaboration using code generation tools, local models, or design iteration. Upcoming documentation should address:

* module APIs
* lifecycle diagrams
* simulation protocol details
* networking schemas
* example integration in a game app
* testing approaches

Numen is intended to grow into a reusable engine foundation for multiple Swift-based game projects.

---

## Continuous Integration

Automated builds run via GitHub Actions (`.github/workflows/ci.yml`). Every push or pull request (any branch) and manual dispatch trigger the workflow on `macos-26` runners (Xcode 16 / Swift 6.2), executing:

1. `make ACTION=build PLATFORM=mac`
2. `make ACTION=test PLATFORM=mac`

Monitor build health in the Actions tab of the repository. Add a badge referencing `actions/workflows/ci.yml` once the repo is hosted on GitHub to surface pass/fail status on this README.

> **Private dependency note:** The CI workflow expects a GitHub Actions secret named `AXIS_PAT` with read access to `github.com/briannadoubt/Axis`. Add a personal access token with `repo` scope to repository secrets so SwiftPM can resolve the Axis package during `swift package resolve`.
