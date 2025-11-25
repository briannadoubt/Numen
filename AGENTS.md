# Repository Guidelines

## Project Structure & Module Organization
Numen is a single Swift package (`Package.swift`) whose engine layers live under `Sources/<ModuleName>`. Use `Sources/Numen` as the umbrella facade, while `Sources/NumenCore`, `Sources/NumenSimulation`, `Sources/NumenNetwork`, `Sources/NumenRuntime`, and `Sources/NumenRealityKit` each host a focused target. The architecture flows strictly `Axis` → `NumenCore` → `NumenSimulation` → `NumenNetwork` → `NumenRuntime` → `NumenRealityKit` → `Numen` facade, so keep dependencies pointing “downhill.” Cross-module docs and planning artifacts live in `project/` (see `project/ARCHITECTURE.md` and `project/ROADMAP.md`). Integration tests sit in `Tests/NumenIntegrationTests`, mirroring the facade API rather than individual modules.

## Review instructions
Always check the name of the branch and find the corresponding task file and make sure that all the acceptance criteria is completed.

## Task Execution Workflow
- Backlog sequencing is numeric: always work on the card whose filename in `project/**/backlog/` has the lowest leading numeral. If that card is already in `in-progress/`, finish it (move to `done/`) before selecting the next numeral. See `project/phase-1-core-shared-layer/README.md` for per-phase reminders.
- When given a backlog file path as the first message of a conversation, resolve it relative to the repo root, ensure it still lives under `project/**/backlog/`, and abort if it moved elsewhere.
    - Create a branch named `implement/<kebab-slug>` (kebab slug = filename without extension, lowercased, non-alphanumeric collapsed to `-`).
    - Run the standard lane progression for that card:
      1. `git checkout main && git pull --ff-only origin main`.
      2. `git checkout -b implement/<slug>`.
      3. `git mv` the card to the sibling `in-progress/` directory and change its Status to “In Progress.” Capture checklist notes locally so acceptance criteria stay visible.
      4. Implement the requirements in the appropriate module(s), respecting the downhill dependency flow called out above. Check off the working notes as the work is completed.
      5. Add/adjust Swift Testing test suites (unit + `Tests/NumenIntegrationTests` when behavior crosses module boundaries).
      6. Build frequently via `make ACTION=build TARGET=Numen`.
      7. Stage all related files (code, docs, backlog card) and commit `Implement <slug>`.
      8. Run `make ACTION=test` (or backlog-specified tests) and fix failures, amending the prior commit if necessary.
      9. Stop here and ask the user to review the work before moving anything to done.
      10. Move the backlog file to `done/`, update its Status to “Done/Complete,” check off the working notes, and commit `Complete <slug>`.
    - Always `git status` before finishing to confirm no extra files are touched. Pushing/PRs happen outside the automation.

## Build, Test, and Development Commands
Prefer the Makefile entry point: `make ACTION=<build|test|run> TARGET=<Module> PLATFORM=<mac|pad|phone|tv|vision|linux> VERSION=<OS>` with defaults `ACTION=build`, `TARGET=Numen`, `PLATFORM=mac`. Examples: `make ACTION=test` (all targets on macOS) or `make ACTION=run TARGET=NumenSimulation PLATFORM=pad VERSION=18.0`. For direct SPM workflows, use `swift build --target NumenRuntime` or `swift test --filter NumenIntegrationTests` from the repo root.

## Tooling guidelines
Try to always use the tooling available to you to read and edit files. Try not to use CLI commands like `apply_patch`, `grep`, etc. For git operations you can use the `gh` CLI tool as needed.

## Coding Style & Naming Conventions
Adopt Swift API Design Guidelines: 4-space indentation, braces on the same line, camelCase for members/functions, PascalCase for types, and lower_snake_case for files only when mirroring C structs. Central math/ID types belong in `NumenCore`; avoid duplicating helpers across modules. Prefer protocol-oriented design and keep platform-specific imports isolated to the RealityKit layer. Default to Swift Concurrency (`async`/`await`, actors, `Task`) rather than manual locking; only reach for `NSLock`/`DispatchQueue` when bridging with legacy APIs. For state propagation, use Apple’s Observation framework (`@Observable`, `@Bindable`) or the open-source Observable library instead of `ObservableObject` + custom Combine publishers.

## SwiftUI and RealityKit Architecture Decisions
- SwiftUI is the primary UI toolkit for diagnostics, tooling, and sample apps. UIKit/AppKit wrappers should stay as thin hosting layers.
- Prefer the Observation-based `Observable` types for UI state over `ObservableObject` + Combine. Keep Combine around solely for bridging with existing libraries as required.
- RealityKit is the canonical renderer. Keep simulations strictly headless; feed snapshots/deltas into RealityKit via runtime callbacks so future renderers can plug in without refactors.
- Use structured concurrency to coordinate runtime loops, networking, and renderer updates. Where concurrency primitives are unavoidable, encapsulate them behind actors/helpers and document why.

## Testing Guidelines
- Use the Swift Testing package (`import Testing`) for new tests. Do **not** add XCTest-based suites; migrate any legacy XCTest files to Swift Testing helpers as modules mature.
- Add integration coverage in `Tests/NumenIntegrationTests` whenever public facade behavior changes. Module-specific tests live under `Tests/<Module>Tests` and should exercise deterministic code paths with reproducible seeds/control data.
- Name tests descriptively (e.g., `@Test func authoritativeSnapshotAppliesDeltas()`) and keep them deterministic across Apple + Linux targets.
- Run `make ACTION=test` (or `swift test`) to mirror CI, and ensure every new API is covered by at least one test that fails before the implementation lands.

## Commit & Pull Request Guidelines
Match the existing history’s imperative tense: concise summaries like `Add snapshot delta scaffolding`. Each commit should focus on one concern (module scaffolding, transport API, docs). PRs must describe motivation, list affected modules, link relevant roadmap items, and include screenshots or logs if behavior is user-visible. Reference tracking issues using `Fixes #NN` where applicable and call out any follow-up work needed for multiplayer, determinism, or rendering changes.

## Security & Configuration Notes
Keep Axis dependency versions pinned in `Package.swift`/`Package.resolved`. Never store secrets or provisioning profiles in the repo; use environment variables when adding network transports. When experimenting with new RealityKit or networking capabilities, gate unfinished features behind compile-time flags so that the deterministic simulation layer remains unaffected.

## Review Instructions
When reviewing content, bugs, defects, and instability issues are the most important. Also check whether or not the new code is tested effectively.
