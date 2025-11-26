# NumenNetwork

## Purpose
Networking layer that defines packet formats, codecs, and transport protocols for moving simulation data between peers without leaking rendering/runtime concerns.

## Dependency Graph
- Depends on NumenCore for snapshots, commands, IDs, and configuration types.
- Consumed by NumenRuntime for authority, transport scheduling, diagnostics, replay capture, and debug overlays.
- No dependencies on RealityKit or Axis.

## Key Types & APIs
- Packet schema: `CommandPacket`, `SnapshotPacket`, `DeltaPacket`, `TimeSyncPacket` with validation helpers.
- Encoding/decoding: `PacketBinaryCodec` + `NetworkPacket` for opaque byte transport.
- Transport contracts: `NetworkTransport`, `NetworkTransportEvent`, `NetworkTransportConfiguration`, `NetworkEndpoint`, `NetworkTransportSchedulingHint`.
- Diagnostics: `TransportDiagnosticsEvent` and `DiagnosticsCapableNetworkTransport` for feeding debug UI/replay timelines.

## Extension Points
- Implement new transports (WebSocket, UDP, Game Center, local loopback) by conforming to `NetworkTransport`; adopt `DiagnosticsCapableNetworkTransport` to surface metrics to the runtime/debug dashboard.
- Customize packet compression or endianness via `PacketBinaryCodec` before emitting `NetworkPacket`.
- Layer auth/TLS on top of transports by enriching `NetworkTransportConfiguration` and per-endpoint metadata.

## Typical Usage
```swift
import Numen

// Configure endpoints via the fluent runtime builder and let the runtime install transports.
let configuration = NumenEngine.Configuration.host
    .transport(.commands, endpoint: .init(host: "10.0.0.12", port: 9_000, transport: .udp))
    .transport(.snapshots, endpoint: .init(host: "10.0.0.12", port: 9_001, transport: .udp))
    .transport(.timeSync, endpoint: .init(host: "10.0.0.12", port: 9_002, transport: .udp))

let engine = NumenEngine(configuration: configuration)
// Engine installs `InProcessNetworkTransport` by default; swap in custom transports as they land.
```

## Testing Guidance
- Packet validation + codec round-trips belong in `Tests/NumenNetworkTests`.
- Use `InProcessNetworkTransport` for deterministic integration tests in `Tests/NumenIntegrationTests` without sockets.
- When adding new packet fields, cover validation errors so replay/debug UI render accurate diagnostics.

## Tooling & References
- See `project/ARCHITECTURE.md` for the networking boundary and authority flow.
- See `project/ROADMAP.md` (Phase 8) for replay + debug UI milestones; transport diagnostics feed into those tools.
- Vapor/WebSocket transport details live in `Sources/NumenNetworkVapor/README.md` once server endpoints are enabled.
