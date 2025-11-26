# NumenExampleGame

Minimal SwiftUI + RealityKit sample that shows how to configure `NumenEngine`, seed a controllable player, and drive the renderer with public facade APIs.

## Running
- macOS: `swift run NumenExampleGame` or open the package in Xcode and select the *NumenExampleGame* scheme.
- iPadOS: open the package in Xcode, pick an iPad simulator or device, and run the *NumenExampleGame* target.

The HUD lets you swap between single-player and multiplayer presets (host/client) using the fluent `NumenEngine.Configuration` builder. Movement buttons emit keyboard-style input events into the engine; the renderer mirrors authoritative snapshots using `NumenRKRenderer` with the default entity provider.

## What it demonstrates
- Bootstrapping `NumenEngine` with `.singlePlayer`, `.host`, or `.client` presets.
- Seeding the simulation world with a controllable entity via `updateWorldForTesting` so input immediately influences the scene.
- Attaching `NumenRKRenderer` to an `ARView`/`RealityView` to visualize snapshots.
- Dispatching simple movement + interaction commands through the public `enqueueInput` API.

## Multiplayer toggle
The host/client presets reuse the default desktop networking endpoints. The sample keeps transports disconnected by default so it runs offline; hook up your own transports (e.g., `InProcessNetworkTransport` pairs) inside `ExampleGameBootstrap` to experiment with live sync.
