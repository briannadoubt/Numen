# Phase 17 — Lag Compensation

## Goal
Implement server-side lag compensation so that hit detection feels fair for players with latency. When a player shoots, the server rewinds world state to where entities were when the player fired.

## Background
In an authoritative server model, the server validates all hits. But the server sees the world "ahead" of what the shooting player saw due to network latency. Without lag compensation, players must "lead" their shots, which feels unfair.

## Key Concepts

### Server-Side Rewind
The server maintains a history of recent world states (e.g., last 200ms). When processing a hit-scan or projectile, it rewinds to the timestamp when the player's input was generated, performs hit detection against that historical state, then applies results to current state.

### Input Timestamps
Clients attach timestamps to inputs indicating when they were generated. The server uses these to determine how far to rewind.

### Rewind Window
Maximum rewind time (e.g., 200ms). Prevents abuse from artificially delayed packets and bounds server memory usage.

### Tradeoffs
- High-latency players feel responsive (their shots land where they aimed)
- Low-latency players may get "shot around corners" (enemy rewound to visible position)
- Standard tradeoff in competitive games — usually acceptable

## Tasks

| # | Task | Description |
|---|------|-------------|
| 17.1 | World State History | Server stores N ticks of historical WorldState snapshots |
| 17.2 | Input Timestamps | Client attaches generation timestamp to InputFrame |
| 17.3 | Timestamp Validation | Server validates timestamps (reject too old/future) |
| 17.4 | State Rewind Query | API to query world state at a past tick |
| 17.5 | Hit Detection Rewind | Raycast/overlap queries against historical state |
| 17.6 | Rewind Configuration DSL | `.lagCompensation(maxRewindTicks:)` modifier |
| 17.7 | Lag Compensation Debug | Visualize rewind positions, show compensation applied |

## Dependencies
- Phase 14 — Multiplayer Playtesting (inputs flowing)
- Phase 16 — Interpolation (for context, not strictly required)

## Success Criteria
- Player with 100ms latency can hit targets at their visually displayed positions
- Rewind bounded to configured maximum
- Debug visualization shows rewound hit detection
- No exploitation via artificial latency

## Configuration Example
```swift
NumenScene { ... }
    .lagCompensation(maxRewindTicks: 12)  // 200ms at 60Hz
    .lagCompensation(enabled: false)       // Disable for non-competitive modes
```

## References
- [Valve: Lag Compensation](https://developer.valvesoftware.com/wiki/Lag_compensation)
- [Overwatch GDC: Netcode](https://www.youtube.com/watch?v=W3aieHjyNvw)
- `Sources/NumenSimulation/WorldState.swift` — World state structure
