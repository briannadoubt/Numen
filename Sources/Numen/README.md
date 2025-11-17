# Numen Facade

**Overview**
Single import surface that re-exports the underlying engine modules so games interact with a concise API.

**Responsibilities**
- Expose `import Numen` convenience layer and any facade helpers
- Re-export NumenCore/Simulation/Network/Runtime/RealityKit public APIs using `@_exported import`
- Host facade-level documentation and future convenience builders

**Dependencies**
- Depends on NumenCore, NumenSimulation, NumenNetwork, NumenRuntime, NumenRealityKit
- No direct Axis, UIKit, or RealityKit usage—pass-through only

**Key APIs & Types**
- `NumenEngine` facade entry points (from Runtime)
- Future helper factories for config presets

**Testing Notes**
Use `Tests/NumenIntegrationTests` to validate facade flows end-to-end.

**References**
- project/ARCHITECTURE.md
- project/ROADMAP.md

