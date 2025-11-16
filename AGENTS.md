# Repository Guidelines

## Project Structure & Module Organization
Numen is a single Swift package (`Package.swift`) whose engine layers live under `Sources/<ModuleName>`. Use `Sources/Numen` as the umbrella facade, while `Sources/NumenCore`, `Sources/NumenSimulation`, `Sources/NumenNetwork`, `Sources/NumenRuntime`, and `Sources/NumenRealityKit` each host a focused target. Cross-module docs and planning artifacts live in `project/` (see `project/ARCHITECTURE.md` and `project/ROADMAP.md`). Integration tests sit in `Tests/NumenIntegrationTests`, mirroring the facade API rather than individual modules.

## Build, Test, and Development Commands
Prefer the Makefile entry point: `make ACTION=<build|test|run> TARGET=<Module> PLATFORM=<mac|pad|phone|tv|vision|linux> VERSION=<OS>` with defaults `ACTION=build`, `TARGET=Numen`, `PLATFORM=mac`. Examples: `make ACTION=test` (all targets on macOS) or `make ACTION=run TARGET=NumenSimulation PLATFORM=pad VERSION=18.0`. For direct SPM workflows, use `swift build --target NumenRuntime` or `swift test --filter NumenIntegrationTests` from the repo root.

## Coding Style & Naming Conventions
Adopt Swift API Design Guidelines: 4-space indentation, braces on the same line, camelCase for members/functions, PascalCase for types, and lower_snake_case for files only when mirroring C structs. Central math/ID types belong in `NumenCore`; avoid duplicating helpers across modules. Prefer protocol-oriented design and keep platform-specific imports isolated to the RealityKit layer.

## Testing Guidelines
Add integration coverage in `Tests/NumenIntegrationTests` when touching the public facade, and place module-specific unit tests nearby once per-module test targets land. Name tests descriptively (`testAuthoritativeSnapshotAppliesDeltas`). Deterministic simulation code should include reproducible seed/control data to guarantee identical results on repeat runs. Use `make ACTION=test` for CI parity; ensure new APIs include at least one test that fails before the change.

## Commit & Pull Request Guidelines
Match the existing history’s imperative tense: concise summaries like `Add snapshot delta scaffolding`. Each commit should focus on one concern (module scaffolding, transport API, docs). PRs must describe motivation, list affected modules, link relevant roadmap items, and include screenshots or logs if behavior is user-visible. Reference tracking issues using `Fixes #NN` where applicable and call out any follow-up work needed for multiplayer, determinism, or rendering changes.

## Security & Configuration Notes
Keep Axis dependency versions pinned in `Package.swift`/`Package.resolved`. Never store secrets or provisioning profiles in the repo; use environment variables when adding network transports. When experimenting with new RealityKit or networking capabilities, gate unfinished features behind compile-time flags so that the deterministic simulation layer remains unaffected.
