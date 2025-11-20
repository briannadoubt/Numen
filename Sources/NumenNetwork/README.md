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

## Transport Abstractions
- `NetworkTransport` uses async event handlers rather than threads. Call `setEventHandler` once, spawn a dedicated Task that owns the transport, and let the handler forward events onto the runtime’s scheduling actor. This keeps packet reads/writes off the render loop while still allowing transports to opt into `shareRuntimeLoop` when pairing with deterministic replay.
- `NetworkTransportConfiguration` advertises the local peer metadata and `schedulingHint` so runtime layers know whether to co-locate the transport on the tick loop (`shareRuntimeLoop`) or keep it on a background Task (`dedicatedTask`).
- `NetworkTransportEvent` surfaces state changes, inbound packets, and latency samples; hooks like `emitLatencySample` on `InProcessNetworkTransport` make it easy to feed deterministic telemetry into tests.
- `InProcessNetworkTransport` is the default implementation for unit/integration tests. It mirrors the production interface (async `connect`, `disconnect`, `send`) without sockets, so higher layers can validate behaviors before pluggable transports—Game Center, Vapor, etc.—ship in later phases.

**Testing Notes**
House transport/codec tests under `Tests/NumenNetworkTests`; integration tests ensure packets round-trip through mocked transports.

**References**
- project/ARCHITECTURE.md
- project/ROADMAP.md
