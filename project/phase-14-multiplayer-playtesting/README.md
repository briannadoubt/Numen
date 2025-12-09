# Phase 14 — Multiplayer Play Testing

**Overview**
Connect the multiplayer infrastructure end-to-end so multiple clients can join a game server and play together. This phase bridges the existing networking stack (transports, packets, session management) with the server executable and client apps.

**Current Status**
Planning.

**Background**
Phase 3 (Networking) and Phase 6 (Multiplayer Integration) built the protocol layer:
- Packet encoding/decoding (commands, snapshots, deltas, time sync)
- `NetworkTransport` protocol with `InProcessNetworkTransport` (testing) and `VaporWebSocketTransport` (production)
- Session management, authentication hooks
- Prediction and reconciliation in the runtime

Phase 7 (Headless Server) created `NumenServer` but it doesn't attach transports.

This phase wires everything together for actual multiplayer gameplay.

**Key Deliverables**

### 14.1 — NumenServer WebSocket Integration
- Add `NumenNetworkVapor` dependency to `NumenServer`
- Parse `--commands`, `--snapshots`, `--time-sync` CLI args as WebSocket endpoints
- Create `VaporWebSocketTransport` instances in server mode
- Attach transports to engine before `start()`
- Handle multiple client connections

### 14.2 — Client Transport Factory
- Create a reusable WebSocket client transport factory
- Support connection to server by host:port
- Handle connection lifecycle (connecting, connected, disconnected)
- Surface connection errors to UI

### 14.3 — NumenDemo Multiplayer Mode
- Add `NumenNetworkVapor` dependency to demo app (or lightweight client transport)
- Host/Join mode selection UI
- Server address input for Join mode
- Player color/identity selection
- Connection status indicator

### 14.4 — Multi-Player Entity Spawning
- Server spawns player entities for each connected client
- Assign `controllingPlayer` based on session
- Replicate spawn to all clients via snapshots
- Handle player disconnect (remove or mark inactive)

### 14.5 — Basic Multiplayer Scene
- Create a simple multiplayer test scene
- Multiple spawn points
- Shared world state (coins, obstacles)
- Visual distinction between local and remote players

### 14.6 — Connection Robustness
- Graceful handling of client disconnect
- Server timeout for idle clients
- Reconnection flow (optional)
- Error messages for common failures

**Design Principles**
1. **Minimal viable path**: Get two players visible to each other first
2. **Leverage existing infrastructure**: Use VaporWebSocketTransport as-is
3. **Test locally first**: Same machine, two processes
4. **Progressive complexity**: Basic connect → spawn → interact

**Architecture Notes**
- Server runs headless with `VaporWebSocketTransport` in server mode
- Clients use `VaporWebSocketTransport` in client mode
- DSL's `TransportFactory` callback enables app-level transport injection
- Session manager tracks connected players and maps to PlayerIDs

**Milestone Signals**
- `NumenServer` starts and listens on WebSocket port
- Client connects and receives initial snapshot
- Two clients see each other's player entities
- Input from one client affects state visible to other
- Basic game loop works (collect coins, etc.)

**Dependencies**
- Phase 3: Network protocol and transports
- Phase 6: Multiplayer integration (prediction, reconciliation)
- Phase 7: NumenServer executable
- Phase 10: DSL with `.server()` modifier

**Workstreams**
- `backlog/` — planned tasks
- `in-progress/` — active work
- `done/` — completed artifacts

**References**
- `Sources/NumenNetworkVapor/README.md` — WebSocket transport usage
- `Sources/NumenServer/` — Current server implementation
- `Sources/NumenDSL/Engine/DSLEngineController.swift` — TransportFactory pattern
