import Foundation
import NumenCore

/// Deterministic helpers that translate validated `PlayerCommand` payloads into
/// authoritative `WorldState` mutations. The routines keep all math
/// configuration-driven so runtime profiles can tune feel without touching game
/// logic, mirroring the roadmap notes in project/phase-2-deterministic-simulation.
public enum InputApplication {
    /// Tunable knobs that influence how strongly commands accelerate entities,
    /// how quickly they slow down, and how sensitive look input feels.
    @frozen
    public struct Parameters: Sendable, Hashable {
        public var movementAcceleration: Float
        public var maxSpeed: Float
        public var velocityDamping: Float
        public var lookSensitivity: Float

        public init(
            movementAcceleration: Float = 42,
            maxSpeed: Float = 12,
            velocityDamping: Float = 0.2,
            lookSensitivity: Float = 0.015
        ) {
            self.movementAcceleration = max(0, movementAcceleration)
            self.maxSpeed = max(0, maxSpeed)
            self.velocityDamping = SimMath.clamp(velocityDamping, min: 0, max: 1)
            self.lookSensitivity = max(0, lookSensitivity)
        }

        public static let standard = Parameters()
    }

    /// Applies a single player command to the in-memory world representation.
    /// The helper is intentionally pure (aside from mutating the world) so
    /// deterministic replays can call it repeatedly with the same inputs and
    /// expect byte-identical states.
    public static func apply(
        _ command: PlayerCommand,
        to world: inout WorldState,
        parameters override: Parameters? = nil
    ) {
        let resolvedParameters = override ?? world.parameters.input
        let deltaSeconds = Float(world.parameters.fixedTimeStep.seconds)
        guard deltaSeconds > 0 else { return }
        apply(
            command,
            to: &world,
            parameters: resolvedParameters,
            parameterOverride: override,
            deltaSeconds: deltaSeconds
        )
    }

    /// Applies a batch of commands, sorting them deterministically so log order
    /// no longer affects the simulation. Only commands scheduled up through the
    /// current world tick are consumed, keeping future/predicted input queued
    /// until the simulation advances.
    public static func apply<Commands: Sequence>(
        _ commands: Commands,
        to world: inout WorldState,
        parameters override: Parameters? = nil
    ) where Commands.Element == PlayerCommand {
        var filtered: [PlayerCommand] = []
        filtered.reserveCapacity(8)
        let currentTick = world.tick
        for command in commands {
            guard command.usesCurrentSchema else { continue }
            guard command.tick <= currentTick else { continue }
            filtered.append(command)
        }

        guard !filtered.isEmpty else { return }
        filtered.sort { orderingKey(for: $0) < orderingKey(for: $1) }

        let resolvedParameters = override ?? world.parameters.input
        let deltaSeconds = Float(world.parameters.fixedTimeStep.seconds)
        guard deltaSeconds > 0 else { return }

        for command in filtered {
            apply(
                command,
                to: &world,
                parameters: resolvedParameters,
                parameterOverride: override,
                deltaSeconds: deltaSeconds
            )
        }
    }
}

// MARK: - Private Helpers

private extension InputApplication {
    static func apply(
        _ command: PlayerCommand,
        to world: inout WorldState,
        parameters: Parameters,
        parameterOverride: Parameters?,
        deltaSeconds: Float
    ) {
        guard command.usesCurrentSchema else { return }
        guard command.tick <= world.tick else { return }
        guard let entityID = entityID(for: command.playerID, in: world) else { return }

        world.modifyEntity(withID: entityID) { entity in
            var state = entity.entityState
            guard state.controllingPlayer == command.playerID else { return }
            apply(
                command: command,
                to: &state,
                parameters: parameters,
                parameterOverride: parameterOverride,
                deltaSeconds: deltaSeconds
            )
            entity.entityState = state
        }
    }

    static func entityID(for playerID: PlayerID, in world: WorldState) -> EntityID? {
        for entity in world.orderedEntities {
            if entity.entityState.controllingPlayer == playerID {
                return entity.id
            }
        }
        return nil
    }

    static func apply(
        command: PlayerCommand,
        to state: inout EntityState,
        parameters: Parameters,
        parameterOverride: Parameters?,
        deltaSeconds: Float
    ) {
        var transform = state.transform
        var kinematics = state.kinematics

        let directionalAcceleration = planarDirection(for: command, rotation: transform.rotation)
            .clampedMagnitude(maxLength: 1)
            .multiplied(by: parameters.movementAcceleration)

        kinematics.linearAcceleration = directionalAcceleration
        kinematics.damping = SimMath.clamp(parameters.velocityDamping, min: 0, max: 1)
        kinematics.maxSpeedOverride = parameterOverride?.maxSpeed

        if parameters.lookSensitivity > 0 && !command.look.isZero {
            let yawDelta = command.look.x * parameters.lookSensitivity
            transform.rotation = transform.rotation.adding(SimAngle(radians: yawDelta))
        }

        state.transform = transform
        state.kinematics = kinematics
    }

    static func planarDirection(for command: PlayerCommand, rotation: SimAngle) -> SimVec3 {
        guard !command.movement.isZero else { return .zero }
        let normalized = command.movement.clampedMagnitude()
        let planar = SimVec3(x: normalized.x, y: 0, z: normalized.y)
        return rotation.applying(to: planar)
    }

    private static func orderingKey(for command: PlayerCommand) -> CommandOrderingKey {
        CommandOrderingKey(
            tick: command.tick.rawValue,
            issuedAt: command.issuedAt.rawValue,
            playerID: command.playerID.rawValue,
            fingerprint: fingerprint(for: command)
        )
    }

    static func fingerprint(for command: PlayerCommand) -> UInt64 {
        var hash: UInt64 = 0xcbf29ce484222325
        hash = fnvHash(hash, UInt64(command.schemaVersion))
        hash = fnvHash(hash, UInt64(command.actions.rawValue))
        hash = fnvHash(hash, UInt64(command.movement.x.bitPattern))
        hash = fnvHash(hash, UInt64(command.movement.y.bitPattern))
        hash = fnvHash(hash, UInt64(command.look.x.bitPattern))
        hash = fnvHash(hash, UInt64(command.look.y.bitPattern))
        hash = fnvHash(hash, command.metadata.rawValue.bitPattern)
        hash = fnvHash(hash, command.metadata.originalTimestamp.bitPattern)
        hash = fnvHash(hash, stringFingerprint(command.metadata.sourceDevice))
        hash = fnvHash(hash, stringFingerprint(command.metadata.sourceElement))
        if let uuid = command.metadata.playerUUID {
            hash = fnvHash(hash, stringFingerprint(uuid.uuidString))
        }
        return hash
    }

    static func fnvHash(_ seed: UInt64, _ value: UInt64) -> UInt64 {
        let prime: UInt64 = 0x100000001b3
        return (seed ^ value) &* prime
    }

    static func stringFingerprint(_ string: String) -> UInt64 {
        var hash: UInt64 = 0xcbf29ce484222325
        for scalar in string.unicodeScalars {
            hash = fnvHash(hash, UInt64(scalar.value))
        }
        return hash
    }

    private struct CommandOrderingKey: Comparable {
        let tick: UInt64
        let issuedAt: UInt64
        let playerID: UInt32
        let fingerprint: UInt64

        static func < (lhs: CommandOrderingKey, rhs: CommandOrderingKey) -> Bool {
            if lhs.tick != rhs.tick { return lhs.tick < rhs.tick }
            if lhs.issuedAt != rhs.issuedAt { return lhs.issuedAt < rhs.issuedAt }
            if lhs.playerID != rhs.playerID { return lhs.playerID < rhs.playerID }
            return lhs.fingerprint < rhs.fingerprint
        }
    }
}
