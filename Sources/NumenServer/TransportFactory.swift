import Foundation
import Logging
import NumenCore
import NumenNetwork
import NumenNetworkVapor
import NumenRuntime

/// Creates and attaches network transports to a NumenEngine based on CLI options.
struct TransportFactory {
    private let logger: Logger

    init(logger: Logger = Logger(label: "NumenServer.TransportFactory")) {
        self.logger = logger
    }

    /// Creates transports for all configured endpoints and attaches them to the engine.
    /// Returns the created transports so they can be kept alive.
    @discardableResult
    func createAndAttachTransports(
        for options: ServerCLIOptions,
        configuration: EngineConfiguration,
        engine: NumenEngine
    ) async -> [NetworkTransport] {
        var transports: [NetworkTransport] = []

        // Create transport for commands endpoint
        if let endpoint = options.commandsEndpoint ?? configuration.networking.commandEndpoint {
            if let transport = await createTransport(for: endpoint, role: .commands) {
                await engine.attachTransport(transport, role: .commands)
                transports.append(transport)
                logger.info("Attached commands transport", metadata: [
                    "host": .string(endpoint.host),
                    "port": .stringConvertible(endpoint.port),
                    "transport": .string("\(endpoint.transport)")
                ])
            }
        }

        // Create transport for snapshots endpoint
        if let endpoint = options.snapshotsEndpoint ?? configuration.networking.snapshotEndpoint {
            if let transport = await createTransport(for: endpoint, role: .snapshots) {
                await engine.attachTransport(transport, role: .snapshots)
                transports.append(transport)
                logger.info("Attached snapshots transport", metadata: [
                    "host": .string(endpoint.host),
                    "port": .stringConvertible(endpoint.port),
                    "transport": .string("\(endpoint.transport)")
                ])
            }
        }

        // Create transport for time sync endpoint
        if let endpoint = options.timeSyncEndpoint ?? configuration.networking.timeSyncEndpoint {
            if let transport = await createTransport(for: endpoint, role: .timeSync) {
                await engine.attachTransport(transport, role: .timeSync)
                transports.append(transport)
                logger.info("Attached timeSync transport", metadata: [
                    "host": .string(endpoint.host),
                    "port": .stringConvertible(endpoint.port),
                    "transport": .string("\(endpoint.transport)")
                ])
            }
        }

        if transports.isEmpty {
            logger.notice("No network endpoints configured - server will run in local-only mode")
        }

        return transports
    }

    /// Creates a transport for a single endpoint based on its transport type.
    private func createTransport(
        for endpoint: NetworkEndpoint,
        role: NetworkConfiguration.EndpointRole
    ) async -> NetworkTransport? {
        switch endpoint.transport {
        case .webSocket:
            return createWebSocketTransport(for: endpoint, role: role)

        case .udp, .tcp:
            logger.warning("UDP/TCP transports not yet implemented", metadata: [
                "transport": .string("\(endpoint.transport)"),
                "role": .string("\(role)")
            ])
            return nil

        case .localLoopback:
            logger.warning("LocalLoopback transport should use InProcessNetworkTransport for testing")
            return nil
        }
    }

    /// Creates a VaporWebSocketTransport in server mode.
    private func createWebSocketTransport(
        for endpoint: NetworkEndpoint,
        role: NetworkConfiguration.EndpointRole
    ) -> VaporWebSocketTransport {
        let config = NetworkTransportConfiguration(
            role: .host,
            localPeer: NetworkPeer(label: "server-\(role)")
        )

        let path = endpoint.path ?? "/ws"

        return VaporWebSocketTransport(
            configuration: config,
            mode: .server(host: endpoint.host, port: Int(endpoint.port), path: path)
        )
    }
}
