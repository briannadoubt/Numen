# Numen Architecture

Numen is a modular real-time simulation and multiplayer engine built entirely in Swift.
Its architecture cleanly separates simulation, networking, orchestration, and rendering, enabling platform-agnostic gameplay logic, headless execution, RealityKit-based visualization, and scalable multiplayer flows.

This document provides a high-level description of how Numen is structured internally, how the modules interact, and the design constraints guiding each subsystem.

---

# 1. Architectural Goals

Numen is designed to support:

* Deterministic simulation independent of rendering
* Headless execution for server authority
* Peer-hosted multiplayer with reconciliation
* RealityKit visualization without coupling to game rules
* Modular engine growth with clean boundaries
* Extensibility across multiple game projects
* Minimal integration cost for game developers (`import Numen`)

Numen’s structure reflects these needs by enforcing a strict vertical separation of concerns: input → simulation → networking → runtime → rendering.

---

# 2. High-Level Engine Layering

Numen is built from five major engine modules plus a facade:

```
Axis (external input system)
   │
   ▼
NumenCore         ← foundational shared layer
   │
   ▼
NumenSimulation   ← deterministic headless sim layer
   │
   ▼
NumenNetwork      ← protocol + transport layer
   │
   ▼
NumenRuntime      ← orchestrator / engine lifecycle
   │
   ▼
NumenRealityKit   ← RealityKit visualization layer
   │
   ▼
Numen (facade)    ← public surface re-exported for games
```

Each module is isolated inside the Swift package as an independent library target.
The facade module re-exports their public APIs, giving the engine a unified import interface.

---

# 3. Module Roles & Boundaries

## 3.1 NumenCore

The foundation layer used by all other modules.

**Contains:**

* shared math utilities
* identifiers (entity IDs, player IDs, ticks)
* `PlayerCommand` model, integrating with Axis
* serialization/encoding helpers
* configuration primitives

**Does not contain:**

* simulation logic
* networking logic
* rendering code

**Imports:**

* Axis (external)
* No internal dependencies

**Design constraints:**
NumenCore must remain minimal and type-focused.
Anything placed here becomes part of the shared contract for all modules.

---

## 3.2 NumenSimulation

A deterministic, real-time simulation engine with no dependency on rendering or network layers.

**Responsibilities:**

* step the world using a fixed timestep
* maintain world state and entity state
* apply input commands
* execute game logic (movement, collisions, effects)
* generate authoritative snapshots and delta updates

**Does not contain:**

* RealityKit entities
* any Apple UI frameworks
* network transport logic

**Imports:**

* NumenCore
* Axis

**Design constraints:**
The simulation must remain fully headless and reproducible in tests, server processes, or deterministic replay.

---

## 3.3 NumenNetwork

Defines Numen’s multiplayer data model and abstracts transport mechanisms.

**Responsibilities:**

* encode/decode simulation snapshots
* encode/decode player commands
* diff compression
* tick sequence validation
* time synchronization
* `NetworkTransport` protocol and optional transport implementations

**Does not contain:**

* simulation stepping
* rendering logic
* direct RealityKit object references

**Imports:**

* NumenCore

**Design constraints:**
The network layer must describe *what* data flows, not *why* or *how* the world works.

---

## 3.4 NumenRuntime

The engine coordinator that links input → simulation → networking → rendering.

**Responsibilities:**

* scheduling and timestep orchestration
* simulation stepping
* applying inputs from Axis
* dispatching snapshots to remote peers
* receiving snapshots and commands
* selecting the correct authority mode (host/client/server)
* integrating with a renderer via a stable protocol

**Does not contain:**

* RealityKit rendering code
* low-level simulation logic
* network transport encoding details

**Imports:**

* NumenCore
* NumenSimulation
* NumenNetwork
* Axis (input polling)

**Design constraints:**
NumenRuntime must expose a minimal, predictable API for the game app (e.g., `NumenEngine`) without leaking module complexity.

---

## 3.5 NumenRealityKit

Optional visualization layer for rendering Numen simulation output using RealityKit.

**Responsibilities:**

* map simulation state to RealityKit entities
* spawn/despawn entities as needed
* update transforms, animations, and visual components
* interpolate between authoritative snapshots
* provide camera rigs and optional visual helpers

**Does not contain:**

* simulation logic
* networking logic
* player input handling

**Imports:**

* NumenCore
* NumenRuntime
* RealityKit

**Design constraints:**
NumenRealityKit must remain a thin, replaceable visualization layer.
It is not the simulation authority.

---

# 4. Facade Module: Numen

The top-level module `Numen` re-exports the public interface of all engine modules.
Game developers do:

```swift
import Numen

let engine = NumenEngine(config: .default)
engine.start(mode: .multiplayer)
```

Internally, Numen provides:

* re-exports using `@_exported import`
* shared entry points
* optional convenience API

This approach preserves internal modularity while keeping the public API extremely simple.

---

# 5. Engine Data Flow

The engine maintains a consistent real-time loop that flows through the modules as follows:

```
Axis (input)
     │
     ▼
NumenCore.PlayerCommand
     │
     ▼
NumenSimulation.step(dt)
     │
     ▼
authoritative WorldSnapshot
     │
     ├────► NumenNetwork (serialize → send to peers)
     │
     └────► NumenRuntime (dispatch to renderer)
                 │
                 ▼
          NumenRealityKit
```

This strict directional flow prevents circular dependencies and ensures that visual, input, and simulation layers remain cleanly decoupled.

---

# 6. Authority Modes

Numen supports multiple operational modes:

## Host-Authority Mode

* One peer runs NumenSimulation
* All other peers receive snapshots/deltas
* NumenRuntime mediates corrections and prediction

## Dedicated Server Mode

* A headless process runs NumenSimulation
* Clients run NumenRealityKit for visualization
* NumenNetwork handles bidirectional messaging

## Local Single-Player Mode

* A single device runs the full loop
* NumenNetwork disabled or simulated
* NumenRealityKit optional

All three modes share the same simulation code and network protocol.

---

# 7. Rendering Is Optional

NumenRealityKit is a pluggable front end.
Any other rendering technology (Metal, SceneKit, custom GPU pipelines) can be added as a new module without affecting simulation or networking.

The simulation runs completely independently of visuals.

---

# 8. Testing Strategy

Numen was designed to be fully testable:

**Unit Tests:**

* NumenCore: math, identifiers, serialization
* NumenSimulation: determinism, state diffs
* NumenNetwork: encoding, packet round-trip
* NumenRuntime: single-tick stepping, authority roles

**Integration Tests:**

* full input → simulation → snapshot → decode loops
* time-stepped replay
* multi-peer synchronization scenarios

RealityKit rendering is not unit-tested; only the bindings are validated.

---

# 9. Long-Term Intent

Numen is expected to evolve into a reusable engine capable of powering multiple games.
To support this future, the architecture emphasizes:

* clean separations between logic, transport, and visuals
* forward compatibility with headless simulation servers
* stable shared types
* minimal API surface at the facade level
* deterministic behavior as a first-class principle

---

This document serves as the architectural reference for Numen’s development and for future expansion by automated tools or code-generation models.
