import Foundation
import Vapor
import NIOCore
import NIOPosix
@testable import NumenNetwork
@testable import NumenNetworkVapor
import NumenCore

/// Builds a `VaporWebSocketTransport.IO` configured for tests so callers can inject
/// middleware and additional routing without modifying the production transport.
func makeTestIO(
    middleware: [Middleware] = [],
    configure: @Sendable @escaping (Application) -> Void = { _ in }
) -> IO {
    IO(
        connectClient: IO.live.connectClient,
        startServer: { app, host, port, path, security, onConnect in
            app.environment.arguments = ["vapor"]
            middleware.forEach { app.middleware.use($0) }
            configure(app)
            return try await IO.live.startServer(app, host, port, path, security, onConnect)
        }
    )
}

/// Allocates an ephemeral localhost TCP port using NIO so tests avoid collisions in CI.
func makeEphemeralPort() throws -> Int {
    let group = MultiThreadedEventLoopGroup(numberOfThreads: 1)
    defer { try? group.syncShutdownGracefully() }

    let channel = try ServerBootstrap(group: group)
        .serverChannelOption(ChannelOptions.backlog, value: 1)
        .childChannelInitializer { _ in group.next().makeSucceededFuture(()) }
        .bind(host: "127.0.0.1", port: 0)
        .wait()

    let port = channel.localAddress?.port ?? 0
    try channel.close().wait()
    return port
}

/// Records transport events and exposes helpers to wait for specific packets or states.
actor VaporTransportEventRecorder {
    private var events: [NetworkTransportEvent] = []
    private var states: [NetworkConnectionState] = []

    func append(_ event: NetworkTransportEvent) {
        events.append(event)
        if case let .stateChanged(state) = event {
            states.append(state)
        }
    }

    func waitForState(
        where predicate: @escaping (NetworkConnectionState) -> Bool,
        timeout: Duration = .seconds(2)
    ) async -> NetworkConnectionState? {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        while clock.now < deadline {
            if let match = states.last(where: predicate) {
                return match
            }
            try? await Task.sleep(nanoseconds: 1_000_000)
        }
        return states.last(where: predicate)
    }

    func waitForConnected(timeout: Duration = .seconds(2)) async -> NetworkConnectionState? {
        await waitForState(where: { $0.isConnected }, timeout: timeout)
    }

    func waitForDisconnected(timeout: Duration = .seconds(2)) async -> NetworkConnectionState? {
        await waitForState(
            where: {
                if case .disconnected = $0 { return true }
                return false
            },
            timeout: timeout
        )
    }

    func waitForPacket(
        channel: PacketHeader.Channel,
        timeout: Duration = .seconds(2)
    ) async -> NetworkPacketContext? {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        while clock.now < deadline {
            if let context = packet(for: channel) {
                return context
            }
            try? await Task.sleep(nanoseconds: 1_000_000)
        }
        return packet(for: channel)
    }

    func statesHistory() -> [NetworkConnectionState] { states }

    func lastDisconnectedReason() -> NetworkTransportError? {
        for state in states.reversed() {
            if case let .disconnected(reason) = state {
                return reason
            }
        }
        return nil
    }

    private func packet(for channel: PacketHeader.Channel) -> NetworkPacketContext? {
        for event in events {
            if case let .packetReceived(context) = event, context.packet.channel == channel {
                return context
            }
        }
        return nil
    }
}

// MARK: - Packet fixtures

func integrationSnapshot(tick: Tick) -> WorldSnapshot {
    let entity = WorldSnapshot.EntityState(
        entity: EntityID(rawValue: 7),
        components: [
            WorldSnapshot.ComponentState(
                identifier: ComponentIdentifier(rawValue: "transform"),
                payload: .init(bytes: [1, 2, 3])
            ),
            WorldSnapshot.ComponentState(
                identifier: ComponentIdentifier(rawValue: "physics"),
                payload: .init(bytes: [4, 5, 6])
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

func integrationDelta(baselineTick: Tick, deltaTick: Tick) -> DeltaUpdate {
    let change = DeltaUpdate.EntityChange(
        entity: EntityID(rawValue: 7),
        operation: .upsert,
        components: [
            WorldSnapshot.ComponentState(
                identifier: ComponentIdentifier(rawValue: "transform"),
                payload: .init(bytes: [9, 9, 9])
            )
        ]
    )

    return DeltaUpdate(
        tick: deltaTick,
        timestamp: SimTime.seconds(0.6),
        version: WorldSnapshot.initialVersion,
        entityChanges: [change],
        compressionHint: .passthrough
    )
}

func integrationCommandPacket(tick: Tick) -> CommandPacket {
    let playerID = PlayerID(rawValue: 11)
    let command = PlayerCommand(
        playerID: playerID,
        tick: tick,
        issuedAt: SimTime.seconds(0.1),
        movement: .init(x: 0.5, y: 0.1),
        look: .init(x: 0.25, y: 0.2),
        actions: [.primaryFire, .jump]
    )

    return CommandPacket(
        tick: tick,
        sequenceNumber: 2,
        sender: playerID,
        commands: [command],
        predictionWindow: PredictionWindow(
            lastAuthoritativeTick: tick,
            predictedTick: tick,
            predictionHorizon: 2,
            rollbackAllowance: 1
        )
    )
}

func integrationSnapshotPacket(tick: Tick) -> SnapshotPacket {
    SnapshotPacket(
        snapshot: integrationSnapshot(tick: tick),
        sequenceNumber: 3,
        authoritativePeer: PlayerID(rawValue: 1),
        acknowledgedCommandTick: Tick(rawValue: tick.rawValue - 1)
    )
}

func integrationDeltaPacket(baselineTick: Tick, deltaTick: Tick) -> DeltaPacket {
    DeltaPacket(
        delta: integrationDelta(baselineTick: baselineTick, deltaTick: deltaTick),
        baselineTick: baselineTick,
        sequenceNumber: 4
    )
}

func integrationTimeSyncPacket(tick: Tick) -> TimeSyncPacket {
    let sample = LatencySample(
        localSentAt: .seconds(0),
        remoteReceivedAt: .seconds(1),
        remoteSentAt: .seconds(1.5),
        localReceivedAt: .seconds(2)
    )
    return TimeSyncPacket(
        sequenceNumber: 5,
        tick: tick,
        requestID: 9,
        sender: PlayerID(rawValue: 2),
        latencySample: sample
    )
}
