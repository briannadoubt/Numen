# Phase 10 — Declarative DSL & SwiftUI-Style API

**Overview**
Introduce a SwiftUI-inspired declarative API layer that makes building games intuitive. The scene is the root object; entities are visual primitives with modifier-based behaviors that opt into simulation, input, and networking.

**Current Status**
Planning.

**Key Deliverables**

### 10.1 — Core DSL Foundation
- `NumenScene` result builder as the root container
- Basic primitives: `Sphere`, `Box`, `Model`, `Ground`
- Position/rotation/scale modifiers
- Scene-level modifiers: `.tickRate()`, `.authority()`

### 10.2 — Simulation Modifiers
- `.simulatable()` — opts entity into physics/deterministic simulation
- `.velocity()`, `.mass()`, `.collider()` modifiers
- `.onTick { }` — per-entity tick callback
- Scene-level `.onTick { world in }` for global game logic

### 10.3 — Input Modifiers
- `.input(.wasd) { direction in }` — keyboard input
- `.input(.gesture) { }` — tap/drag gestures
- `.controllable(by: .local)` / `.controllable(by: playerID)`
- Input → PlayerCommand flow hidden from user

### 10.4 — Network Modifiers
- `.networked()` — entity syncs over network
- `.authoritative()` — server-owned entity
- `.predicted()` — client-side prediction enabled
- `.interpolated()` — smooth remote entity movement

### 10.5 — Visual Modifiers
- `.material()`, `.color()`, `.opacity()`
- `.animation()` for state transitions
- `.highlight()`, `.outline()` for selection feedback
- `.particles()` for effects

### 10.6 — Lifecycle & Events
- `.onSpawn { }`, `.onDespawn { }`
- `.onCollision { other in }`
- `.onNetworkEvent { }`
- Entity references and relationships

### 10.7 — NumenExampleGame Rewrite
- Rebuild example game using DSL
- Validate API ergonomics
- Document patterns and best practices

**Design Principles**
1. **Scene-centric**: The rendered scene is the root, not engine configuration
2. **Modifier composition**: Behaviors attach via modifiers, not inheritance
3. **Opt-in complexity**: Simple games need few modifiers; advanced features layer on
4. **Type-safe**: Result builders provide compile-time validation
5. **Discoverable**: Autocomplete guides users to available modifiers

**Architecture Notes**
- New module: `NumenDSL` (or integrate into `Numen` umbrella)
- DSL layer wraps existing `NumenEngine`, `EngineConfiguration`, hooks
- No breaking changes to underlying engine
- Result builders translate declarative syntax to imperative engine setup

**Milestone Signals**
- A simple game can be expressed in <50 lines of declarative code
- Zero manual hook wiring for common use cases
- Example game is readable by someone unfamiliar with Numen internals

**Workstreams**
- `backlog/` — planned tasks
- `in-progress/` — active work
- `done/` — completed artifacts

**References**
- SwiftUI View/modifier pattern
- TCA (The Composable Architecture) for inspiration on composition
- project/ARCHITECTURE.md for underlying engine details
