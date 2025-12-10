# Phase 15 — DSL Completeness

**Overview**
Expose simulation and runtime features that exist in lower layers but lack DSL interfaces. This phase bridges the gap between what NumenSimulation/NumenRuntime can do and what developers can access through the declarative NumenDSL API.

**Current Status**
Planning.

**Background**
Phase 10 introduced the declarative DSL with core modifiers for entities, input, and networking. However, many powerful features in NumenSimulation and NumenRuntime remain accessible only through direct engine configuration or runtime manipulation. This phase surfaces those capabilities through ergonomic DSL modifiers.

**Key Deliverables**

### 15.1 — Physics Constraints DSL
- `.joint()` modifier family for physics constraints
- Support for: HingeJoint, BallJoint, SliderJoint, DistanceJoint, SpringJoint, FixedJoint
- Joint limits configuration (softness, bounciness)
- Entity relationship syntax for connected bodies

### 15.2 — Entity Attributes DSL
- `.attribute()` modifier for health, mana, stamina, custom values
- Per-attribute min/max clamping
- Regeneration rate configuration
- Attribute queries in event callbacks

### 15.3 — Animation System DSL (Advanced)
- `.blendTree()` modifier for 1D/2D animation blending
- `.animationLayer()` for multi-layer composition
- `.boneMask()` for selective bone animation
- Animation parameter bindings
- Additive animation support

### 15.4 — World Configuration DSL
- `.randomSeed()` scene modifier for deterministic randomness
- `.maxEntities()` for entity capacity limits
- `.groundThreshold()` for surface detection tuning
- `.solverQuality()` for physics quality presets (fast, highQuality, custom)

### 15.5 — Network Configuration DSL
- `.bandwidth()` modifier for maxBytesPerTick
- `.snapshotRate()` for cadence override
- `.networkLOD()` for distance-based prioritization
- `.sessionTimeout()` for idle client handling
- `.commandThrottle()` for server-side rate limiting

### 15.6 — Prediction Configuration DSL
- `.prediction()` scene modifier with options
- `maxTicks`, `reconciliationLookback`, `correctionSmoothing`
- Position threshold for correction blending
- Enable/disable toggle

### 15.7 — Physics Behavior DSL
- `.sleep()` modifier with threshold configuration
- `.preventSleep()` for always-awake entities
- `.initialForce()` / `.initialImpulse()` for spawn forces
- `.broadPhase()` scene modifier (uniformGrid, dynamicBVH, sweepAndPrune)

### 15.8 — Debug & Replay DSL
- `.replay()` scene modifier for recording configuration
- `.debugLevel()` for log verbosity
- `.networkTrace()` toggle
- `.debugOverlay()` options (trajectories, selection outlines, hit flashes)

### 15.9 — Dedicated Server DSL
- `.serverRegion()` hint
- `.lobbyAdvertisement()` toggle
- `.metricsEndpoint()` configuration
- `.autoSuspend()` idle timeout

**Design Principles**
1. **Discoverability**: All features should be findable via autocomplete
2. **Sensible defaults**: Modifiers work without configuration; options layer on
3. **Composability**: Modifiers combine naturally without conflicts
4. **Type safety**: Invalid combinations caught at compile time where possible
5. **Parity**: Every simulation/runtime feature should have a DSL equivalent

**Architecture Notes**
- New modifiers in `NumenDSL/Modifiers/`
- Scene-level modifiers extend `NumenScene`
- Entity-level modifiers extend `NumenContent`
- Modifiers translate to `EngineConfiguration` and `EntityState` properties
- No changes to underlying simulation/runtime APIs

**Milestone Signals**
- Physics constraints can be created declaratively between entities
- Entity attributes (health, etc.) configurable at scene definition
- Animation blend trees expressible in DSL
- All network tuning accessible without touching EngineConfiguration directly
- Debug visualization togglable via scene modifier

**Dependencies**
- Phase 10: Core DSL foundation
- Phase 11: Physics essentials (constraints implementation)
- Phase 12: Character animation (blend trees, layers)
- Phase 13: Rigid body dynamics (sleep, forces)
- Phase 14: Multiplayer playtesting (network config validation)

**Workstreams**
- `backlog/` — planned tasks
- `in-progress/` — active work
- `done/` — completed artifacts

**References**
- `Sources/NumenSimulation/` — Feature implementations to expose
- `Sources/NumenRuntime/NumenRuntime.swift` — Configuration structures
- `Sources/NumenDSL/Modifiers/` — Existing modifier patterns
