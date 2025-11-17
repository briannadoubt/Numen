# NumenRuntime

**Overview**
Coordinator that ties input, simulation, networking, and rendering together via `NumenEngine`.

**Responsibilities**
- Implement `NumenEngine` lifecycle, scheduling, and diagnostics
- Route commands to the simulation and snapshots to renderers/network transports
- Provide hooks for host/client/server authority modes

**Dependencies**
- Depends on NumenCore, NumenSimulation, NumenNetwork (and indirectly Axis via Core/Simulation)
- Exposes renderer callbacks but should not import RealityKit directly

**Key APIs & Types**
- `NumenEngine` and its configuration surface
- Tick scheduler + logging/diagnostics interfaces

**Testing Notes**
Use `Tests/NumenRuntimeTests` for scheduler/unit coverage and `Tests/NumenIntegrationTests` for full-loop scenarios.

**References**
- project/ARCHITECTURE.md
- project/ROADMAP.md

