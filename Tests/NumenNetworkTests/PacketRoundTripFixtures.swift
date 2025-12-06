import Foundation
import NumenCore
@testable import NumenNetwork
import NumenSimulation

struct PacketRoundTripFixtureSet {
    var commandPacket: CommandPacket
    var snapshotPacket: SnapshotPacket
    var deltaPacket: DeltaPacket
    var baselineSnapshot: WorldSnapshot
    var deltaSnapshot: WorldSnapshot
    var timeSyncPacket: TimeSyncPacket
}

enum PacketRoundTripFixtures {
    static func recordedBaseline() throws -> PacketRoundTripFixtureSet {
        let log = try RecordedCommandLog.load(named: PacketFixtureDefaults.recordedLogName)
        let commandPacket = try buildCommandPacket(from: log)
        let emissionRecords = try SnapshotEmissionCollector.collect(from: log)
        guard let firstSnapshot = emissionRecords.first else {
            throw FixtureError.missingSnapshot
        }
        guard let deltaRecord = emissionRecords.first(where: { $0.delta != nil }) else {
            throw FixtureError.missingDelta
        }
        guard let baselineTick = deltaRecord.baselineTick,
              let baselineSnapshot = emissionRecords.snapshot(for: baselineTick) else {
            throw FixtureError.missingBaseline(deltaRecord.baselineTick)
        }
        guard let delta = deltaRecord.delta else {
            throw FixtureError.missingDelta
        }

        let snapshotPacket = SnapshotPacket(
            snapshot: firstSnapshot.snapshot,
            sequenceNumber: PacketFixtureDefaults.snapshotSequence,
            authoritativePeer: PacketFixtureDefaults.authoritativePeer,
            acknowledgedCommandTick: commandPacket.header.tick,
            acknowledgedSequence: commandPacket.header.sequenceNumber,
            acknowledgementMask: PacketFixtureDefaults.snapshotAckMask
        )

        let lead = delta.tick.rawValue >= baselineTick.rawValue ? delta.tick.rawValue - baselineTick.rawValue : 0
        let horizon = UInt16(clamping: lead + 4)
        let deltaPacket = DeltaPacket(
            delta: delta,
            baselineTick: baselineTick,
            sequenceNumber: PacketFixtureDefaults.deltaSequence,
            acknowledgedSequence: snapshotPacket.header.sequenceNumber,
            acknowledgementMask: PacketFixtureDefaults.deltaAckMask,
            predictionWindow: PredictionWindow(
                lastAuthoritativeTick: baselineTick,
                predictedTick: delta.tick,
                predictionHorizon: horizon,
                rollbackAllowance: 2
            )
        )

        let timeSyncPacket = buildTimeSyncPacket(
            log: log,
            acknowledgedSequence: deltaPacket.header.sequenceNumber
        )

        return PacketRoundTripFixtureSet(
            commandPacket: commandPacket,
            snapshotPacket: snapshotPacket,
            deltaPacket: deltaPacket,
            baselineSnapshot: baselineSnapshot,
            deltaSnapshot: deltaRecord.snapshot,
            timeSyncPacket: timeSyncPacket
        )
    }

    private static func buildCommandPacket(from log: RecordedCommandLog) throws -> CommandPacket {
        guard let command = log.makeCommands().first(where: { $0.playerID == PlayerID(rawValue: 1) && $0.tick.rawValue >= 2 }) else {
            throw FixtureError.missingCommandPacket
        }
        let lastAuthoritative = Tick(rawValue: max(0, command.tick.rawValue - 2))
        return CommandPacket(
            tick: command.tick,
            sequenceNumber: PacketFixtureDefaults.commandSequence,
            sender: command.playerID,
            commands: [command],
            predictionWindow: PredictionWindow(
                lastAuthoritativeTick: lastAuthoritative,
                predictedTick: Tick(rawValue: command.tick.rawValue + 2),
                predictionHorizon: 6,
                rollbackAllowance: 2
            ),
            acknowledgedSequence: PacketFixtureDefaults.commandAckSequence,
            acknowledgementMask: PacketFixtureDefaults.commandAckMask
        )
    }

    private static func buildTimeSyncPacket(
        log: RecordedCommandLog,
        acknowledgedSequence: UInt32
    ) -> TimeSyncPacket {
        let baseSeconds = log.fixedTimeStepSeconds * 6
        let localSent = SimTime.seconds(baseSeconds)
        let remoteReceived = SimTime.seconds(baseSeconds + 0.003)
        let remoteSent = SimTime.seconds(baseSeconds + 0.0045)
        let localReceived = SimTime.seconds(baseSeconds + 0.008)
        let sample = LatencySample(
            localSentAt: localSent,
            remoteReceivedAt: remoteReceived,
            remoteSentAt: remoteSent,
            localReceivedAt: localReceived
        )
        return TimeSyncPacket(
            sequenceNumber: PacketFixtureDefaults.timeSyncSequence,
            tick: Tick(rawValue: log.snapshotIntervalTicks + 8),
            requestID: PacketFixtureDefaults.timeSyncRequestID,
            sender: PacketFixtureDefaults.authoritativePeer,
            latencySample: sample,
            acknowledgedSequence: acknowledgedSequence,
            acknowledgementMask: PacketFixtureDefaults.timeSyncAckMask
        )
    }
}

private enum PacketFixtureDefaults {
    static let recordedLogName = "baseline-headless-log"
    static let authoritativePeer = PlayerID(rawValue: 1)
    static let commandSequence: UInt32 = 0x4A
    static let commandAckSequence: UInt32 = 0x34
    static let commandAckMask: UInt32 = 0b1010_0110_1100
    static let snapshotSequence: UInt32 = 0x58
    static let snapshotAckMask: UInt32 = 0b0101_1110_0001
    static let deltaSequence: UInt32 = 0x64
    static let deltaAckMask: UInt32 = 0b0011_1010_1101
    static let timeSyncSequence: UInt32 = 0x71
    static let timeSyncAckMask: UInt32 = 0b1110_0001_0110
    static let timeSyncRequestID: UInt32 = 0xC0FFEE
}

private enum FixtureError: Error {
    case repositoryRootNotFound
    case missingCommandLog(String)
    case missingSnapshot
    case missingDelta
    case missingBaseline(Tick?)
    case missingCommandPacket
}

private struct SnapshotEmissionRecord {
    var snapshot: WorldSnapshot
    var delta: DeltaUpdate?
    var baselineTick: Tick?
}

private enum SnapshotEmissionCollector {
    static func collect(from log: RecordedCommandLog) throws -> [SnapshotEmissionRecord] {
        var world = log.makeWorld()
        var snapshotter = SnapshotDeltaGenerator(configuration: log.snapshotConfiguration)
        var movementSystem = MovementSystem()
        var records: [SnapshotEmissionRecord] = []

        func append(_ emission: SnapshotDeltaGenerator.SnapshotEmission) {
            let baselineTick = snapshotter.lastDeltaEmission?.baselineTick
            records.append(
                SnapshotEmissionRecord(
                    snapshot: emission.snapshot,
                    delta: emission.delta,
                    baselineTick: baselineTick
                )
            )
        }

        if let emission = snapshotter.update(world: world) {
            append(emission)
        }

        let commandsByTick = Dictionary(grouping: log.makeCommands(), by: \.tick)
        let tickCount = min(log.ticksToSimulate, UInt64(Int.max))
        for _ in 0..<Int(tickCount) {
            let tick = world.tick
            if let commands = commandsByTick[tick] {
                InputApplication.apply(commands, to: &world)
            }
            movementSystem.step(world: &world)
            world.advanceTick()
            if let emission = snapshotter.update(world: world) {
                append(emission)
            }
        }

        return records
    }
}

private extension Array where Element == SnapshotEmissionRecord {
    func snapshot(for tick: Tick) -> WorldSnapshot? {
        first { $0.snapshot.tick == tick }?.snapshot
    }
}

private struct RecordedCommandLog: Decodable {
    struct Vec3: Decodable {
        var x: Float
        var y: Float
        var z: Float

        var simVec3: SimVec3 { SimVec3(x: x, y: y, z: z) }
    }

    struct Vec2: Decodable {
        var x: Float
        var y: Float

        var commandVector: PlayerCommand.Vector { PlayerCommand.Vector(x: x, y: y) }
    }

    struct Attribute: Decodable {
        var key: String
        var current: Float
        var minimum: Float?
        var maximum: Float?
        var regenPerSecond: Float?
    }

    struct Player: Decodable {
        var playerID: UInt32
        var entityID: UInt64
        var spawn: Vec3
        var rotationDegrees: Float?
        var collisionHalfExtents: Vec3?
        var attributes: [Attribute]?

        func makeEntity() -> WorldState.Entity {
            var state = EntityState(
                id: EntityID(rawValue: entityID),
                transform: SimTransform(
                    position: spawn.simVec3,
                    rotation: SimAngle(degrees: rotationDegrees ?? 0),
                    scale: .one
                ),
                kinematics: .stationary,
                flags: [.isPlayerControlled, .isAuthoritative, .isVisible, .isDynamic],
                controllingPlayer: PlayerID(rawValue: playerID)
            )
            state.attributes = makeAttributes()
            if let halfExtents = collisionHalfExtents?.simVec3 {
                state.collision = EntityState.Collision(offset: .zero, halfExtents: halfExtents)
            } else {
                state.collision = .unitCube
            }
            return WorldState.Entity(state: state)
        }

        private func makeAttributes() -> EntityState.Attributes {
            guard let attributes else { return .init() }
            var container = EntityState.Attributes()
            for entry in attributes {
                container.upsertValue(
                    EntityState.AttributeValue(
                        current: entry.current,
                        minimum: entry.minimum ?? 0,
                        maximum: entry.maximum ?? entry.current,
                        regenPerSecond: entry.regenPerSecond ?? 0
                    ),
                    for: EntityState.AttributeKey(rawValue: entry.key)
                )
            }
            return container
        }
    }

    struct Metadata: Decodable {
        var sourceDevice: String
        var sourceElement: String
        var rawValue: Double
        var originalTimestamp: Double

        func axisMetadata(with uuid: UUID?) -> PlayerCommand.AxisMetadata {
            PlayerCommand.AxisMetadata(
                playerUUID: uuid,
                sourceDevice: sourceDevice,
                sourceElement: sourceElement,
                rawValue: rawValue,
                originalTimestamp: originalTimestamp
            )
        }
    }

    struct CommandRecord: Decodable {
        var playerID: UInt32
        var entityUUID: UUID?
        var tick: UInt64
        var issuedAtSeconds: Double?
        var movement: Vec2?
        var look: Vec2?
        var actions: [String]?
        var metadata: Metadata?
    }

    struct Bounds: Decodable {
        var minimum: Vec3
        var maximum: Vec3

        var axisBounds: AxisAlignedBounds {
            AxisAlignedBounds(minimum: minimum.simVec3, maximum: maximum.simVec3)
        }
    }

    var description: String
    var randomSeed: UInt64
    var fixedTimeStepSeconds: Double
    var snapshotIntervalTicks: UInt64
    var ticksToSimulate: UInt64
    var worldBounds: Bounds?
    var staticSolids: [Bounds]?
    var players: [Player]
    var commands: [CommandRecord]

    static func load(named resource: String) throws -> RecordedCommandLog {
        let jsonDecoder = JSONDecoder()
        let fm = FileManager.default
        if let bundleURL = Bundle.module.url(
            forResource: resource,
            withExtension: "json",
            subdirectory: "command-logs"
        ), fm.fileExists(atPath: bundleURL.path) {
            let data = try Data(contentsOf: bundleURL)
            return try jsonDecoder.decode(RecordedCommandLog.self, from: data)
        }

        let repoRoot = try RepositoryLocator.locateRoot()
        let fallbackURL = repoRoot
            .appendingPathComponent("Tests/NumenSimulationTests/Resources/command-logs")
            .appendingPathComponent("\(resource).json")
        guard fm.fileExists(atPath: fallbackURL.path) else {
            throw FixtureError.missingCommandLog(resource)
        }
        let data = try Data(contentsOf: fallbackURL)
        return try jsonDecoder.decode(RecordedCommandLog.self, from: data)
    }

    func makeWorld() -> WorldState {
        let parameters = WorldState.Parameters(
            fixedTimeStep: SimTime.seconds(fixedTimeStepSeconds),
            randomSeed: randomSeed
        )
        var world = WorldState(parameters: parameters, collisionSpace: makeCollisionSpace())
        for player in players {
            world.upsert(entity: player.makeEntity())
        }
        return world
    }

    func makeCommands() -> [PlayerCommand] {
        commands.map { record in
            PlayerCommand(
                playerID: PlayerID(rawValue: record.playerID),
                tick: Tick(rawValue: record.tick),
                issuedAt: SimTime.seconds(record.issuedAtSeconds ?? Double(record.tick) * fixedTimeStepSeconds),
                movement: record.movement?.commandVector ?? .zero,
                look: record.look?.commandVector ?? .zero,
                actions: actionsMask(for: record.actions ?? []),
                metadata: record.metadata?.axisMetadata(with: record.entityUUID) ?? .placeholder
            )
        }
    }

    var snapshotConfiguration: SnapshotDeltaGenerator.Configuration {
        SnapshotDeltaGenerator.Configuration(
            interval: .everyTicks(max(1, snapshotIntervalTicks)),
            emitsInitialSnapshot: true
        )
    }

    private func makeCollisionSpace() -> CollisionSpace {
        CollisionSpace(
            worldBounds: worldBounds?.axisBounds,
            staticSolids: staticSolids?.map { StaticSolid(bounds: $0.axisBounds) } ?? []
        )
    }

    private func actionsMask(for labels: [String]) -> PlayerCommand.Actions {
        var mask = PlayerCommand.Actions()
        for label in labels {
            switch label.lowercased() {
            case "primary", "primaryfire": mask.insert(.primaryFire)
            case "secondary", "secondaryfire": mask.insert(.secondaryFire)
            case "jump": mask.insert(.jump)
            case "interact": mask.insert(.interact)
            case "menu": mask.insert(.menu)
            case "ability1": mask.insert(.ability1)
            case "ability2": mask.insert(.ability2)
            default: break
            }
        }
        return mask
    }
}

enum RepositoryLocator {
    static func locateRoot(file: StaticString = #filePath) throws -> URL {
        var url = URL(fileURLWithPath: String(describing: file))
        url.deleteLastPathComponent()
        let fm = FileManager.default
        while url.pathComponents.count > 1 {
            let candidate = url.appendingPathComponent("Package.swift")
            if fm.fileExists(atPath: candidate.path) {
                return url
            }
            url.deleteLastPathComponent()
        }
        throw FixtureError.repositoryRootNotFound
    }
}

private extension PlayerCommand.Actions {
    mutating func insert(_ action: PlayerCommand.Actions) {
        self = PlayerCommand.Actions(rawValue: rawValue | action.rawValue)
    }
}
