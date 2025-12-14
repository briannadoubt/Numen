import Foundation
import NumenCore

/// Protocol describing a pluggable, per-entity simulation component.
///
/// Components are lightweight value types that can be registered at runtime
/// and attached to entities without editing the engine’s built-in schemas.
/// They must be `Codable` so they can flow through snapshot/delta pipelines
/// and remain deterministic across platforms.
public protocol SimulationComponent: Codable, Sendable, Equatable {
    /// Stable identifier used when storing the component inside snapshot
    /// payloads. Prefer reverse-DNS style strings for easy namespacing.
    static var identifier: ComponentIdentifier { get }

    /// Hook invoked before a component is inserted or replaced on an entity.
    /// Implementors can clamp values or initialize derived state.
    mutating func willInsert(into entity: EntityID, world: inout WorldState)

    /// Hook invoked when the component is removed, either explicitly or as
    /// part of an entity being deleted. Use this for cleanup logic.
    func didRemove(from entity: EntityID, world: inout WorldState)
}

public extension SimulationComponent {
    mutating func willInsert(into entity: EntityID, world: inout WorldState) {}
    func didRemove(from entity: EntityID, world: inout WorldState) {}
}

/// Registry that keeps track of component types so lifecycle hooks can be
/// triggered when entities are removed or components are decoded from
/// snapshots. Shared reference type so registrations survive world hydration
/// and copies.
public final class ComponentRegistry: @unchecked Sendable, Equatable {
    public static let shared = ComponentRegistry()

    private var registrations: [ComponentIdentifier: AnyComponentRegistration] = [:]

    public init() {}

    public static func == (lhs: ComponentRegistry, rhs: ComponentRegistry) -> Bool {
        lhs === rhs
    }

    /// Registers a component type so lifecycle callbacks can be invoked during
    /// removal and helpers can decode payloads back into concrete structs.
    public func register<C: SimulationComponent>(_ type: C.Type) {
        registrations[C.identifier] = AnyComponentRegistration(C.self)
    }

    /// Decodes a component from a snapshot component state when its type has
    /// been registered.
    public func decode<C: SimulationComponent>(
        _ state: WorldSnapshot.ComponentState,
        decoder: JSONDecoder = NumenCodec.JSON.decoder()
    ) -> C? {
        guard state.identifier == C.identifier else { return nil }
        return try? decoder.decode(C.self, from: Data(state.payload.bytes))
    }

    /// Invokes `didRemove` on any registered components contained in the
    /// supplied entity state. Unknown components are ignored.
    public func notifyRemoval(
        of components: [WorldSnapshot.ComponentState],
        entity: EntityID,
        world: inout WorldState,
        decoder: JSONDecoder = NumenCodec.JSON.decoder()
    ) {
        for component in components {
            guard let registration = registrations[component.identifier] else { continue }
            registration.notifyRemoval(component.payload, entity, &world, decoder)
        }
    }
}

private struct AnyComponentRegistration {
    let notifyRemoval: (WorldSnapshot.ComponentPayload, EntityID, inout WorldState, JSONDecoder) -> Void

    init<C: SimulationComponent>(_ type: C.Type) {
        notifyRemoval = { payload, entity, world, decoder in
            do {
                let decoded = try decoder.decode(C.self, from: Data(payload.bytes))
                decoded.didRemove(from: entity, world: &world)
            } catch {
                // Component cleanup is skipped on decode failure.
                // This shouldn't happen with valid data but log in debug.
                #if DEBUG
                print("Warning: Failed to decode \(C.self) for removal notification: \(error)")
                #endif
            }
        }
    }
}

// MARK: - WorldState helpers

public extension WorldState {
    /// Upserts a registered simulation component on the specified entity. The
    /// component is encoded into `WorldSnapshot.ComponentState` so it flows
    /// through snapshot/delta, networking, and runtime unchanged.
    mutating func upsertComponent<C: SimulationComponent>(
        _ component: C,
        for entityID: EntityID,
        encoder: JSONEncoder = NumenCodec.JSON.encoder(prettyPrinted: false)
    ) {
        var mutableComponent = component
        mutableComponent.willInsert(into: entityID, world: &self)

        let payload: WorldSnapshot.ComponentPayload
        do {
            payload = WorldSnapshot.ComponentPayload(bytes: Array(try encoder.encode(mutableComponent)))
        } catch {
            preconditionFailure("Failed to encode component \(C.identifier.rawValue): \(error)")
        }

        modifyEntity(withID: entityID) { entity in
            entity.upsertComponent(.init(identifier: C.identifier, payload: payload))
        }

        componentRegistry.register(C.self)
    }

    /// Returns a decoded component for the given entity when present and
    /// registered. Unknown components return `nil` rather than trapping.
    func component<C: SimulationComponent>(
        of type: C.Type,
        for entityID: EntityID,
        decoder: JSONDecoder = NumenCodec.JSON.decoder()
    ) -> C? {
        guard let entity = entity(withID: entityID) else { return nil }
        guard let state = entity.component(with: C.identifier) else { return nil }
        return componentRegistry.decode(state, decoder: decoder)
    }

    /// Removes the component of the specified type from an entity, invoking the
    /// registered cleanup hook when available. Returns `true` when a component
    /// was removed.
    @discardableResult
    mutating func removeComponent<C: SimulationComponent>(
        of type: C.Type,
        for entityID: EntityID,
        decoder: JSONDecoder = NumenCodec.JSON.decoder()
    ) -> Bool {
        guard let current = entity(withID: entityID),
              let componentState = current.component(with: C.identifier) else { return false }

        if let decoded: C = componentRegistry.decode(componentState, decoder: decoder) {
            decoded.didRemove(from: entityID, world: &self)
        }

        _ = modifyEntity(withID: entityID) { entity in
            _ = entity.removeComponent(with: C.identifier)
        }
        return true
    }
}
