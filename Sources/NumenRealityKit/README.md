# NumenRealityKit

**Overview**
RealityKit-based rendering layer that visualizes simulation snapshots without becoming authoritative.

**Responsibilities**
- Implement `NumenRKRenderer` and entity spawn/despawn logic
- Handle interpolation, smoothing, and RealityKit camera helpers
- Maintain ID registry mapping simulation entities to RealityKit instances

**Dependencies**
- Depends on NumenCore + NumenRuntime; isolates RealityKit imports here
- No linkage back into simulation/networking to preserve separation

**Key APIs & Types**
- Renderer delegates/adapters exposed to runtime callbacks
- Utility factories for prototype entities and visual-only components

**Testing Notes**
`Tests/NumenRealityKitTests` should cover renderer bindings and ID registry behavior; visual inspection lives in sample apps

**References**
- project/ARCHITECTURE.md
- project/ROADMAP.md

