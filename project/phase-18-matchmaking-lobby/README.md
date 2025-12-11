# Phase 18 — Matchmaking & Lobby

## Goal
Build the infrastructure for players to discover, create, and join game sessions — from simple server browsers to automated matchmaking.

## Background
Phase 14 established direct connect multiplayer (enter IP:port to join). This phase adds the coordination layer:
- Server browser: See available games
- Lobby system: Create/join games before starting
- Matchmaking: Automated player grouping

Phase 15.9 added DSL hooks (`.serverLobby(advertise:)`, `.serverRegion()`) that this phase implements.

## Key Concepts

### Server Browser
Servers advertise to a coordination service. Clients query the service to see available games with metadata (region, player count, game mode).

### Lobby
Pre-game waiting room where players gather before the match starts. Host can configure settings, players can ready up.

### Matchmaking
Automated system that groups players based on criteria (skill, region, party size) and assigns them to servers.

## Tasks

| # | Task | Description |
|---|------|-------------|
| 18.1 | Coordination Service Protocol | Define API for server registration and discovery |
| 18.2 | Server Advertisement | Servers register with coordination service |
| 18.3 | Server Browser Client | UI to browse and join available servers |
| 18.4 | Lobby State Machine | Pre-game lobby with ready-up flow |
| 18.5 | Lobby Synchronization | Sync lobby state across all participants |
| 18.6 | Match Start Coordination | Transition from lobby to gameplay |
| 18.7 | Region-Based Filtering | Filter servers by region (uses `.serverRegion()`) |
| 18.8 | Basic Matchmaking Queue | Queue players and create matches automatically |

## Architecture

### Coordination Service
A separate service (could be simple HTTP/WebSocket server) that tracks:
- Active servers (IP, port, region, player count, metadata)
- Lobby states
- Matchmaking queues

```
┌─────────────────┐     ┌─────────────────────┐     ┌─────────────────┐
│  Game Server 1  │────▶│                     │◀────│    Client A     │
│  (us-west-2)    │     │   Coordination      │     │                 │
└─────────────────┘     │   Service           │     └─────────────────┘
                        │                     │
┌─────────────────┐     │  - Server registry  │     ┌─────────────────┐
│  Game Server 2  │────▶│  - Lobby state      │◀────│    Client B     │
│  (eu-central-1) │     │  - Match queue      │     │                 │
└─────────────────┘     └─────────────────────┘     └─────────────────┘
```

### Lobby Flow
```
1. Host creates lobby → registered with coordination service
2. Players join lobby → lobby state synced
3. Players ready up
4. Host starts match → coordination service notifies all
5. All clients connect to game server
6. Game begins
```

## Dependencies
- Phase 14 — Multiplayer infrastructure
- Phase 15.9 — Server DSL (`.serverLobby()`, `.serverRegion()`)

## Success Criteria
- Players can browse and join public servers
- Lobby system allows pre-game coordination
- Region filtering reduces latency
- Matchmaking creates balanced matches
- Graceful handling of disconnects during lobby

## Future Considerations
- Skill-based matchmaking (ELO/MMR)
- Party system (queue as group)
- Private matches with invite codes
- Cross-region matchmaking with latency warnings

## References
- Phase 15.9 — Dedicated Server DSL
- `Sources/NumenRuntime/SessionRouting.swift` — Session management
