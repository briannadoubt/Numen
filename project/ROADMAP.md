# Numen Roadmap

This roadmap outlines the development stages for Numen, a modular Swift-based game engine centered around deterministic simulation, scalable multiplayer, and RealityKit visualization.
It is meant to guide incremental builds by humans and AI-assisted tools, with clear milestones and deliverables at each stage.

The roadmap is divided into **phases**. Each phase can be completed independently, but they build toward a cohesive, reusable engine.

---

# Phase 0 — Foundation & Scaffolding

**Goal:** Establish the project structure and shared infrastructure.

### Deliverables

* All module targets created:

  * `Numen`
  * `NumenCore`
  * `NumenSimulation`
  * `NumenNetwork`
  * `NumenRuntime`
  * `NumenRealityKit`
* Initial test targets set up
* Basic `Package.swift` configured
* Axis linked into `NumenCore` and `NumenSimulation`
* Placeholder README files per module
* CI pipeline (optional)

### Completion Criteria

* Project builds with empty modules
* `import Numen` successfully re-exports internal modules

---

# Phase 1 — Core Types & Shared Layer

**Goal:** Define the shared vocabulary of the engine.

### Deliverables

* `EntityID`, `PlayerID`, `Tick`, `SimTime`
* `PlayerCommand` schema aligned with Axis
* Core math utilities (Vec2/Vec3, angles, transforms)
* `WorldSnapshot` + `DeltaUpdate` basic structures (empty shells)
* Config structs (tick rate, networking config, runtime config)
* Serialization helpers (JSON, binary stubs)

### Completion Criteria

* NumenCore fully stable and imported by all modules
* All subsequent phases depend on these types

---

# Phase 2 — Deterministic Simulation Kernel

**Goal:** Build NumenSimulation as a headless, pure, deterministic runtime.

### Deliverables

* `WorldState` container
* `EntityState` baseline schema (position, velocity, attributes)
* Fixed-timestep stepping system
* Input application (`apply(_:to:)`)
* Minimal movement + basic collision framework
* Snapshot/delta generation logic
* Simulation tests for determinism

### Completion Criteria

* Running the same inputs → same world state across runs
* Simulation executable in isolation (command line harness optional)
* First deterministic test suite passing

---

# Phase 3 — Networking Protocol & Packets

**Goal:** Formalize how the simulation state moves between peers.

### Deliverables

* Packet structures:

  * `CommandPacket`
  * `SnapshotPacket`
  * `DeltaPacket`
  * `TimeSyncPacket`
* Binary encoding/decoding (lossless, versioned)
* Compression for deltas (struct-level diffing)
* `NetworkTransport` protocol
* A mock transport for testing
* Round-trip encoding tests

### Completion Criteria

* All packets encode/decode correctly
* Deltas reconstruct snapshots reliably
* Simulation snapshots travel cleanly through mock network layer

---

# Phase 4 — Engine Runtime (Coordinator)

**Goal:** Connect input, simulation, networking, and rendering.

### Deliverables

* `NumenEngine` main class
* Tick scheduling (game loop)
* Single-player mode
* Host-authority multiplayer:

  * Receive local input
  * Distribute commands & snapshots
  * Reconciliation hooks
* Runtime callbacks for renderers
* Logging and diagnostics

### Completion Criteria

* A sample app running:

  * The simulation
  * Network mock
  * Renderer stub receiving snapshots

---

# Phase 5 — RealityKit Visualization Layer

**Goal:** Build a stable presentation layer for simulation output.

### Deliverables

* `NumenRKRenderer`
* Entity spawn/despawn management
* Transform interpolation system
* Simple visual prototype entities (capsules, cubes, placeholders)
* Camera rig helpers
* RealityKit-to-simulation ID registry
* Visual-only components (effects, highlights, debug overlays)

### Completion Criteria

* A sample RealityKit app showing:

  * Local sim ticking
  * Rendered entities moving/responding to input
  * Snapshot-driven updates

---

# Phase 6 — Multiplayer Integration

**Goal:** Full round-trip multiplayer prototype.

### Deliverables

* Complete client/host networking wiring
* Snapshot broadcast + delta optimization
* Input acknowledgement and sequence tracking
* Reconciliation + correction smoothing
* Time synchronization system
* Network diagnostics (latency, tick drift)

### Completion Criteria

* Two devices can:

  * Connect
  * Share input
  * Stay in sync
  * Render matching states
* Runs at stable tick rate with prediction enabled

---

# Phase 7 — Headless Server Support

**Goal:** Support dedicated authoritative servers.

### Deliverables

* A standalone executable target (NumenServer)
* Vapor/WebSocket transport implementation
* Server tick loop identical to client host loop
* Message routing and player session management
* Headless simulation testing harness

### Completion Criteria

* Clients can join a dedicated server
* Simulation runs identically on server and host
* Server can scale beyond device capability

---

# Phase 8 — Tools, Extensibility & Developer Experience

**Goal:** Solidify the experience for developers building games on Numen.

### Deliverables

* High-level engine configuration API
* Component system for extending simulation
* Debug UI for:

  * entity lists
  * snapshots
  * network stats
  * tick timelines
* Replay system (record snapshots + commands)
* Documentation: full module READMEs

### Completion Criteria

* Minimal game example (`NumenExampleGame`)
* Engine feels plug-and-play:

  ```swift
  import Numen

  let engine = NumenEngine(config: .multiplayer)
  engine.start()
  ```

---

# Phase 9 — Polishing & Stability

**Goal:** Prepare Numen as a reusable engine for multiple shipped games.

### Deliverables

* API stabilization across modules
* Deprecation + versioning strategy
* Cleaned-up internal boundaries
* Performance tuning
* Expanded test coverage
* Rendering abstraction points for future non-RealityKit frontends

### Completion Criteria

* Numen can power multiple independent game prototypes without modification
* Version 1.0 tagged

---

# Phase 10 — Declarative DSL & SwiftUI-Style API

**Goal:** Introduce a SwiftUI-inspired declarative API layer.

### Deliverables

* `NumenScene` result builder as root container
* Basic primitives: `Sphere`, `Box`, `Model`, `Ground`
* Simulation modifiers: `.simulatable()`, `.velocity()`, `.mass()`, `.collider()`
* Input modifiers: `.controllable()`, `.input()`
* Network modifiers: `.networked()`, `.predicted()`, `.interpolated()`
* Visual modifiers: `.material()`, `.color()`, `.opacity()`
* Lifecycle events: `.onSpawn()`, `.onDespawn()`, `.onCollision()`
* Example game rewrite using DSL

### Completion Criteria

* A simple game can be expressed in <50 lines of declarative code
* Zero manual hook wiring for common use cases

---

# Phase 11 — Physics Essentials

**Goal:** Build foundational physics capabilities on the existing movement and collision system.

### Deliverables

* Global gravity system with per-entity scale
* Restitution (bounce) in collision resolution
* Surface friction for sliding behavior
* Collision events and trigger volumes
* Ground detection for jump gating
* Physics debug visualization

### Completion Criteria

* Entities fall with configurable gravity
* Bouncy objects rebound realistically
* Triggers fire events without physical response
* All physics deterministic across runs

---

# Phase 12 — Character Controller & Animation

**Goal:** Provide ready-to-use character movement and skeletal animation support.

### Deliverables

* Character controller component with ground/air states
* Jump, double-jump, wall-jump mechanics
* Slope handling and step climbing
* Skeletal animation integration
* Animation state machine
* Blend trees and transitions
* Root motion support

### Completion Criteria

* Polished character movement out of the box
* Animations blend smoothly with physics
* Works with networked prediction

---

# Phase 13 — Rigid Body Dynamics

**Goal:** Full physics simulation with forces, impulses, and constraints.

### Deliverables

* Force and impulse accumulation system
* Rotational dynamics (torque, angular momentum)
* Continuous collision detection (swept volumes)
* Physics constraints (joints, springs, limits)
* Compound colliders
* Physics materials system
* Sleeping/activation for performance

### Completion Criteria

* Physically realistic object interactions
* Stable stacking and constraints
* Performance scales to 100+ active bodies

---

# Long-Term Vision

Numen is intended to grow into a Swift-native engine that provides:

* predictable simulation
* modern multiplayer systems
* clean rendering abstractions
* high modularity
* strong testability
* AI/agent-friendly architecture

The roadmap above defines the sequence required to reach that goal while keeping the system evolvable.
