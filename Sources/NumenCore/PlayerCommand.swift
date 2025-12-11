import AxisCore
import Foundation

/// Canonical representation of normalized player input as it flows from Axis into
/// the deterministic engine layers described in project/ARCHITECTURE.md §3.1.
/// Keeping this struct in NumenCore ensures every module reasons about the same
/// schema regardless of platform transport or renderer.
@frozen
public struct PlayerCommand: Sendable, Hashable, Codable {
    public static let currentSchemaVersion: UInt8 = 2

    public var schemaVersion: UInt8
    public var playerID: PlayerID
    public var tick: Tick
    /// The client's render tick when this input was generated.
    /// Used for lag compensation - indicates what the player was seeing on screen.
    /// A value of `.zero` means the client tick is unknown (backwards compatibility).
    public var clientTick: Tick
    public var issuedAt: SimTime
    public var movement: Vector
    public var look: Vector
    public var actions: Actions
    public var metadata: AxisMetadata

    public init(
        schemaVersion: UInt8 = PlayerCommand.currentSchemaVersion,
        playerID: PlayerID,
        tick: Tick,
        clientTick: Tick = .zero,
        issuedAt: SimTime,
        movement: Vector = .zero,
        look: Vector = .zero,
        actions: Actions = [],
        metadata: AxisMetadata = .placeholder
    ) {
        self.schemaVersion = schemaVersion
        self.playerID = playerID
        self.tick = tick
        self.clientTick = clientTick
        self.issuedAt = issuedAt
        self.movement = movement
        self.look = look
        self.actions = actions
        self.metadata = metadata
    }

    /// Throws when the command references a player ID that has not been
    /// registered with the simulation runtime yet. Later phases will extend
    /// this validation to cover ability cooldowns and action throttles.
    @discardableResult
    public func validate(knownPlayers: Set<PlayerID>) throws -> PlayerCommand {
        guard knownPlayers.contains(playerID) else {
            throw ValidationError.unknownPlayer(playerID)
        }
        return self
    }

    /// Indicates whether the schema matches the latest contract expected by
    /// network/runtime layers. Older schema versions should trigger migration.
    public var usesCurrentSchema: Bool {
        schemaVersion == PlayerCommand.currentSchemaVersion
    }

    /// Whether the client tick is known (non-zero).
    /// Old clients or non-lag-compensated commands may have unknown client ticks.
    public var hasKnownClientTick: Bool {
        clientTick != .zero
    }
}

public extension PlayerCommand {
    struct Vector: Sendable, Hashable, Codable {
        public var x: Float
        public var y: Float

        public init(x: Float = 0, y: Float = 0) {
            self.x = x
            self.y = y
        }

        public static let zero = Vector()

        public var isZero: Bool { x == 0 && y == 0 }

        public func clampedMagnitude(_ maxLength: Float = 1) -> Vector {
            let lengthSquared = x * x + y * y
            guard lengthSquared > maxLength * maxLength else { return self }
            let length = sqrt(lengthSquared)
            guard length > 0 else { return .zero }
            let scale = maxLength / length
            return Vector(x: x * scale, y: y * scale)
        }
    }

    struct AxisMetadata: Sendable, Hashable, Codable {
        public var playerUUID: UUID?
        public var sourceDevice: String
        public var sourceElement: String
        public var rawValue: Double
        public var originalTimestamp: TimeInterval

        public init(
            playerUUID: UUID?,
            sourceDevice: String,
            sourceElement: String,
            rawValue: Double,
            originalTimestamp: TimeInterval
        ) {
            self.playerUUID = playerUUID
            self.sourceDevice = sourceDevice
            self.sourceElement = sourceElement
            self.rawValue = rawValue
            self.originalTimestamp = originalTimestamp
        }

        public static let placeholder = AxisMetadata(
            playerUUID: nil,
            sourceDevice: "unknown",
            sourceElement: "unknown",
            rawValue: 0,
            originalTimestamp: 0
        )
    }

    struct Actions: OptionSet, Sendable, Codable, Hashable {
        public var rawValue: UInt16

        public init(rawValue: UInt16) {
            self.rawValue = rawValue
        }

        public static let primaryFire = Actions(rawValue: 1 << 0)
        public static let secondaryFire = Actions(rawValue: 1 << 1)
        public static let jump = Actions(rawValue: 1 << 2)
        public static let interact = Actions(rawValue: 1 << 3)
        public static let menu = Actions(rawValue: 1 << 4)
        public static let ability1 = Actions(rawValue: 1 << 5)
        public static let ability2 = Actions(rawValue: 1 << 6)

        public func encode(to encoder: Encoder) throws {
            var container = encoder.singleValueContainer()
            try container.encode(rawValue)
        }

        public init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            self.init(rawValue: try container.decode(UInt16.self))
        }
    }

    enum ValidationError: Error, Equatable {
        case unknownPlayer(PlayerID)
    }
}

public extension PlayerCommand {
    /// Builds a canonical command using a single Axis input event. Later phases can
    /// aggregate multiple events per tick, but this helper keeps early scaffolding
    /// deterministic and documented.
    ///
    /// - Parameter clientTick: The tick the client was rendering when they created this input.
    ///   Used for lag compensation. Defaults to `.zero` (unknown).
    static func fromAxisEvent(
        _ event: InputEvent,
        playerID: PlayerID,
        tick: Tick,
        clientTick: Tick = .zero,
        issuedAt: SimTime,
        schemaVersion: UInt8 = PlayerCommand.currentSchemaVersion,
        playerUUID: UUID? = nil
    ) -> PlayerCommand {
        let metadata = AxisMetadata.fromAxis(event: event, playerUUID: playerUUID)
        let vectors = resolveVectors(from: event)
        let actions = resolveActions(from: event)

        return PlayerCommand(
            schemaVersion: schemaVersion,
            playerID: playerID,
            tick: tick,
            clientTick: clientTick,
            issuedAt: issuedAt,
            movement: vectors.movement,
            look: vectors.look,
            actions: actions,
            metadata: metadata
        )
    }

    /// Wraps the existing PlayerCommandPayload scaffolding by converting the Axis
    /// event into the canonical struct while preserving the originating UUID.
    ///
    /// - Parameter clientTick: The tick the client was rendering when they created this input.
    ///   Used for lag compensation. Defaults to `.zero` (unknown).
    static func fromAxisPayload(
        _ payload: PlayerCommandPayload,
        playerID: PlayerID,
        tick: Tick,
        clientTick: Tick = .zero,
        issuedAt: SimTime,
        schemaVersion: UInt8 = PlayerCommand.currentSchemaVersion
    ) -> PlayerCommand {
        fromAxisEvent(
            payload.inputEvent,
            playerID: playerID,
            tick: tick,
            clientTick: clientTick,
            issuedAt: issuedAt,
            schemaVersion: schemaVersion,
            playerUUID: payload.playerID
        )
    }
}

public extension PlayerCommand.AxisMetadata {
    static func fromAxis(event: InputEvent, playerUUID: UUID?) -> PlayerCommand.AxisMetadata {
        Self(
            playerUUID: playerUUID,
            sourceDevice: event.elementID.device,
            sourceElement: event.elementID.element,
            rawValue: event.value.scalar,
            originalTimestamp: event.timestamp
        )
    }
}

private extension PlayerCommand {
    static func resolveVectors(from event: InputEvent) -> (movement: Vector, look: Vector) {
        switch event.value {
        case let .axis(value):
            return resolveAxisVectors(element: event.elementID.element, value: Float(value))
        case let .button(pressed, _):
            guard let keyboardVector = vectorForKeyboard(element: event.elementID.element, pressed: pressed) else {
                return (.zero, .zero)
            }
            return (keyboardVector, .zero)
        }
    }

    static func resolveAxisVectors(element: String, value: Float) -> (Vector, Vector) {
        switch element {
        case ControllerAxis.leftStickX.identifier,
             ControllerAxis.dpadX.identifier,
             TVRemoteAxis.dpadX.identifier:
            return (Vector(x: value, y: 0).clampedMagnitude(), .zero)
        case ControllerAxis.leftStickY.identifier,
             ControllerAxis.dpadY.identifier,
             TVRemoteAxis.dpadY.identifier:
            return (Vector(x: 0, y: value).clampedMagnitude(), .zero)
        case ControllerAxis.rightStickX.identifier,
             MouseAxis.pointerDeltaX.identifier,
             MouseAxis.scrollX.identifier:
            return (.zero, Vector(x: value, y: 0))
        case ControllerAxis.rightStickY.identifier,
             MouseAxis.pointerDeltaY.identifier,
             MouseAxis.scrollY.identifier:
            return (.zero, Vector(x: 0, y: value))
        case ControllerAxis.leftTrigger.identifier:
            // Treat analog triggers as ability actions rather than vectors.
            return (.zero, .zero)
        case ControllerAxis.rightTrigger.identifier:
            return (.zero, .zero)
        default:
            return (.zero, .zero)
        }
    }

    static func vectorForKeyboard(element: String, pressed: Bool) -> Vector? {
        guard pressed else { return nil }

        switch element {
        case KeyboardKey.w.identifier, KeyboardKey.upArrow.identifier:
            return Vector(x: 0, y: 1)
        case KeyboardKey.s.identifier, KeyboardKey.downArrow.identifier:
            return Vector(x: 0, y: -1)
        case KeyboardKey.a.identifier, KeyboardKey.leftArrow.identifier:
            return Vector(x: -1, y: 0)
        case KeyboardKey.d.identifier, KeyboardKey.rightArrow.identifier:
            return Vector(x: 1, y: 0)
        default:
            return nil
        }
    }

    static func resolveActions(from event: InputEvent) -> Actions {
        switch event.value {
        case let .button(pressed, _):
            guard pressed else { return [] }
            return actions(forElement: event.elementID.element)
        case let .axis(value):
            return actions(forAnalogElement: event.elementID.element, value: value)
        }
    }

    static func actions(forElement element: String) -> Actions {
        if PlayerCommand.primaryElements.contains(element) {
            return [.primaryFire]
        }
        if PlayerCommand.secondaryElements.contains(element) {
            return [.secondaryFire]
        }
        if PlayerCommand.jumpElements.contains(element) {
            return [.jump]
        }
        if PlayerCommand.interactElements.contains(element) {
            return [.interact]
        }
        if PlayerCommand.menuElements.contains(element) {
            return [.menu]
        }
        return []
    }

    static func actions(forAnalogElement element: String, value: Double) -> Actions {
        guard value > 0.1 else { return [] }
        switch element {
        case ControllerAxis.leftTrigger.identifier:
            return [.ability1]
        case ControllerAxis.rightTrigger.identifier:
            return [.ability2]
        default:
            return []
        }
    }

    static let primaryElements: Set<String> = [
        ControllerButton.south.identifier,
        MouseButton.left.identifier
    ]

    static let secondaryElements: Set<String> = [
        ControllerButton.east.identifier,
        MouseButton.right.identifier
    ]

    static let jumpElements: Set<String> = [
        ControllerButton.north.identifier,
        KeyboardKey.space.identifier
    ]

    static let interactElements: Set<String> = [
        ControllerButton.west.identifier,
        KeyboardKey.e.identifier
    ]

    static let menuElements: Set<String> = [
        ControllerButton.menu.identifier,
        TVRemoteButton.menu.identifier,
        KeyboardKey.escape.identifier
    ]
}

extension PlayerCommand.Vector: NumenBinaryCodable {
    public func encode(to encoder: inout NumenCodec.BinaryEncoder) throws {
        encoder.write(x)
        encoder.write(y)
    }

    public init(from decoder: inout NumenCodec.BinaryDecoder) throws {
        self.init(x: try decoder.readFloat(), y: try decoder.readFloat())
    }
}

extension PlayerCommand.AxisMetadata: NumenBinaryCodable {
    public func encode(to encoder: inout NumenCodec.BinaryEncoder) throws {
        encoder.write(playerUUID != nil)
        if let uuid = playerUUID {
            encoder.write(uuid: uuid)
        }
        try encoder.write(string: sourceDevice)
        try encoder.write(string: sourceElement)
        encoder.write(rawValue)
        encoder.write(originalTimestamp)
    }

    public init(from decoder: inout NumenCodec.BinaryDecoder) throws {
        let hasUUID = try decoder.readBool()
        let uuid = hasUUID ? try decoder.readUUID() : nil
        let sourceDevice = try decoder.readString()
        let sourceElement = try decoder.readString()
        let rawValue = try decoder.readDouble()
        let originalTimestamp = try decoder.readDouble()
        self.init(
            playerUUID: uuid,
            sourceDevice: sourceDevice,
            sourceElement: sourceElement,
            rawValue: rawValue,
            originalTimestamp: originalTimestamp
        )
    }
}

extension PlayerCommand.Actions: NumenBinaryCodable {
    public func encode(to encoder: inout NumenCodec.BinaryEncoder) throws {
        encoder.write(rawValue)
    }

    public init(from decoder: inout NumenCodec.BinaryDecoder) throws {
        self.init(rawValue: try decoder.readUInt16())
    }
}

extension PlayerCommand: NumenBinaryCodable {
    public func encode(to encoder: inout NumenCodec.BinaryEncoder) throws {
        encoder.write(schemaVersion)
        try playerID.encode(to: &encoder)
        try tick.encode(to: &encoder)
        // Schema version 2+ includes clientTick for lag compensation
        if schemaVersion >= 2 {
            try clientTick.encode(to: &encoder)
        }
        try issuedAt.encode(to: &encoder)
        try movement.encode(to: &encoder)
        try look.encode(to: &encoder)
        try actions.encode(to: &encoder)
        try metadata.encode(to: &encoder)
    }

    public init(from decoder: inout NumenCodec.BinaryDecoder) throws {
        let schemaVersion = try decoder.readUInt8()
        let playerID = try PlayerID(from: &decoder)
        let tick = try Tick(from: &decoder)
        // Schema version 2+ includes clientTick for lag compensation
        let clientTick: Tick
        if schemaVersion >= 2 {
            clientTick = try Tick(from: &decoder)
        } else {
            clientTick = .zero  // Unknown for old clients
        }
        let issuedAt = try SimTime(from: &decoder)
        let movement = try Vector(from: &decoder)
        let look = try Vector(from: &decoder)
        let actions = try Actions(from: &decoder)
        let metadata = try AxisMetadata(from: &decoder)

        self.init(
            schemaVersion: schemaVersion,
            playerID: playerID,
            tick: tick,
            clientTick: clientTick,
            issuedAt: issuedAt,
            movement: movement,
            look: look,
            actions: actions,
            metadata: metadata
        )
    }
}
