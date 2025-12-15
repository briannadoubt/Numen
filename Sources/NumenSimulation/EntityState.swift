import Foundation
import NumenCore

/// Authoritative representation of a single entity tracked by the deterministic simulation.
///
/// The schema intentionally stores spatial data, motion, gameplay attributes, and flag metadata in
/// value types so snapshots/deltas can diff the state without indirection. Each bucket maps to a
/// dedicated `WorldSnapshot.ComponentState` identifier (see `ComponentIdentifierNamespace`). When
/// adding new components, define another identifier, update `makeSnapshotComponents()` to emit the
/// encoded payload, and mirror the decode branch inside `init(id:components:decoder:)` to keep
/// serialization deterministic.
@frozen
public struct EntityState: Sendable, Codable, Equatable {
    public var id: EntityID
    public var transform: SimTransform
    public var kinematics: Kinematics
    public var attributes: Attributes
    public var flags: GameplayFlags
    public var controllingPlayer: PlayerID?
    public var collision: Collision?
    public var characterController: CharacterController?
    public var rigidBody: RigidBody?

    /// Full 3D orientation for entities with rotational dynamics.
    /// When present, overrides transform.rotation for physics.
    /// When nil, transform.rotation (yaw only) is used.
    public var orientation: SimQuaternion?

    public init(
        id: EntityID,
        transform: SimTransform = .identity,
        kinematics: Kinematics = .stationary,
        attributes: Attributes = .init(),
        flags: GameplayFlags = [],
        controllingPlayer: PlayerID? = nil,
        collision: Collision? = nil,
        characterController: CharacterController? = nil,
        rigidBody: RigidBody? = nil,
        orientation: SimQuaternion? = nil
    ) {
        self.id = id
        self.transform = transform
        self.kinematics = kinematics
        self.attributes = attributes
        self.flags = flags
        self.controllingPlayer = controllingPlayer
        self.collision = collision
        self.characterController = characterController
        self.rigidBody = rigidBody
        self.orientation = orientation
    }
}

public extension EntityState {
    /// Captures linear/angular velocity plus deterministic damping fields so motion can be replayed
    /// without floating-point drift.
    @frozen
    struct Kinematics: Sendable, Codable, Equatable {
        public var linearVelocity: SimVec3
        public var linearAcceleration: SimVec3
        public var angularVelocity: SimAngle
        /// Optional per-entity override for the world's maximum speed. When `nil`,
        /// the movement system falls back to the global profile stored in
        /// `WorldState.Parameters.Input`.
        public var maxSpeedOverride: Float?
        public var damping: Float

        // MARK: - Ground State

        /// True when the entity is resting on a surface (contact normal.y > ground threshold).
        public var isGrounded: Bool
        /// The normal of the surface the entity is standing on, if grounded.
        public var groundNormal: SimVec3?
        /// The entity ID of the surface we're standing on (for moving platform support).
        public var groundEntityID: EntityID?

        public init(
            linearVelocity: SimVec3 = .zero,
            linearAcceleration: SimVec3 = .zero,
            angularVelocity: SimAngle = .zero,
            maxSpeedOverride: Float? = nil,
            damping: Float = 0,
            isGrounded: Bool = false,
            groundNormal: SimVec3? = nil,
            groundEntityID: EntityID? = nil
        ) {
            self.linearVelocity = linearVelocity
            self.linearAcceleration = linearAcceleration
            self.angularVelocity = angularVelocity
            self.maxSpeedOverride = maxSpeedOverride
            self.damping = damping
            self.isGrounded = isGrounded
            self.groundNormal = groundNormal
            self.groundEntityID = groundEntityID
        }

        public static let stationary = Kinematics()

        public func interpolated(to other: Kinematics, t: Float) -> Kinematics {
            let clamped = SimMath.clamp01(t)
            let interpolatedMaxSpeedOverride: Float?
            // Preserve entity-specific clamp overrides during interpolation so snapshot blending
            // never reverts to the global default unless the target intentionally clears it.
            switch (maxSpeedOverride, other.maxSpeedOverride) {
            case let (.some(lhs), .some(rhs)):
                interpolatedMaxSpeedOverride = lhs + (rhs - lhs) * clamped
            case let (.some(lhs), .none):
                interpolatedMaxSpeedOverride = clamped < 1 ? lhs : nil
            case let (.none, .some(rhs)):
                interpolatedMaxSpeedOverride = clamped > 0 ? rhs : nil
            case (.none, .none):
                interpolatedMaxSpeedOverride = nil
            }
            // Ground normal interpolation: lerp if both have normals, otherwise snap at t=0.5
            let interpolatedGroundNormal: SimVec3?
            switch (groundNormal, other.groundNormal) {
            case let (.some(lhs), .some(rhs)):
                interpolatedGroundNormal = lhs.lerp(to: rhs, t: clamped)
            case let (.some(lhs), .none):
                interpolatedGroundNormal = clamped < 0.5 ? lhs : nil
            case let (.none, .some(rhs)):
                interpolatedGroundNormal = clamped >= 0.5 ? rhs : nil
            case (.none, .none):
                interpolatedGroundNormal = nil
            }

            return Kinematics(
                linearVelocity: linearVelocity.lerp(to: other.linearVelocity, t: clamped),
                linearAcceleration: linearAcceleration.lerp(to: other.linearAcceleration, t: clamped),
                angularVelocity: angularVelocity.lerp(to: other.angularVelocity, t: clamped),
                maxSpeedOverride: interpolatedMaxSpeedOverride,
                damping: damping + (other.damping - damping) * clamped,
                isGrounded: clamped < 0.5 ? isGrounded : other.isGrounded,
                groundNormal: interpolatedGroundNormal,
                groundEntityID: clamped < 0.5 ? groundEntityID : other.groundEntityID
            )
        }
    }
}

public extension EntityState {
    /// Keyed attribute store that preserves deterministic ordering for serialization.
    @frozen
    struct Attributes: Sendable, Codable, Equatable, Sequence {
        public typealias Element = Entry
        @frozen
        public struct Entry: Sendable, Codable, Equatable {
            public var key: AttributeKey
            public var value: AttributeValue

            public init(key: AttributeKey, value: AttributeValue) {
                self.key = key
                self.value = value
            }
        }

        @usableFromInline
        var entries: [Entry]

        public init(entries: [Entry] = []) {
            self.entries = []
            entries.forEach { upsertValue($0.value, for: $0.key) }
        }

        public var isEmpty: Bool { entries.isEmpty }
        public var orderedEntries: [Entry] { entries }

        public func value(for key: AttributeKey) -> AttributeValue? {
            guard let index = index(for: key) else { return nil }
            return entries[index].value
        }

        public mutating func upsertValue(_ value: AttributeValue, for key: AttributeKey) {
            var clamped = value
            clamped.clamp()
            if let index = index(for: key) {
                entries[index].value = clamped
            } else {
                let insertionIndex = insertionIndex(for: key)
                entries.insert(Entry(key: key, value: clamped), at: insertionIndex)
            }
        }

        @discardableResult
        public mutating func removeValue(for key: AttributeKey) -> AttributeValue? {
            guard let index = index(for: key) else { return nil }
            let removed = entries.remove(at: index)
            return removed.value
        }

        public mutating func modifyValue(for key: AttributeKey, _ body: (inout AttributeValue) -> Void) {
            guard let index = index(for: key) else { return }
            var value = entries[index].value
            body(&value)
            value.clamp()
            entries[index].value = value
        }

        public func makeIterator() -> IndexingIterator<[Entry]> {
            entries.makeIterator()
        }

        public func interpolated(to other: Attributes, t: Float) -> Attributes {
            if entries.isEmpty && other.entries.isEmpty { return .init() }
            let clamped = SimMath.clamp01(t)
            if clamped == 0 { return self }
            if clamped == 1 { return other }

            // Merge-scan both sorted arrays in O(n + m) instead of O(n * m) contains checks
            var merged = Attributes()
            merged.entries.reserveCapacity(entries.count + other.entries.count)

            var i = 0
            var j = 0
            while i < entries.count || j < other.entries.count {
                let key: AttributeKey
                let lhs: AttributeValue
                let rhs: AttributeValue

                if i >= entries.count {
                    // Only other has remaining entries
                    key = other.entries[j].key
                    lhs = .zero
                    rhs = other.entries[j].value
                    j += 1
                } else if j >= other.entries.count {
                    // Only self has remaining entries
                    key = entries[i].key
                    lhs = entries[i].value
                    rhs = .zero
                    i += 1
                } else {
                    let selfKey = entries[i].key
                    let otherKey = other.entries[j].key
                    if selfKey.rawValue < otherKey.rawValue {
                        key = selfKey
                        lhs = entries[i].value
                        rhs = .zero
                        i += 1
                    } else if selfKey.rawValue > otherKey.rawValue {
                        key = otherKey
                        lhs = .zero
                        rhs = other.entries[j].value
                        j += 1
                    } else {
                        // Keys match
                        key = selfKey
                        lhs = entries[i].value
                        rhs = other.entries[j].value
                        i += 1
                        j += 1
                    }
                }

                let interpolated = AttributeValue(
                    current: lhs.current + (rhs.current - lhs.current) * clamped,
                    minimum: Swift.min(lhs.minimum, rhs.minimum),
                    maximum: Swift.max(lhs.maximum, rhs.maximum),
                    regenPerSecond: lhs.regenPerSecond + (rhs.regenPerSecond - lhs.regenPerSecond) * clamped
                )
                // Direct append since we're already in sorted order
                merged.entries.append(Entry(key: key, value: interpolated))
            }
            return merged
        }

        /// Binary search for exact match. Returns nil if not found.
        /// O(log n) instead of O(n) linear scan.
        private func index(for key: AttributeKey) -> Int? {
            let target = key.rawValue
            var low = 0
            var high = entries.count
            while low < high {
                let mid = (low + high) / 2
                let midRaw = entries[mid].key.rawValue
                if midRaw < target {
                    low = mid + 1
                } else if midRaw > target {
                    high = mid
                } else {
                    return mid
                }
            }
            return nil
        }

        /// Binary search for insertion point.
        private func insertionIndex(for key: AttributeKey) -> Int {
            var lowerBound = 0
            var upperBound = entries.count
            while lowerBound < upperBound {
                let mid = (lowerBound + upperBound) / 2
                if entries[mid].key.rawValue < key.rawValue {
                    lowerBound = mid + 1
                } else {
                    upperBound = mid
                }
            }
            return lowerBound
        }
    }
}

public extension EntityState {
    /// Stable stringly-typed key describing a specific attribute.
    @frozen
    struct AttributeKey: Sendable, Hashable, Codable, ExpressibleByStringLiteral {
        public typealias StringLiteralType = String

        public let rawValue: String

        public init(rawValue: String) {
            self.rawValue = rawValue
        }

        public init(stringLiteral value: StringLiteralType) {
            self.init(rawValue: value)
        }
    }

    /// Attribute payload storing clamped scalar data plus optional regeneration metadata.
    @frozen
    struct AttributeValue: Sendable, Codable, Equatable {
        public var current: Float
        public var minimum: Float
        public var maximum: Float
        public var regenPerSecond: Float

        public init(current: Float, minimum: Float = 0, maximum: Float = 1, regenPerSecond: Float = 0) {
            precondition(minimum <= maximum, "AttributeValue requires minimum <= maximum")
            self.current = SimMath.clamp(current, min: minimum, max: maximum)
            self.minimum = minimum
            self.maximum = maximum
            self.regenPerSecond = regenPerSecond
        }

        public mutating func clamp() {
            current = SimMath.clamp(current, min: minimum, max: maximum)
        }

        public static let zero = AttributeValue(current: 0)
    }
}

public extension EntityState {
    /// Gameplay-specific bitset flags that influence runtime or renderer behavior.
    @frozen
    struct GameplayFlags: OptionSet, Sendable, Codable {
        public let rawValue: UInt32

        public init(rawValue: UInt32) {
            self.rawValue = rawValue
        }

        public static let isPlayerControlled = GameplayFlags(rawValue: 1 << 0)
        public static let isAuthoritative = GameplayFlags(rawValue: 1 << 1)
        public static let isVisible = GameplayFlags(rawValue: 1 << 2)
        public static let isDynamic = GameplayFlags(rawValue: 1 << 3)
        public static let isInvulnerable = GameplayFlags(rawValue: 1 << 4)

        public init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            self.init(rawValue: try container.decode(UInt32.self))
        }

        public func encode(to encoder: Encoder) throws {
            var container = encoder.singleValueContainer()
            try container.encode(rawValue)
        }
    }
}

public extension EntityState {
    /// Describes a simple axis-aligned collision shape relative to the entity's origin. The offset
    /// allows caller code to keep transforms centered however they prefer while still providing
    /// stable bounds for physics queries.
    @frozen
    struct Collision: Sendable, Codable, Equatable {
        public var offset: SimVec3
        public var halfExtents: SimVec3
        /// When true, this collider detects overlaps but doesn't physically block other entities.
        public var isTrigger: Bool

        public init(
            offset: SimVec3 = .zero,
            halfExtents: SimVec3 = SimVec3(x: 0.5, y: 0.5, z: 0.5),
            isTrigger: Bool = false
        ) {
            self.offset = offset
            self.halfExtents = Collision.clampedHalfExtents(halfExtents)
            self.isTrigger = isTrigger
        }

        public mutating func setHalfExtents(_ next: SimVec3) {
            halfExtents = Collision.clampedHalfExtents(next)
        }

        public static let unitCube = Collision()

        private static func clampedHalfExtents(_ extents: SimVec3) -> SimVec3 {
            SimVec3(
                x: max(0, extents.x),
                y: max(0, extents.y),
                z: max(0, extents.z)
            )
        }
    }
}

public extension EntityState {
    /// Generates deterministic snapshot component payloads. Components are sorted by identifier so the
    /// resulting byte stream remains stable across platforms.
    func makeSnapshotComponents(
        encoder: JSONEncoder = NumenCodec.JSON.encoder(prettyPrinted: false)
    ) -> [WorldSnapshot.ComponentState] {
        var payloads: [WorldSnapshot.ComponentState] = []
        payloads.reserveCapacity(4)

        payloads.append(.init(
            identifier: ComponentIdentifierNamespace.transform,
            payload: encodeComponent(TransformComponentPayload(transform: transform), encoder: encoder)
        ))

        payloads.append(.init(
            identifier: ComponentIdentifierNamespace.motion,
            payload: encodeComponent(MotionComponentPayload(kinematics: kinematics), encoder: encoder)
        ))

        payloads.append(.init(
            identifier: ComponentIdentifierNamespace.attributes,
            payload: encodeComponent(AttributesComponentPayload(attributes: attributes), encoder: encoder)
        ))

        payloads.append(.init(
            identifier: ComponentIdentifierNamespace.gameplay,
            payload: encodeComponent(
                GameplayComponentPayload(flags: flags, controllingPlayer: controllingPlayer),
                encoder: encoder
            )
        ))

        if let collision {
            payloads.append(.init(
                identifier: ComponentIdentifierNamespace.collision,
                payload: encodeComponent(CollisionComponentPayload(collision: collision), encoder: encoder)
            ))
        }

        if let characterController {
            payloads.append(.init(
                identifier: ComponentIdentifierNamespace.characterController,
                payload: encodeComponent(CharacterControllerComponentPayload(characterController: characterController), encoder: encoder)
            ))
        }

        if let rigidBody {
            payloads.append(.init(
                identifier: ComponentIdentifierNamespace.rigidBody,
                payload: encodeComponent(RigidBodyComponentPayload(rigidBody: rigidBody), encoder: encoder)
            ))
        }

        if let orientation {
            payloads.append(.init(
                identifier: ComponentIdentifierNamespace.orientation,
                payload: encodeComponent(OrientationComponentPayload(orientation: orientation), encoder: encoder)
            ))
        }

        payloads.sort { $0.identifier.rawValue < $1.identifier.rawValue }
        return payloads
    }

    /// Hydrates an entity state from snapshot components. Missing components default to identity
    /// values, allowing partial updates without crashing deterministic playback.
    init(
        id: EntityID,
        components: [WorldSnapshot.ComponentState],
        decoder: JSONDecoder = NumenCodec.JSON.decoder()
    ) {
        self.init(id: id)
        for component in components {
            switch component.identifier {
            case ComponentIdentifierNamespace.transform:
                if let payload: TransformComponentPayload = decodeComponent(component, decoder: decoder) {
                    transform = payload.transform
                }
            case ComponentIdentifierNamespace.motion:
                if let payload: MotionComponentPayload = decodeComponent(component, decoder: decoder) {
                    kinematics = payload.kinematics
                }
            case ComponentIdentifierNamespace.attributes:
                if let payload: AttributesComponentPayload = decodeComponent(component, decoder: decoder) {
                    attributes = payload.attributes
                }
            case ComponentIdentifierNamespace.gameplay:
                if let payload: GameplayComponentPayload = decodeComponent(component, decoder: decoder) {
                    flags = payload.flags
                    controllingPlayer = payload.controllingPlayer
                }
            case ComponentIdentifierNamespace.collision:
                if let payload: CollisionComponentPayload = decodeComponent(component, decoder: decoder) {
                    collision = payload.collision
                }
            case ComponentIdentifierNamespace.characterController:
                if let payload: CharacterControllerComponentPayload = decodeComponent(component, decoder: decoder) {
                    characterController = payload.characterController
                }
            case ComponentIdentifierNamespace.rigidBody:
                if let payload: RigidBodyComponentPayload = decodeComponent(component, decoder: decoder) {
                    rigidBody = payload.rigidBody
                }
            case ComponentIdentifierNamespace.orientation:
                if let payload: OrientationComponentPayload = decodeComponent(component, decoder: decoder) {
                    orientation = payload.orientation
                }
            default:
                continue
            }
        }
    }

    init(snapshotEntity: WorldSnapshot.EntityState, decoder: JSONDecoder = NumenCodec.JSON.decoder()) {
        self.init(id: snapshotEntity.entity, components: snapshotEntity.components, decoder: decoder)
    }

    /// Blends the state with another entity using deterministic interpolation helpers.
    func interpolated(to other: EntityState, t: Float) -> EntityState {
        precondition(other.id == id, "EntityState.interpolated expects matching identifiers")
        let clamped = SimMath.clamp01(t)

        // Interpolate character controller if both have one
        let interpolatedCharacterController: CharacterController?
        switch (characterController, other.characterController) {
        case let (.some(lhs), .some(rhs)):
            interpolatedCharacterController = lhs.interpolated(to: rhs, t: clamped)
        case let (.some(lhs), .none):
            interpolatedCharacterController = clamped < 0.5 ? lhs : nil
        case let (.none, .some(rhs)):
            interpolatedCharacterController = clamped >= 0.5 ? rhs : nil
        case (.none, .none):
            interpolatedCharacterController = nil
        }

        // Interpolate rigid body if both have one
        let interpolatedRigidBody: RigidBody?
        switch (rigidBody, other.rigidBody) {
        case let (.some(lhs), .some(rhs)):
            interpolatedRigidBody = lhs.interpolated(to: rhs, t: clamped)
        case let (.some(lhs), .none):
            interpolatedRigidBody = clamped < 0.5 ? lhs : nil
        case let (.none, .some(rhs)):
            interpolatedRigidBody = clamped >= 0.5 ? rhs : nil
        case (.none, .none):
            interpolatedRigidBody = nil
        }

        // Interpolate orientation using slerp
        let interpolatedOrientation: SimQuaternion?
        switch (orientation, other.orientation) {
        case let (.some(lhs), .some(rhs)):
            interpolatedOrientation = lhs.slerp(to: rhs, t: clamped)
        case let (.some(lhs), .none):
            interpolatedOrientation = clamped < 0.5 ? lhs : nil
        case let (.none, .some(rhs)):
            interpolatedOrientation = clamped >= 0.5 ? rhs : nil
        case (.none, .none):
            interpolatedOrientation = nil
        }

        return EntityState(
            id: id,
            transform: transform.interpolated(to: other.transform, t: clamped),
            kinematics: kinematics.interpolated(to: other.kinematics, t: clamped),
            attributes: attributes.interpolated(to: other.attributes, t: clamped),
            flags: clamped < 0.5 ? flags : other.flags,
            controllingPlayer: clamped < 0.5 ? controllingPlayer : other.controllingPlayer,
            characterController: interpolatedCharacterController,
            rigidBody: interpolatedRigidBody,
            orientation: interpolatedOrientation
        )
    }
}

private extension EntityState {
    enum ComponentIdentifierNamespace {
        static let transform = ComponentIdentifier(rawValue: "entity.transform")
        static let motion = ComponentIdentifier(rawValue: "entity.motion")
        static let attributes = ComponentIdentifier(rawValue: "entity.attributes")
        static let gameplay = ComponentIdentifier(rawValue: "entity.gameplay")
        static let collision = ComponentIdentifier(rawValue: "entity.collision")
        static let characterController = ComponentIdentifier(rawValue: "entity.characterController")
        static let rigidBody = ComponentIdentifier(rawValue: "entity.rigidBody")
        static let orientation = ComponentIdentifier(rawValue: "entity.orientation")
    }

    struct TransformComponentPayload: Codable {
        var transform: SimTransform
    }

    struct MotionComponentPayload: Codable {
        var kinematics: Kinematics
    }

    struct AttributesComponentPayload: Codable {
        var attributes: Attributes
    }

    struct GameplayComponentPayload: Codable {
        var flags: GameplayFlags
        var controllingPlayer: PlayerID?
    }

    struct CollisionComponentPayload: Codable {
        var collision: Collision
    }

    struct CharacterControllerComponentPayload: Codable {
        var characterController: CharacterController
    }

    struct RigidBodyComponentPayload: Codable {
        var rigidBody: RigidBody
    }

    struct OrientationComponentPayload: Codable {
        var orientation: SimQuaternion
    }

    func encodeComponent<T: Encodable>(
        _ value: T,
        encoder: JSONEncoder
    ) -> WorldSnapshot.ComponentPayload {
        do {
            let data = try encoder.encode(value)
            return WorldSnapshot.ComponentPayload(bytes: Array(data))
        } catch {
            preconditionFailure("Failed to encode EntityState component: \(error)")
        }
    }

    func decodeComponent<T: Decodable>(
        _ component: WorldSnapshot.ComponentState,
        decoder: JSONDecoder
    ) -> T? {
        do {
            let data = Data(component.payload.bytes)
            return try decoder.decode(T.self, from: data)
        } catch {
            // Log error but don't crash - corrupted network data shouldn't crash the game
            #if DEBUG
            print("Warning: Failed to decode EntityState component \(component.identifier.rawValue): \(error)")
            #endif
            return nil
        }
    }
}
