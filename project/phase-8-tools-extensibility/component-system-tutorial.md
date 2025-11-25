# Component System Quickstart

This tutorial shows how a game team can add a custom simulation component without editing engine source. The example builds a simple `HealthComponent` and flows it through snapshots, deltas, networking, and runtime by relying on the new `SimulationComponent` APIs inside `NumenSimulation`.

## 1) Define a component

```swift
import NumenSimulation

struct HealthComponent: SimulationComponent {
    static let identifier = ComponentIdentifier(rawValue: "game.health")
    var current: Int
    var max: Int

    mutating func willInsert(into entity: EntityID, world: inout WorldState) {
        current = min(current, max) // clamp before serialization
    }

    func didRemove(from entity: EntityID, world: inout WorldState) {
        // optional cleanup logic (e.g., release buffs, drop loot)
    }
}
```

Components must be `Codable`, `Sendable`, and `Equatable`, and should use a stable identifier (reverse-DNS works well).

## 2) Register and attach it to an entity

Registration is automatic the first time you upsert the component:

```swift
var world = WorldState()
let player = EntityID(rawValue: 1)
world.upsert(entity: WorldState.Entity(id: player))

world.upsertComponent(HealthComponent(current: 80, max: 100), for: player)
```

`upsertComponent` encodes the struct into a `WorldSnapshot.ComponentState` so snapshot/delta generation, networking, and runtime replay all carry the payload without extra glue code.

## 3) Read or mutate the component later

```swift
if var health: HealthComponent = world.component(of: HealthComponent.self, for: player) {
    health.current -= 10
    world.upsertComponent(health, for: player)
}
```

## 4) Cleanup on removal

When a component is explicitly removed or when its entity is deleted, the optional `didRemove` hook fires:

```swift
world.removeComponent(of: HealthComponent.self, for: player)
// or
world.removeEntity(withID: player)
```

## 5) Snapshot/delta automatically include custom components

No extra wiring is required. `world.makeSnapshot()` and `world.delta(since:)` carry the encoded component bytes, and `WorldState.hydrate(from:)` or `WorldSnapshot.apply(_:)` preserve them for deterministic playback. Use `component(of:for:)` after hydration to obtain the typed struct again.

## Tips

- Keep payloads compact; prefer small numeric fields over large blobs.
- Use namespaced identifiers per game feature (`game.inventory.slot`, `game.powerup.shield`).
- If a component owns external resources, release them in `didRemove` so entity deletions stay tidy.
- Hydrating from an external snapshot? Register component types on the world’s `componentRegistry` before loading so removal hooks stay active.
