# NumenCore

**Overview**
Foundational shared types, math primitives, identifiers, and Axis input shims imported by every other module.

**Responsibilities**
- Define deterministic math types, IDs, and configuration structs
- Bridge Axis input into engine-friendly `PlayerCommand` payloads
- Own serialization helpers shared across modules

**Dependencies**
- Imports AxisCore at version 0.1.0
- No dependencies on higher-layer modules, RealityKit, or platform UI frameworks

**Key APIs & Types**
- `PlayerCommandPayload` and future command schema
- ID wrappers (`EntityID`, `PlayerID`, etc.)
- Serialization utilities (JSON/binary stubs)

**Testing Notes**
Add module-unit coverage in `Tests/NumenCoreTests` for math utilities, IDs, and encoding.

**References**
- project/ARCHITECTURE.md
- project/ROADMAP.md

