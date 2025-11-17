# NumenNetwork

**Overview**
Defines networking packets, serialization, compression, and transport abstractions for moving simulation data between peers.

**Responsibilities**
- Model `CommandPacket`, `SnapshotPacket`, `DeltaPacket`, `TimeSyncPacket` types
- Provide binary encoding/decoding + compression utilities
- Expose `NetworkTransport` protocol and mock transports

**Dependencies**
- Imports NumenCore for shared types and serialization helpers
- No dependence on runtime, rendering, or Axis

**Key APIs & Types**
- Packet structs and codec helpers
- `NetworkTransport` protocol plus test doubles

**Testing Notes**
House transport/codec tests under `Tests/NumenNetworkTests`; integration tests ensure packets round-trip through mocked transports.

**References**
- project/ARCHITECTURE.md
- project/ROADMAP.md

