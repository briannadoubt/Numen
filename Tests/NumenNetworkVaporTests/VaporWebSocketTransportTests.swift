import Foundation
import Testing
import NIOCore
@testable import NumenNetworkVapor
@testable import NumenNetwork
import NumenCore

@Suite("VaporWebSocketTransport", .timeLimit(.minutes(1)))
struct VaporWebSocketTransportTests {
    @Test func loopbackConnectsAndDeliversPackets() async throws {
        let loopback = LoopbackIO()

        let hostConfig = NetworkTransportConfiguration(role: .host, label: "host")
        let clientConfig = NetworkTransportConfiguration(role: .client, label: "client")

        let hostTransport = VaporWebSocketTransport(configuration: hostConfig, mode: .server(host: "localhost", port: 8080), io: loopback.io)
        let clientTransport = VaporWebSocketTransport(configuration: clientConfig, mode: .client(url: URL(string: "ws://localhost:8080")!), io: loopback.io)

        let recorder = EventRecorder()
        await hostTransport.setEventHandler { event in await recorder.append(event) }

        await hostTransport.connect()
        await clientTransport.connect()

        // Wait briefly for handlers to install
        try await Task.sleep(nanoseconds: 10_000_000)

        // Build a small time sync packet to exercise encoding/decoding
        let sample = LatencySample(
            localSentAt: .seconds(0),
            remoteReceivedAt: .seconds(1),
            remoteSentAt: .seconds(2),
            localReceivedAt: .seconds(3)
        )
        let timeSync = TimeSyncPacket(
            sequenceNumber: 1,
            tick: Tick(rawValue: 1),
            requestID: 1,
            sender: PlayerID(rawValue: 1),
            latencySample: sample
        )
        let payload = PacketBinaryCodec.Payload.timeSync(timeSync)
        let packet = try NetworkPacket(payload)

        try await clientTransport.send(packet)
        try await Task.sleep(nanoseconds: 10_000_000)

        #expect(await recorder.containsPacket(for: .timeSync))

        await clientTransport.disconnect()
        await hostTransport.disconnect()
    }

    @Test func socketHandlersDoNotKeepTransportAliveAfterDisconnect() async throws {
        let loopback = LoopbackIO()
        var transport: VaporWebSocketTransport? = VaporWebSocketTransport(
            configuration: NetworkTransportConfiguration(role: .host, label: "host"),
            mode: .server(host: "localhost", port: 8083),
            io: loopback.io
        )
        let witness = TransportWitness(transport)

        await transport?.connect()
        let clock = ContinuousClock()
        let connectDeadline = clock.now.advanced(by: .seconds(2))
        while await transport?.currentState().isConnected == false, clock.now < connectDeadline {
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(await transport?.currentState().isConnected == true)

        await transport?.disconnect()
        transport = nil
        let releaseDeadline = clock.now.advanced(by: .seconds(2))
        // The socket and its installed closures intentionally outlive the closed transport.
        while witness.transport != nil, clock.now < releaseDeadline {
            try await Task.sleep(for: .milliseconds(5))
        }
        withExtendedLifetime(loopback.hostSocket) {
            #expect(witness.transport == nil)
        }
    }

    @Test func tlsFailureSurfacesAsDisconnectedState() async throws {
        let loopback = LoopbackIO(failTLS: true)
        let security = VaporWebSocketSecurity(tls: VaporWebSocketTLSConfiguration(requiresTLS: true))

        let hostTransport = VaporWebSocketTransport(
            configuration: NetworkTransportConfiguration(role: .host, label: "host"),
            mode: .server(host: "localhost", port: 8081),
            security: security,
            io: loopback.io
        )

        let recorder = EventRecorder()
        await hostTransport.setEventHandler { event in await recorder.append(event) }

        await hostTransport.connect()
        try await Task.sleep(nanoseconds: 10_000_000)

        if case let .disconnected(reason?) = await recorder.lastState() {
            switch reason {
            case .tlsFailure:
                break
            default:
                Issue.record("Expected tlsFailure, got \(reason)")
            }
        } else {
            Issue.record("Transport did not transition to disconnected after TLS failure")
        }
    }

    @Test func authValidatorCanRejectConnection() async throws {
        enum AuthError: Error { case rejected }

        let loopback = LoopbackIO(authValidator: { _ in throw AuthError.rejected })
        let security = VaporWebSocketSecurity(authValidator: { metadata in
            if metadata.headers["Authorization"] == nil {
                throw AuthError.rejected
            }
        })

        let hostTransport = VaporWebSocketTransport(
            configuration: NetworkTransportConfiguration(role: .host, label: "host"),
            mode: .server(host: "localhost", port: 8082),
            security: security,
            io: loopback.io
        )

        let recorder = EventRecorder()
        await hostTransport.setEventHandler { event in await recorder.append(event) }

        await hostTransport.connect()

        // Wait for auth rejection to propagate - Linux CI needs more time
        var foundDisconnected = false
        for _ in 0..<20 {
            try await Task.sleep(nanoseconds: 10_000_000)
            if case .disconnected = await recorder.lastState() {
                foundDisconnected = true
                break
            }
        }

        if case let .disconnected(reason?) = await recorder.lastState() {
            switch reason {
            case .authenticationFailed:
                break
            default:
                Issue.record("Expected authenticationFailed, got \(reason)")
            }
        } else if !foundDisconnected {
            Issue.record("Transport did not transition to disconnected after auth rejection")
        }
    }
}

private final class TransportWitness {
    weak var transport: VaporWebSocketTransport?

    init(_ transport: VaporWebSocketTransport?) {
        self.transport = transport
    }
}

actor EventRecorder {
    private var events: [NetworkTransportEvent] = []
    private var states: [NetworkConnectionState] = []

    func append(_ event: NetworkTransportEvent) {
        events.append(event)
        if case let .stateChanged(state) = event {
            states.append(state)
        }
    }

    func containsPacket(for channel: PacketHeader.Channel) -> Bool {
        for event in events {
            if case let .packetReceived(context) = event, context.packet.channel == channel {
                return true
            }
        }
        return false
    }

    func lastState() -> NetworkConnectionState? {
        states.last
    }
}
