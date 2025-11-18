import Foundation

/// Identifies the concrete set of data stored inside a component entry. A lightweight string wrapper
/// keeps lookups ergonomic today while letting us migrate to Axis generated component catalogs later.
@frozen
public struct ComponentIdentifier: Sendable, Hashable, Codable, ExpressibleByStringLiteral {
    public typealias StringLiteralType = String

    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public init(stringLiteral value: String) {
        self.init(rawValue: value)
    }
}

/// Describes the entire authoritative simulation state at a single tick. Simulation → networking →
/// runtime layers consume these snapshots so they must keep entity/component arrays contiguous and
/// deterministic. The payloads are intentionally lightweight shells while the engine scaffolding
/// stabilizes in Phase 1.
@frozen
public struct WorldSnapshot: Sendable, Codable, Equatable {
    public static let initialVersion: UInt32 = 1

    public var tick: Tick
    public var timestamp: SimTime
    public var version: UInt32
    public var entities: [EntityState]

    public init(
        tick: Tick,
        timestamp: SimTime,
        version: UInt32 = WorldSnapshot.initialVersion,
        entities: [EntityState] = []
    ) {
        self.tick = tick
        self.timestamp = timestamp
        self.version = version
        self.entities = entities
    }

    /// Returns a new snapshot with the provided delta applied. This helper is intentionally value-based
    /// so actors in simulation/runtime code can keep working with immutable state while Phase 3 diffing
    /// hooks come online.
    public func applying(_ delta: DeltaUpdate) -> WorldSnapshot {
        var copy = self
        copy.apply(delta)
        return copy
    }

    /// Mutates the snapshot using the supplied delta. The method keeps entity ordering stable by
    /// updating in-place and only appending brand-new entities at the end using the order supplied by
    /// the delta. Future compression/diff experiments hook in through `DeltaUpdate.CompressionHint`.
    public mutating func apply(_ delta: DeltaUpdate) {
        guard delta.tick >= tick else { return }

        for change in delta.entityChanges {
            switch change.operation {
            case .upsert:
                let replacement = EntityState(entity: change.entity, components: change.components)
                if let index = entities.firstIndex(where: { $0.entity == change.entity }) {
                    entities[index] = replacement
                } else {
                    entities.append(replacement)
                }
            case .remove:
                if let index = entities.firstIndex(where: { $0.entity == change.entity }) {
                    entities.remove(at: index)
                }
            }
        }

        tick = delta.tick
        timestamp = delta.timestamp
        version = delta.version
    }
}

public extension WorldSnapshot {
    /// Contiguous representation of a single entity inside the snapshot. This keeps cache locality high
    /// while allowing renderers to stream the data without extra indirection.
    @frozen
    struct EntityState: Sendable, Codable, Equatable {
        public var entity: EntityID
        public var components: [ComponentState]

        public init(entity: EntityID, components: [ComponentState] = []) {
            self.entity = entity
            self.components = components
        }
    }

    /// Placeholder component payload. Phase 3 introduces diff/compression aware payloads but the
    /// structure already calls out the extension point.
    @frozen
    struct ComponentState: Sendable, Codable, Equatable {
        public var identifier: ComponentIdentifier
        public var payload: ComponentPayload

        public init(identifier: ComponentIdentifier, payload: ComponentPayload = .empty) {
            self.identifier = identifier
            self.payload = payload
        }
    }

    /// Encapsulates opaque component bytes. We prefer a simple contiguous `[UInt8]` backing storage so
    /// hot code paths can hand the buffer directly to serialization layers without copies.
    @frozen
    struct ComponentPayload: Sendable, Codable, Equatable {
        public var bytes: [UInt8]

        public init(bytes: [UInt8] = []) {
            self.bytes = bytes
        }

        public static let empty = ComponentPayload()
    }
}

/// Delta updates describe per-tick mutations on top of an existing snapshot. They carry enough metadata
/// to allow networking to diff/patch while runtime/rendering subsystems hydrate sparse changes.
@frozen
public struct DeltaUpdate: Sendable, Codable, Equatable {
    public var tick: Tick
    public var timestamp: SimTime
    public var version: UInt32
    public var entityChanges: [EntityChange]
    public var compressionHint: CompressionHint

    public init(
        tick: Tick,
        timestamp: SimTime,
        version: UInt32,
        entityChanges: [EntityChange] = [],
        compressionHint: CompressionHint = .passthrough
    ) {
        self.tick = tick
        self.timestamp = timestamp
        self.version = version
        self.entityChanges = entityChanges
        self.compressionHint = compressionHint
    }

    /// Value-style convenience for callers that only work with immutable snapshot records.
    public func applied(to snapshot: WorldSnapshot) -> WorldSnapshot {
        snapshot.applying(self)
    }
}

public extension DeltaUpdate {
    /// Represents a single entity mutation. When `operation` is `.upsert`, the components array replaces
    /// the previous payload wholesale to guarantee ordering determinism during serialization.
    @frozen
    struct EntityChange: Sendable, Codable, Equatable {
        public enum Operation: String, Codable, Sendable {
            case upsert
            case remove
        }

        public var entity: EntityID
        public var operation: Operation
        public var components: [WorldSnapshot.ComponentState]

        public init(
            entity: EntityID,
            operation: Operation,
            components: [WorldSnapshot.ComponentState] = []
        ) {
            self.entity = entity
            self.operation = operation
            self.components = components
        }
    }

    /// Hints for upcoming compression/diffing work described in the Phase 3 roadmap. Keeping the field
    /// in the wire format now allows the networking layer to flip algorithms without refactoring the
    /// core types later.
    @frozen
    struct CompressionHint: Sendable, Codable, Equatable {
        public enum Strategy: String, Codable, Sendable {
            case none
            case reserved
        }

        public var strategy: Strategy
        public var dictionaryVersion: UInt16?

        public init(strategy: Strategy = .none, dictionaryVersion: UInt16? = nil) {
            self.strategy = strategy
            self.dictionaryVersion = dictionaryVersion
        }

        public static let passthrough = CompressionHint(strategy: .none)
    }
}

extension ComponentIdentifier: NumenBinaryCodable {
    public func encode(to encoder: inout NumenCodec.BinaryEncoder) throws {
        try encoder.write(string: rawValue)
    }

    public init(from decoder: inout NumenCodec.BinaryDecoder) throws {
        self.init(rawValue: try decoder.readString())
    }
}

extension WorldSnapshot.ComponentPayload: NumenBinaryCodable {
    public func encode(to encoder: inout NumenCodec.BinaryEncoder) throws {
        try encoder.write(lengthPrefixedData: Data(bytes))
    }

    public init(from decoder: inout NumenCodec.BinaryDecoder) throws {
        let data = try decoder.readLengthPrefixedData()
        self.init(bytes: Array(data))
    }
}

extension WorldSnapshot.ComponentState: NumenBinaryCodable {
    public func encode(to encoder: inout NumenCodec.BinaryEncoder) throws {
        try identifier.encode(to: &encoder)
        try payload.encode(to: &encoder)
    }

    public init(from decoder: inout NumenCodec.BinaryDecoder) throws {
        let identifier = try ComponentIdentifier(from: &decoder)
        let payload = try WorldSnapshot.ComponentPayload(from: &decoder)
        self.init(identifier: identifier, payload: payload)
    }
}

extension WorldSnapshot.EntityState: NumenBinaryCodable {
    public func encode(to encoder: inout NumenCodec.BinaryEncoder) throws {
        try entity.encode(to: &encoder)
        guard components.count <= Int(UInt16.max) else {
            throw NumenCodec.Binary.Error.lengthOverflow(components.count)
        }
        encoder.write(UInt16(components.count))
        for component in components {
            try component.encode(to: &encoder)
        }
    }

    public init(from decoder: inout NumenCodec.BinaryDecoder) throws {
        let entity = try EntityID(from: &decoder)
        let count = Int(try decoder.readUInt16())
        var components: [WorldSnapshot.ComponentState] = []
        components.reserveCapacity(count)
        for _ in 0..<count {
            components.append(try WorldSnapshot.ComponentState(from: &decoder))
        }
        self.init(entity: entity, components: components)
    }
}

extension WorldSnapshot: NumenBinaryCodable {
    public func encode(to encoder: inout NumenCodec.BinaryEncoder) throws {
        try tick.encode(to: &encoder)
        try timestamp.encode(to: &encoder)
        encoder.write(version)
        guard entities.count <= Int(UInt32.max) else {
            throw NumenCodec.Binary.Error.lengthOverflow(entities.count)
        }
        encoder.write(UInt32(entities.count))
        for entity in entities {
            try entity.encode(to: &encoder)
        }
    }

    public init(from decoder: inout NumenCodec.BinaryDecoder) throws {
        let tick = try Tick(from: &decoder)
        let timestamp = try SimTime(from: &decoder)
        let version = try decoder.readUInt32()
        let count = Int(try decoder.readUInt32())
        var entities: [WorldSnapshot.EntityState] = []
        entities.reserveCapacity(count)
        for _ in 0..<count {
            entities.append(try WorldSnapshot.EntityState(from: &decoder))
        }
        self.init(tick: tick, timestamp: timestamp, version: version, entities: entities)
    }
}

extension DeltaUpdate.EntityChange: NumenBinaryCodable {
    public func encode(to encoder: inout NumenCodec.BinaryEncoder) throws {
        try entity.encode(to: &encoder)
        switch operation {
        case .upsert:
            encoder.write(UInt8(0))
        case .remove:
            encoder.write(UInt8(1))
        }
        guard components.count <= Int(UInt16.max) else {
            throw NumenCodec.Binary.Error.lengthOverflow(components.count)
        }
        encoder.write(UInt16(components.count))
        for component in components {
            try component.encode(to: &encoder)
        }
    }

    public init(from decoder: inout NumenCodec.BinaryDecoder) throws {
        let entity = try EntityID(from: &decoder)
        let opRaw = try decoder.readUInt8()
        let operation: Operation
        switch opRaw {
        case 0:
            operation = .upsert
        case 1:
            operation = .remove
        default:
            throw NumenCodec.Binary.Error.invalidDiscriminator(opRaw)
        }

        let count = Int(try decoder.readUInt16())
        var components: [WorldSnapshot.ComponentState] = []
        components.reserveCapacity(count)
        for _ in 0..<count {
            components.append(try WorldSnapshot.ComponentState(from: &decoder))
        }

        self.init(entity: entity, operation: operation, components: components)
    }
}

extension DeltaUpdate.CompressionHint: NumenBinaryCodable {
    public func encode(to encoder: inout NumenCodec.BinaryEncoder) throws {
        switch strategy {
        case .none:
            encoder.write(UInt8(0))
        case .reserved:
            encoder.write(UInt8(1))
        }
        encoder.write(dictionaryVersion != nil)
        if let version = dictionaryVersion {
            encoder.write(version)
        }
    }

    public init(from decoder: inout NumenCodec.BinaryDecoder) throws {
        let strategyRaw = try decoder.readUInt8()
        let strategy: Strategy
        switch strategyRaw {
        case 0:
            strategy = .none
        case 1:
            strategy = .reserved
        default:
            throw NumenCodec.Binary.Error.invalidDiscriminator(strategyRaw)
        }
        let hasDictionary = try decoder.readBool()
        let dictionaryVersion = hasDictionary ? try decoder.readUInt16() : nil
        self.init(strategy: strategy, dictionaryVersion: dictionaryVersion)
    }
}

extension DeltaUpdate: NumenBinaryCodable {
    public func encode(to encoder: inout NumenCodec.BinaryEncoder) throws {
        try tick.encode(to: &encoder)
        try timestamp.encode(to: &encoder)
        encoder.write(version)
        guard entityChanges.count <= Int(UInt32.max) else {
            throw NumenCodec.Binary.Error.lengthOverflow(entityChanges.count)
        }
        encoder.write(UInt32(entityChanges.count))
        for change in entityChanges {
            try change.encode(to: &encoder)
        }
        try compressionHint.encode(to: &encoder)
    }

    public init(from decoder: inout NumenCodec.BinaryDecoder) throws {
        let tick = try Tick(from: &decoder)
        let timestamp = try SimTime(from: &decoder)
        let version = try decoder.readUInt32()
        let count = Int(try decoder.readUInt32())
        var changes: [DeltaUpdate.EntityChange] = []
        changes.reserveCapacity(count)
        for _ in 0..<count {
            changes.append(try DeltaUpdate.EntityChange(from: &decoder))
        }
        let hint = try DeltaUpdate.CompressionHint(from: &decoder)
        self.init(tick: tick, timestamp: timestamp, version: version, entityChanges: changes, compressionHint: hint)
    }
}
