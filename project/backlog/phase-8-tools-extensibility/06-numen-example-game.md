# Minimal Game Example (`NumenExampleGame`)

- **Phase:** Phase 8 — Tools, Extensibility & Developer Experience
- **Goal Reference:** Solidify the experience for developers building games on Numen
- **Status:** Not started
- **Owner:** TBD

## Objective
Ship a reference app (`NumenExampleGame`) that demonstrates configuring the engine, running simulation + networking, and rendering via RealityKit so developers can clone and customize it quickly.

## Acceptance Criteria
- Example target resides in `Examples/NumenExampleGame` (or similar) and depends only on the public `Numen` facade.
- Includes sample gameplay loop (player avatar, movement, simple interaction) exercising engine subsystems.
- README/tutorial walks through setup, running on macOS/iPadOS, and toggling single-player vs multiplayer.
- Automated smoke test ensures the example builds during CI.

## Implementation Notes
- Keep assets minimal; reuse prototype visuals from Phase 5.
- Use new config API to highlight engine ergonomics.

## References
- project/ROADMAP.md#phase-8-—-tools-extensibility--developer-experience (Completion criteria)
- README.md (Goals & Next Steps)
