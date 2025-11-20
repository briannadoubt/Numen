import NumenCore
import Testing
@testable import NumenNetwork

@Test func commandPacketValidationCatchesMismatches() async throws {
    let tick = Tick(rawValue: 120)
    let sender = PlayerID(rawValue: 7)
    let prediction = PredictionWindow(
        lastAuthoritativeTick: Tick(rawValue: tick.rawValue - 2),
        predictedTick: tick,
        predictionHorizon: 4,
        rollbackAllowance: 1
    )
    let knownPlayers: Set<PlayerID> = [sender, PlayerID(rawValue: 8)]

    let command = PlayerCommand(
        playerID: sender,
        tick: tick,
        issuedAt: SimTime.seconds(0.25)
    )

    let packet = CommandPacket(
        tick: tick,
        sequenceNumber: 1,
        sender: sender,
        commands: [command],
        predictionWindow: prediction
    )

    _ = try packet.validate(knownPlayers: knownPlayers)

    var mismatchedTick = packet
    mismatchedTick.commands[0].tick = tick.advanced(by: 1)
    do {
        _ = try mismatchedTick.validate(knownPlayers: knownPlayers)
        Issue.record("Expected tick mismatch to trigger validation failure")
    } catch let error as PacketValidationError {
        guard case let .inconsistentPayload(message) = error else {
            Issue.record("Unexpected error: \(error)")
            return
        }
        #expect(message.contains("command tick"))
    }

    var mismatchedPlayer = packet
    mismatchedPlayer.commands[0].playerID = PlayerID(rawValue: 8)
    do {
        _ = try mismatchedPlayer.validate(knownPlayers: knownPlayers)
        Issue.record("Expected player mismatch to trigger validation failure")
    } catch let error as PacketValidationError {
        guard case let .inconsistentPayload(message) = error else {
            Issue.record("Unexpected error: \(error)")
            return
        }
        #expect(message.contains("differs from sender"))
    }
}

@Test func snapshotPacketValidationGuardsAcknowledgements() async throws {
    let tick = Tick(rawValue: 60)
    let snapshot = makeSnapshot(tick: tick)
    let packet = SnapshotPacket(
        snapshot: snapshot,
        sequenceNumber: 10,
        authoritativePeer: PlayerID(rawValue: 1),
        acknowledgedCommandTick: Tick(rawValue: tick.rawValue - 1)
    )

    _ = try packet.validate()

    var invalidAck = packet
    invalidAck.acknowledgedCommandTick = tick.advanced(by: 1)
    do {
        _ = try invalidAck.validate()
        Issue.record("Expected acknowledged tick check to trigger")
    } catch let error as PacketValidationError {
        guard case let .inconsistentPayload(message) = error else {
            Issue.record("Unexpected error: \(error)")
            return
        }
        #expect(message.contains("acknowledged command tick"))
    }
}

@Test func deltaPacketValidationRequiresChanges() async throws {
    let baseline = Tick(rawValue: 90)
    let delta = makeDelta(tick: baseline.advanced(by: 3))
    let packet = DeltaPacket(
        delta: delta,
        baselineTick: baseline,
        sequenceNumber: 3,
        predictionWindow: PredictionWindow(
            lastAuthoritativeTick: baseline,
            predictedTick: delta.tick,
            predictionHorizon: 3,
            rollbackAllowance: 1
        )
    )

    _ = try packet.validate()

    var emptyChanges = packet
    emptyChanges.delta = DeltaUpdate(
        tick: packet.header.tick,
        timestamp: SimTime.seconds(1.5),
        version: packet.delta.version,
        entityChanges: []
    )

    do {
        _ = try emptyChanges.validate()
        Issue.record("Expected empty delta changes to fail validation")
    } catch let error as PacketValidationError {
        guard case let .emptyPayload(field) = error else {
            Issue.record("Unexpected error: \(error)")
            return
        }
        #expect(field.contains("delta entity changes"))
    }

    var invalidBaseline = packet
    invalidBaseline.baselineTick = packet.header.tick
    do {
        _ = try invalidBaseline.validate()
        Issue.record("Expected baseline >= delta tick to fail validation")
    } catch let error as PacketValidationError {
        guard case let .inconsistentPayload(message) = error else {
            Issue.record("Unexpected error: \(error)")
            return
        }
        #expect(message.contains("baseline tick"))
    }
}

@Test func timeSyncPacketValidationChecksLatencySamples() async throws {
    let sample = makeLatencySample()
    let packet = TimeSyncPacket(
        sequenceNumber: 5,
        tick: Tick(rawValue: 200),
        requestID: 1,
        sender: PlayerID(rawValue: 2),
        latencySample: sample
    )

    _ = try packet.validate()

    var zeroRequest = packet
    zeroRequest.requestID = 0
    do {
        _ = try zeroRequest.validate()
        Issue.record("Expected zero request ID to be rejected")
    } catch let error as PacketValidationError {
        guard case let .inconsistentPayload(message) = error else {
            Issue.record("Unexpected error: \(error)")
            return
        }
        #expect(message.contains("request identifier"))
    }

    var invalidSample = packet
    invalidSample.latencySample = LatencySample(
        localSentAt: SimTime.seconds(1.0),
        remoteReceivedAt: SimTime.seconds(1.5),
        remoteSentAt: SimTime.seconds(1.25),
        localReceivedAt: SimTime.seconds(2.0)
    )

    do {
        _ = try invalidSample.validate()
        Issue.record("Expected latency sample ordering check to fail")
    } catch let error as PacketValidationError {
        #expect(error == .inconsistentLatencySample)
    }
}

// MARK: - Helpers

private func makeSnapshot(tick: Tick) -> WorldSnapshot {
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

private func makeDelta(tick: Tick) -> DeltaUpdate {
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

private func makeLatencySample() -> LatencySample {
    LatencySample(
        localSentAt: SimTime.seconds(1.0),
        remoteReceivedAt: SimTime.seconds(1.05),
        remoteSentAt: SimTime.seconds(1.06),
        localReceivedAt: SimTime.seconds(1.12)
    )
}
