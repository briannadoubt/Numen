import Foundation
import Testing
import NIOCore
@testable import NumenNetworkVapor
@testable import NumenNetwork
import NumenCore

@Suite("VaporWebSocketTransport")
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
}

actor EventRecorder {
    private var events: [NetworkTransportEvent] = []

    func append(_ event: NetworkTransportEvent) {
        events.append(event)
    }

    func containsPacket(for channel: PacketHeader.Channel) -> Bool {
        for event in events {
            if case let .packetReceived(context) = event, context.packet.channel == channel {
                return true
            }
        }
        return false
    }
}
