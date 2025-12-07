# Phase 11 — Physics Essentials

**Overview**
Build foundational physics capabilities on top of the existing movement and collision system. Wire up the physics properties already defined in the DSL (gravity, restitution, friction) and add trigger/collision events.

**Current Status**
In progress. 11.1–11.3 complete.

**Key Deliverables**

### 11.1 — Global Gravity System
- Add `gravity: SimVec3` to `EngineConfiguration.Simulation`
- Add `.gravity(_:)` scene modifier to DSL
- Apply gravity in `MovementSystem.integrate()` before velocity integration
- Per-entity gravity scale modifier (`.gravityScale(_:)`)

### 11.2 — Restitution (Bounce)
- Read restitution from entity attributes during collision resolution
- Reflect velocity along collision normal scaled by combined restitution
- Combined restitution formula: `sqrt(a.restitution * b.restitution)`

### 11.3 — Friction
- Implement surface friction during ground/wall contact
- Reduce tangential velocity component based on friction coefficient
- Combined friction: `sqrt(a.friction * b.friction)`

### 11.4 — Collision Events & Triggers
- Add `isTrigger` flag to collision component
- Triggers detect overlap but don't resolve physically
- Fire `onCollisionEnter`, `onCollisionExit` events
- Wire events to DSL `.onCollision { }` modifier

### 11.5 — Ground Detection
- Add `isGrounded` state to entity kinematics
- Detect when entity is resting on surface
- Expose via DSL for jump gating

### 11.6 — Physics Debug Visualization
- Optional collision bounds rendering in RealityKit
- Velocity vectors and contact points as debug overlays
- Toggle via `.debugPhysics()` scene modifier

### 11.7 — Continuous Collision Detection
- Replace discrete collision with swept AABB / time-of-impact detection
- Prevent fast objects tunneling through thin geometry
- Entities stop exactly at contact points, no clipping
- Multiple sequential collisions handled within single frame

**Design Principles**
1. **Determinism first**: All physics math in NumenSimulation, no RealityKit physics
2. **Build on existing**: Wire up properties already defined in DSL
3. **Events through WorldState**: Use existing `pendingEvents` system
4. **Backwards compatible**: Don't break existing movement code
5. **Demo integration**: Each feature must be demonstrated in NumenDemo app

**Architecture Notes**
- Physics properties stored in entity attributes for network sync
- Combined material properties (restitution, friction) computed at collision time
- Ground detection feeds into future character controller (Phase 12)

**Milestone Signals**
- Entities fall with configurable gravity
- Bouncy objects rebound realistically
- Friction affects sliding behavior
- Triggers fire events without physical response
- All physics deterministic across runs
- NumenDemo showcases all physics features

**Roadmap Context**
This is the first of three physics phases:
- **Phase 11**: Essentials (gravity, bounce, friction, triggers) ← current
- **Phase 12**: Character Controller & Animation
- **Phase 13**: Rigid Body Dynamics

**Workstreams**
- `backlog/` — planned tasks
- `in-progress/` — active work
- `done/` — completed artifacts

**References**
- project/ARCHITECTURE.md
- NumenSimulation/MovementSystem.swift
- NumenDSL/Modifiers/SimulationModifiers.swift
