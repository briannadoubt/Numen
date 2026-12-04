import Foundation
import Testing
@testable import NumenNetworkVapor
@testable import NumenNetwork
import NumenCore

@Suite("VaporWebSocketTransport Integration", .serialized, .timeLimit(.minutes(1)))
struct VaporWebSocketIntegrationTests {
    @Test func roundTripsPacketsAcrossChannels() async throws {
        let port = try makeEphemeralPort()
        let io = makeTestIO()

        let hostTransport = VaporWebSocketTransport(
            configuration: .init(role: .host, label: "integration-host"),
            mode: .server(host: "127.0.0.1", port: port, path: "/ws"),
            io: io
        )
        let clientTransport = VaporWebSocketTransport(
            configuration: .init(role: .client, label: "integration-client"),
            mode: .client(url: URL(string: "ws://127.0.0.1:\(port)/ws")!),
            io: io
        )

        let hostRecorder = VaporTransportEventRecorder()
        let clientRecorder = VaporTransportEventRecorder()

        await hostTransport.setEventHandler { event in await hostRecorder.append(event) }
        await clientTransport.setEventHandler { event in await clientRecorder.append(event) }

        await hostTransport.connect()
        await clientTransport.connect()

        #expect(await hostRecorder.waitForConnected() != nil)
        #expect(await clientRecorder.waitForConnected() != nil)

        let commandPacket = integrationCommandPacket(tick: Tick(rawValue: 10))
        let snapshotPacket = integrationSnapshotPacket(tick: Tick(rawValue: 20))
        let deltaPacket = integrationDeltaPacket(baselineTick: Tick(rawValue: 19), deltaTick: Tick(rawValue: 20))
        let timeSyncPacket = integrationTimeSyncPacket(tick: Tick(rawValue: 30))

        try await clientTransport.send(try NetworkPacket(.commands(commandPacket)))
        try await hostTransport.send(try NetworkPacket(.snapshots(snapshotPacket)))
        try await hostTransport.send(try NetworkPacket(.deltas(deltaPacket)))
        try await clientTransport.send(try NetworkPacket(.timeSync(timeSyncPacket)))

        guard let receivedCommand = await hostRecorder.waitForPacket(channel: .commands, timeout: .seconds(2)) else {
            Issue.record("Host should receive command packet")
            return
        }
        guard let receivedSnapshot = await clientRecorder.waitForPacket(channel: .snapshots, timeout: .seconds(2)) else {
            Issue.record("Client should receive snapshot packet")
            return
        }
        guard let receivedDelta = await clientRecorder.waitForPacket(channel: .deltas, timeout: .seconds(2)) else {
            Issue.record("Client should receive delta packet")
            return
        }
        guard let receivedTimeSync = await hostRecorder.waitForPacket(channel: .timeSync, timeout: .seconds(2)) else {
            Issue.record("Host should receive time sync packet")
            return
        }

        if case let .commands(decoded) = try receivedCommand.packet.decode() {
            #expect(decoded.commands == commandPacket.commands)
            #expect(decoded.header.sequenceNumber == commandPacket.header.sequenceNumber)
        } else {
            Issue.record("Expected commands payload")
        }

        if case let .snapshots(decoded) = try receivedSnapshot.packet.decode() {
            #expect(decoded.snapshot == snapshotPacket.snapshot)
            #expect(decoded.header.tick == snapshotPacket.header.tick)
        } else {
            Issue.record("Expected snapshots payload")
        }

        if case let .deltas(decoded) = try receivedDelta.packet.decode() {
            #expect(decoded.delta == deltaPacket.delta)
            #expect(decoded.baselineTick == deltaPacket.baselineTick)
        } else {
            Issue.record("Expected deltas payload")
        }

        if case let .timeSync(decoded) = try receivedTimeSync.packet.decode() {
            #expect(decoded.latencySample == timeSyncPacket.latencySample)
            #expect(decoded.header.sequenceNumber == timeSyncPacket.header.sequenceNumber)
        } else {
            Issue.record("Expected time sync payload")
        }

        await clientTransport.disconnect()
        await hostTransport.disconnect()
    }

    @Test func disconnectAndReconnectEmitsStateChanges() async throws {
        let port = try makeEphemeralPort()
        let io = makeTestIO()

        let hostTransport = VaporWebSocketTransport(
            configuration: .init(role: .host, label: "integration-host"),
            mode: .server(host: "127.0.0.1", port: port, path: "/ws"),
            io: io
        )
        let clientTransport = VaporWebSocketTransport(
            configuration: .init(role: .client, label: "integration-client"),
            mode: .client(url: URL(string: "ws://127.0.0.1:\(port)/ws")!),
            io: io
        )

        let hostRecorder = VaporTransportEventRecorder()
        let clientRecorder = VaporTransportEventRecorder()

        await hostTransport.setEventHandler { event in await hostRecorder.append(event) }
        await clientTransport.setEventHandler { event in await clientRecorder.append(event) }

        await hostTransport.connect()
        await clientTransport.connect()

        #expect(await hostRecorder.waitForConnected() != nil)
        #expect(await clientRecorder.waitForConnected() != nil)

        await clientTransport.disconnect()

        #expect(await hostRecorder.waitForDisconnected(timeout: .seconds(2)) != nil)

        await clientTransport.connect()

        #expect(await hostRecorder.waitForConnected() != nil)
        #expect(await clientRecorder.waitForConnected() != nil)

        let hostStates = await hostRecorder.statesHistory()
        let clientStates = await clientRecorder.statesHistory()

        #expect(hostStates.contains(where: { if case .disconnected = $0 { return true } else { return false } }))
        #expect(hostStates.contains(where: { $0.isConnected }))
        #expect(clientStates.contains(where: { $0.isConnected }))

        await clientTransport.disconnect()
        await hostTransport.disconnect()
    }

    @Test func codecErrorSurfacesAsDisconnectedReason() async throws {
        let port = try makeEphemeralPort()
        let io = makeTestIO()

        let hostTransport = VaporWebSocketTransport(
            configuration: .init(role: .host, label: "integration-host"),
            mode: .server(host: "127.0.0.1", port: port, path: "/ws"),
            io: io
        )
        let clientTransport = VaporWebSocketTransport(
            configuration: .init(role: .client, label: "integration-client"),
            mode: .client(url: URL(string: "ws://127.0.0.1:\(port)/ws")!),
            io: io
        )

        let hostRecorder = VaporTransportEventRecorder()
        let clientRecorder = VaporTransportEventRecorder()

        await hostTransport.setEventHandler { event in await hostRecorder.append(event) }
        await clientTransport.setEventHandler { event in await clientRecorder.append(event) }

        await hostTransport.connect()
        await clientTransport.connect()

        #expect(await hostRecorder.waitForConnected() != nil)
        #expect(await clientRecorder.waitForConnected() != nil)

        // Send deliberately invalid bytes so the receiver triggers a codec error.
        let invalid = NetworkPacket(channel: .snapshots, payload: Data([0x01, 0x02, 0x03]))
        try await clientTransport.send(invalid)

        guard let disconnectedState = await hostRecorder.waitForDisconnected(timeout: .seconds(2)) else {
            Issue.record("Host should disconnect after codec failure")
            return
        }

        if case let .disconnected(reason) = disconnectedState {
            if case .codec = reason {
                // expected
            } else {
                Issue.record("Expected codec disconnect reason, got \(String(describing: reason))")
            }
        }

        await clientTransport.disconnect()
        await hostTransport.disconnect()
    }
}
