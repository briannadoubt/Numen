import NumenCore
@testable import NumenNetwork

func makeSnapshot(tick: Tick) -> WorldSnapshot {
    let entity = WorldSnapshot.EntityState(
        entity: EntityID(rawValue: 1),
        components: [
            WorldSnapshot.ComponentState(
                identifier: ComponentIdentifier(rawValue: "transform"),
                payload: .init(bytes: [1, 2, 3])
            )
        ]
    )

    return WorldSnapshot(
        tick: tick,
        timestamp: SimTime.seconds(0.5),
        version: WorldSnapshot.initialVersion,
        entities: [entity]
    )
}

func makeDelta(tick: Tick) -> DeltaUpdate {
    let change = DeltaUpdate.EntityChange(
        entity: EntityID(rawValue: 1),
        operation: .upsert,
        components: [
            WorldSnapshot.ComponentState(
                identifier: ComponentIdentifier(rawValue: "transform"),
                payload: .init(bytes: [9, 9])
            )
        ]
    )

    return DeltaUpdate(
        tick: tick,
        timestamp: SimTime.seconds(0.75),
        version: WorldSnapshot.initialVersion,
        entityChanges: [change]
    )
}

func makeLatencySample() -> LatencySample {
    LatencySample(
        localSentAt: SimTime.seconds(1.0),
        remoteReceivedAt: SimTime.seconds(1.05),
        remoteSentAt: SimTime.seconds(1.06),
        localReceivedAt: SimTime.seconds(1.12)
    )
}

func makeCommandPacket(
    tick: Tick,
    sender: PlayerID = PlayerID(rawValue: 7),
    sequenceNumber: UInt32 = 1,
    commandCount: Int = 2
) -> CommandPacket {
    var commands: [PlayerCommand] = []
    commands.reserveCapacity(commandCount)
    for index in 0..<commandCount {
        commands.append(
            PlayerCommand(
                playerID: sender,
                tick: tick,
                issuedAt: SimTime.seconds(Double(index) * 0.01),
                movement: .init(x: Float(index), y: Float(index) * 0.5),
                look: .init(x: Float(index) * 0.25, y: Float(index) * 0.75),
                actions: index.isMultiple(of: 2) ? [.primaryFire] : [.primaryFire, .interact]
            )
        )
    }

    let lastAuthoritativeRaw = tick.rawValue >= 2 ? tick.rawValue - 2 : 0
    let lastAuthoritative = Tick(rawValue: lastAuthoritativeRaw)
    return CommandPacket(
        tick: tick,
        sequenceNumber: sequenceNumber,
        sender: sender,
        commands: commands,
        predictionWindow: PredictionWindow(
            lastAuthoritativeTick: lastAuthoritative,
            predictedTick: tick,
            predictionHorizon: 4,
            rollbackAllowance: 1
        )
    )
}

func makeSnapshotPacket(tick: Tick) -> SnapshotPacket {
    let acknowledgedRaw = tick.rawValue >= 1 ? tick.rawValue - 1 : 0
    let acknowledged = Tick(rawValue: acknowledgedRaw)
    return SnapshotPacket(
        snapshot: makeSnapshot(tick: tick),
        sequenceNumber: 10,
        authoritativePeer: PlayerID(rawValue: 1),
        acknowledgedCommandTick: acknowledged
    )
}

func makeDeltaPacket(tick: Tick, baseline: Tick) -> DeltaPacket {
    DeltaPacket(
        delta: makeDelta(tick: tick),
        baselineTick: baseline,
        sequenceNumber: 3,
        predictionWindow: PredictionWindow(
            lastAuthoritativeTick: baseline,
            predictedTick: tick,
            predictionHorizon: 3,
            rollbackAllowance: 1
        )
    )
}

func makeTimeSyncPacket(tick: Tick) -> TimeSyncPacket {
    TimeSyncPacket(
        sequenceNumber: 5,
        tick: tick,
        requestID: 42,
        sender: PlayerID(rawValue: 2),
        latencySample: makeLatencySample()
    )
}
