# Phase 16 — Interpolation & Visual Polish

## Goal
Implement client-side interpolation and visual smoothing to make remote player movement appear fluid, even with network latency and snapshot intervals.

## Background
Currently, clients receive authoritative snapshots from the server at the tick rate (e.g., 60Hz). Without interpolation, remote entities "teleport" between snapshot positions. This phase adds interpolation to smooth movement and visual polish for misprediction corrections.

## Key Concepts

### Snapshot Buffer
Clients buffer 2-3 snapshots and render "in the past" to always have a target to interpolate toward. This introduces intentional display latency (e.g., 50-100ms) but enables smooth visuals.

### Interpolation vs Extrapolation
- **Interpolation**: Blend between two known snapshots (safe, smooth)
- **Extrapolation**: Predict beyond the latest snapshot when packets are late (risky, can cause pops)

### Correction Smoothing
When client prediction is wrong, the server correction can cause visual "pops". Phase 15.6 added `.correctionSmoothing(ticks:)` DSL — this phase implements the runtime behavior.

## Tasks

| # | Task | Description |
|---|------|-------------|
| 16.1 | Snapshot Buffer | Client-side buffer holding N recent snapshots for interpolation |
| 16.2 | Entity Interpolation | Lerp position/rotation between buffered snapshots |
| 16.3 | Render Time Calculation | Compute render time offset based on buffer depth |
| 16.4 | Extrapolation Fallback | Continue entity motion when snapshots are late |
| 16.5 | Correction Smoothing Runtime | Implement visual smoothing for misprediction corrections |
| 16.6 | Interpolation Debug Visualization | Debug overlay showing buffer state, render delay |

## Dependencies
- Phase 14 — Multiplayer Playtesting (snapshots flowing)
- Phase 15.6 — Prediction Configuration DSL (correction smoothing config)

## Success Criteria
- Remote players move smoothly at all reasonable latencies (<200ms)
- Local player prediction corrections don't cause visible pops
- Debug visualization helps diagnose interpolation issues
- No gameplay impact (interpolation is purely visual)

## References
- [Valve Source Engine Networking](https://developer.valvesoftware.com/wiki/Source_Multiplayer_Networking)
- [Gabriel Gambetta: Fast-Paced Multiplayer](https://www.gabrielgambetta.com/client-server-game-architecture.html)
- `Sources/NumenRuntime/Rendering/` — Renderer frame emission
