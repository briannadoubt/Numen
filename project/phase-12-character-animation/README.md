# Phase 12 — Character Controller & Animation

**Overview**
Provide ready-to-use character movement components and skeletal animation support. Build on Phase 11 physics essentials to create polished, game-ready character controls.

**Current Status**
Complete.

**Key Deliverables**

### 12.1 — Character Controller Component
- Encapsulated character movement state machine
- Ground, air, and wall states
- Configurable movement parameters
- Integration with existing input system

### 12.2 — Jump Mechanics
- Basic jump with configurable height/duration
- Variable jump height (hold to jump higher)
- Double jump / multi-jump
- Wall jump with directional push
- Coyote time (grace period after leaving ground)
- Jump buffering (input queuing)

### 12.3 — Slope & Step Handling
- Walk up slopes within angle threshold
- Slide down steep slopes
- Step up small obstacles automatically
- Snap to ground on descents
- Configurable step height and slope limits

### 12.4 — Skeletal Animation Foundation
- Skeleton/bone hierarchy in simulation layer
- Pose representation (bone transforms)
- Animation clip format and loading
- Playback system with timing

### 12.5 — Animation State Machine
- State graph with transitions
- Transition conditions (parameters, events)
- Blend time configuration
- Any-state transitions (interrupts)

### 12.6 — Blend Trees & Layers
- 1D blend (walk/run by speed)
- 2D blend (directional locomotion)
- Animation layers (base + upper body)
- Additive animations (breathing, hit react)
- Masked blending (animate only certain bones)

### 12.7 — Root Motion
- Extract movement from animation
- Apply to character position
- Blend between root motion and physics
- Network sync for root motion

### 12.8 — RealityKit Animation Bridge
- Map simulation skeleton to RealityKit entities
- Sync animation state to renderer
- Support for USDZ skeletal meshes

**Design Principles**
1. **Game-ready defaults**: Works great out of the box
2. **Physics-integrated**: Respects gravity, collision, ground state from Phase 11
3. **Network-aware**: Animation state syncs for multiplayer
4. **Deterministic**: Same inputs produce same animation state
5. **Demo integration**: Each feature must be demonstrated in NumenDemo app

**Architecture Notes**
- Character controller lives in NumenSimulation (no RealityKit dependency)
- Animation data structures in NumenCore for networking
- RealityKit bridge in NumenRealityKit for visualization
- DSL provides `.characterController()` and `.animated()` modifiers

```
NumenSimulation                        NumenRealityKit
┌──────────────────┐                   ┌──────────────────┐
│  AnimationPlayer │                   │  SkeletonBridge  │
│  Pose (per tick) │──────────────────▶│  Joint entities  │
│  Skeleton ref    │                   │  Bone transforms │
└──────────────────┘                   └──────────────────┘
        ▲                                       │
        │                                       ▼
  Simulation Tick                        RealityKit Update
        │                                 (interpolated)
        └───────────────────────────────────────┘
```

**Milestone Signals**
- Third-person character moves with polished feel
- Jumping and platforming feel responsive
- Animations blend smoothly during gameplay
- Works correctly in multiplayer with prediction
- NumenDemo player has animated character model

**Dependencies**
- Phase 11: Ground detection, collision events, friction

**Workstreams**
- `backlog/` — planned tasks
- `in-progress/` — active work
- `done/` — completed artifacts

**References**
- project/phase-11-physics-essentials/
- GDC talks on character controllers
- Unity/Unreal animation system documentation
