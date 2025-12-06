# Phase 13 — Rigid Body Dynamics

**Overview**
Full physics simulation with forces, impulses, rotational dynamics, and constraints. This enables physically realistic object interactions like stacking, throwing, ragdolls, and mechanical systems.

**Current Status**
Planning.

**Key Deliverables**

### 13.1 — Force & Impulse System
- Force accumulator per entity
- Impulse application (instant velocity change)
- Force types: constant, spring, drag
- Mass-dependent acceleration (F = ma)
- Clear forces each tick

### 13.2 — Rotational Dynamics
- Angular velocity integration
- Torque application
- Inertia tensor (simplified: scalar or diagonal)
- Angular damping
- Rotation constraints (freeze axes)

### 13.3 — Continuous Collision Detection
- Swept volume tests for fast-moving objects
- Time-of-impact calculation
- Substep on detected collision
- Configurable CCD threshold (by velocity)

### 13.4 — Collision Shapes
- Sphere collider (exact)
- Box collider (OBB, not just AABB)
- Capsule collider
- Convex hull (optional)
- Compound colliders (multiple shapes per entity)

### 13.5 — Physics Constraints
- Fixed joint (weld two bodies)
- Hinge joint (rotation around axis)
- Ball joint (rotation around point)
- Slider joint (translation along axis)
- Spring joint (with damping)
- Distance constraint (rope/rod)
- Joint limits and motors

### 13.6 — Constraint Solver
- Iterative solver (sequential impulses)
- Configurable iteration count
- Warm starting for stability
- Contact caching
- Shock propagation for stacks

### 13.7 — Physics Materials
- Combined friction model (static + dynamic)
- Combined restitution model
- Material property database
- Per-collider material override

### 13.8 — Sleeping & Activation
- Detect stationary bodies
- Sleep threshold (velocity + time)
- Island detection (connected bodies sleep together)
- Wake on collision or force
- Significant performance win for many bodies

### 13.9 — Broad Phase Optimization
- Spatial partitioning (grid or BVH)
- Sweep and prune
- Collision pair caching
- Scales to 100+ active bodies

### 13.10 — RealityKit Physics Hybrid (Optional)
- Use RealityKit physics for visual debris
- Sync authoritative bodies to RK physics
- One-way coupling (sim → render)

**Design Principles**
1. **Determinism first**: All physics reproducible for replay/netcode
2. **Stability over accuracy**: Games need stable stacks, not scientific precision
3. **Performance budgeted**: Clear perf characteristics, configurable quality
4. **Opt-in complexity**: Simple games don't pay for advanced features
5. **Demo integration**: Each feature must be demonstrated in NumenDemo app

**Architecture Notes**
- Physics solver in NumenSimulation
- New `RigidBody` component alongside existing `Kinematics`
- Constraints stored in WorldState, processed by solver
- Broad phase runs before narrow phase collision
- Sleeping managed per-island

**Milestone Signals**
- Objects stack stably (5+ boxes)
- Thrown objects arc realistically
- Hinged doors swing naturally
- Ragdoll falls and settles
- 100 active bodies at 60 Hz
- NumenDemo includes physics playground scene

**Dependencies**
- Phase 11: Restitution, friction, collision events
- Phase 12: Optional (ragdoll uses animation skeleton)

**Workstreams**
- `backlog/` — planned tasks
- `in-progress/` — active work
- `done/` — completed artifacts

**References**
- Erin Catto's GDC presentations (Box2D author)
- "Game Physics Pearls" book
- Bullet Physics documentation
- PhysX documentation
