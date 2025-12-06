import Foundation
import NumenCore
import Testing
@testable import NumenSimulation

@Test func commandLogRemainsDeterministicAcrossFeeders() async throws {
    let log = try RecordedCommandLog.load(named: "baseline-headless-log")
    let harness = DeterminismPlaybackHarness(log: log)

    let recorded = try harness.run(mode: .recordedOrder)
    let shuffled = try harness.run(mode: .shuffled(seed: log.randomSeed ^ 0x9E3779B97F4A7C15, burstLimit: 2))

    try assertDeterministicEquality(recorded, shuffled, context: "recorded vs chunked feed")
}

@Test func shuffledFeedsStayDeterministicAcrossSeeds() async throws {
    let log = try RecordedCommandLog.load(named: "baseline-headless-log")
    let harness = DeterminismPlaybackHarness(log: log)

    let first = try harness.run(mode: .shuffled(seed: 0xC0FFEE, burstLimit: 1))
    let second = try harness.run(mode: .shuffled(seed: 0xDEADBEEF, burstLimit: 3))

    try assertDeterministicEquality(first, second, context: "seed variance")
}

// MARK: - Determinism Harness

private struct DeterminismPlaybackHarness {
    struct RunResult {
        var finalWorld: WorldState
        var finalSnapshot: WorldSnapshot
        var emissions: [SnapshotDeltaGenerator.SnapshotEmission]
    }

    enum PlaybackMode: Equatable, CustomStringConvertible {
        case recordedOrder
        case shuffled(seed: UInt64, burstLimit: Int)

        var description: String {
            switch self {
            case .recordedOrder:
                return "recorded-order"
            case let .shuffled(seed, burst):
                return "shuffled(seed:\(seed), burst:\(burst))"
            }
        }
    }

    var log: RecordedCommandLog

    func run(mode: PlaybackMode) throws -> RunResult {
        var world = log.makeWorld()
        var movementSystem = MovementSystem()
        var snapshotter = SnapshotDeltaGenerator(configuration: log.snapshotConfiguration)
        var emissions: [SnapshotDeltaGenerator.SnapshotEmission] = []

        if let emission = snapshotter.update(world: world) {
            emissions.append(emission)
        }

        var feeder = CommandFeeder(commands: log.makeCommands(), mode: mode)

        for _ in 0..<log.ticksToSimulate {
            let currentTick = world.tick
            while true {
                let commands = feeder.commands(for: currentTick)
                guard !commands.isEmpty else { break }
                InputApplication.apply(commands, to: &world)
            }
            movementSystem.step(world: &world)
            world.advanceTick()
            if let emission = snapshotter.update(world: world) {
                emissions.append(emission)
            }
        }

        #expect(!feeder.hasPendingCommands, "Unconsumed commands detected for \(mode)")

        return RunResult(
            finalWorld: world,
            finalSnapshot: world.makeSnapshot(),
            emissions: emissions
        )
    }
}

private struct CommandFeeder {
    private enum Mode {
        case recorded
        case shuffled(seed: UInt64, burst: Int)
    }

    private var mode: Mode
    private var commandsPerTick: [Tick: [PlayerCommand]]
    private var burstLimit: Int

    init(commands: [PlayerCommand], mode playbackMode: DeterminismPlaybackHarness.PlaybackMode) {
        let perTick: [Tick: [PlayerCommand]] = Dictionary(grouping: commands, by: \.tick)
        commandsPerTick = perTick
        burstLimit = Int.max

        switch playbackMode {
        case .recordedOrder:
            mode = .recorded
        case let .shuffled(seed, burst):
            var generator = SeededDeterministicGenerator(seed: seed)
            var shuffledPerTick: [Tick: [PlayerCommand]] = [:]
            for (tick, bucket) in perTick {
                var copy = bucket
                copy.shuffle(using: &generator)
                shuffledPerTick[tick] = copy
            }
            commandsPerTick = shuffledPerTick
            let resolvedBurst = max(1, burst)
            burstLimit = resolvedBurst
            mode = .shuffled(seed: seed, burst: resolvedBurst)
        }
    }

    mutating func commands(for tick: Tick) -> [PlayerCommand] {
        guard var bucket = commandsPerTick[tick], !bucket.isEmpty else {
            return []
        }
        let limit = min(bucket.count, burstLimit)
        let ready = Array(bucket.prefix(limit))
        bucket.removeFirst(limit)
        if bucket.isEmpty {
            commandsPerTick.removeValue(forKey: tick)
        } else {
            commandsPerTick[tick] = bucket
        }
        return ready
    }

    var hasPendingCommands: Bool {
        commandsPerTick.values.contains { !$0.isEmpty }
    }
}

/// Lightweight xorshift64* generator so shuffled feeds stay reproducible across macOS + Linux.
/// The harness seeds this RNG from the recorded log's `randomSeed`, satisfying the documented
/// requirement that any pseudo-random element publishes its seeding strategy.
private struct SeededDeterministicGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed == 0 ? 0xA511F9DB1A06C4E9 : seed
    }

    mutating func next() -> UInt64 {
        state ^= state >> 12
        state ^= state << 25
        state ^= state >> 27
        return state &* 0x2545F4914F6CDD1D
    }
}

// MARK: - Snapshot + Delta Assertions

private func assertDeterministicEquality(
    _ lhs: DeterminismPlaybackHarness.RunResult,
    _ rhs: DeterminismPlaybackHarness.RunResult,
    context: String
) throws {
    let snapshotDiff = SnapshotDiff.describe(lhs.finalSnapshot, rhs.finalSnapshot)
    #expect(snapshotDiff == nil, "Final snapshot mismatch (\(context)): \(snapshotDiff ?? "<unknown>")")

    #expect(lhs.finalWorld == rhs.finalWorld, "WorldState mismatch (\(context))")
    #expect(lhs.emissions.count == rhs.emissions.count, "Emission count mismatch (\(context))")

    for (index, emissions) in zip(lhs.emissions, rhs.emissions).enumerated() {
        let lhsEmission = emissions.0
        let rhsEmission = emissions.1
        if let diff = SnapshotDiff.describe(lhsEmission.snapshot, rhsEmission.snapshot) {
            Issue.record("Snapshot mismatch at emission #\(index) (\(context)): \(diff)")
            #expect(Bool(false))
        }
        if lhsEmission.delta != rhsEmission.delta {
            let diff = DeltaDiff.describe(lhsEmission.delta, rhsEmission.delta)
            Issue.record("Delta mismatch at emission #\(index) (\(context)): \(diff)")
            #expect(Bool(false))
        }
    }
}

private enum SnapshotDiff {
    static func describe(_ lhs: WorldSnapshot, _ rhs: WorldSnapshot, maxEntities: Int = 3) -> String? {
        guard lhs != rhs else { return nil }
        var pieces: [String] = []
        if lhs.tick != rhs.tick { pieces.append("tick \(lhs.tick.rawValue) vs \(rhs.tick.rawValue)") }
        if lhs.timestamp != rhs.timestamp { pieces.append("timestamp \(lhs.timestamp.rawValue) vs \(rhs.timestamp.rawValue)") }
        if lhs.entities.count != rhs.entities.count {
            pieces.append("entityCount \(lhs.entities.count) vs \(rhs.entities.count)")
        }

        let lhsIDs = lhs.entities.map(\.entity)
        let rhsIDs = rhs.entities.map(\.entity)
        if lhsIDs != rhsIDs {
            let unexpected = lhsIDs.filter { !rhsIDs.contains($0) }
            let missing = rhsIDs.filter { !lhsIDs.contains($0) }
            if !unexpected.isEmpty { pieces.append("unexpected entities: \(unexpected.map { $0.rawValue })") }
            if !missing.isEmpty { pieces.append("missing entities: \(missing.map { $0.rawValue })") }
        }

        for (lhsEntity, rhsEntity) in zip(lhs.entities, rhs.entities).prefix(maxEntities) {
            if lhsEntity.entity != rhsEntity.entity { continue }
            if lhsEntity.components != rhsEntity.components {
                pieces.append("entity \(lhsEntity.entity.rawValue) component mismatch")
                break
            }
        }

        return pieces.joined(separator: "; ")
    }
}

private enum DeltaDiff {
    static func describe(_ lhs: DeltaUpdate?, _ rhs: DeltaUpdate?) -> String {
        switch (lhs, rhs) {
        case (.none, .none):
            return "identical nil deltas"
        case let (.some(a), .some(b)):
            if a == b { return "matching deltas" }
            var pieces: [String] = []
            if a.tick != b.tick { pieces.append("tick \(a.tick.rawValue) vs \(b.tick.rawValue)") }
            if a.entityChanges.count != b.entityChanges.count {
                pieces.append("entityChanges \(a.entityChanges.count) vs \(b.entityChanges.count)")
            }
            if let firstMismatch = zip(a.entityChanges, b.entityChanges).first(where: { $0.entity != $1.entity || $0.operation != $1.operation || $0.components != $1.components }) {
                pieces.append("first mismatch entity \(firstMismatch.0.entity.rawValue)")
            }
            return pieces.joined(separator: "; ")
        case (.some, .none):
            return "lhs delta present, rhs missing"
        case (.none, .some):
            return "rhs delta present, lhs missing"
        }
    }
}

// MARK: - Command Log Fixtures

/// JSON fixture describing a deterministic replay scenario. The declared `randomSeed` drives both
/// the `WorldState.Parameters` seed and the harness shuffler, keeping simulations reproducible.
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
        guard let url = locateResource(named: resource) else {
            throw RuntimeError("Missing command log resource: \(resource)")
        }
        let data = try Data(contentsOf: url)
        return try JSONDecoder().decode(RecordedCommandLog.self, from: data)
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

private extension RecordedCommandLog {
    static func locateResource(named resource: String) -> URL? {
        let bundle = Bundle.module
        // SwiftPM CLI keeps folder hierarchy, while Xcode flattens processed resources.
        // Try structured lookup first, then fall back to flattened naming to keep both paths working.
        if let url = bundle.url(
            forResource: resource,
            withExtension: "json",
            subdirectory: "command-logs"
        ) {
            return url
        }
        if let url = bundle.url(
            forResource: "command-logs/\(resource)",
            withExtension: "json"
        ) {
            return url
        }
        return bundle.url(forResource: resource, withExtension: "json")
    }
}

private extension PlayerCommand.Actions {
    mutating func insert(_ action: PlayerCommand.Actions) {
        self = PlayerCommand.Actions(rawValue: rawValue | action.rawValue)
    }
}

private enum RuntimeError: Error, CustomStringConvertible {
    case message(String)

    init(_ description: String) {
        self = .message(description)
    }

    var description: String {
        switch self {
        case let .message(message):
            return message
        }
    }
}
