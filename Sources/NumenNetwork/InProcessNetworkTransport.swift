import Foundation
import NumenCore

/// Simple in-process transport that can simulate latency, jitter, packet drops,
/// bandwidth constraints, and ordering guarantees without touching sockets. It
/// mirrors the production `NetworkTransport` interface so runtime/integration
/// tests can deterministically exercise higher layers.
public actor InProcessNetworkTransport: DiagnosticsCapableNetworkTransport {
    public struct Behavior: Sendable, Equatable {
        public enum Ordering: Sendable, Equatable {
            case preserve
            case allowReordering
        }

        public var baseLatency: Duration
        public var jitter: Duration
        public var dropRate: Double
        public var bandwidthLimitBytesPerSecond: Double?
        public var ordering: Ordering
        public var randomSeed: UInt64

        public init(
            baseLatency: Duration = .zero,
            jitter: Duration = .zero,
            dropRate: Double = 0,
            bandwidthLimitBytesPerSecond: Double? = nil,
            ordering: Ordering = .preserve,
            randomSeed: UInt64 = 0
        ) {
            self.baseLatency = baseLatency
            self.jitter = jitter < .zero ? .zero : jitter
            self.dropRate = Behavior.clampProbability(dropRate)
            if let bandwidthLimitBytesPerSecond, bandwidthLimitBytesPerSecond > 0 {
                self.bandwidthLimitBytesPerSecond = bandwidthLimitBytesPerSecond
            } else {
                self.bandwidthLimitBytesPerSecond = nil
            }
            self.ordering = ordering
            self.randomSeed = randomSeed
        }

        private static func clampProbability(_ value: Double) -> Double {
            min(1.0, max(0.0, value))
        }
    }

    public typealias Diagnostics = TransportDiagnosticsSnapshot
    public typealias DiagnosticsEvent = TransportDiagnosticsEvent
    public typealias DiagnosticsEventHandler = TransportDiagnosticsHandler
    public typealias DropReason = TransportDiagnosticsEvent.DropReason

    public let configuration: NetworkTransportConfiguration
    public let behavior: Behavior

    private var state: NetworkConnectionState = .idle
    private var peer: InProcessNetworkTransport?
    private var eventHandler: NetworkTransportEventHandler?
    private var bufferedEvents: [NetworkTransportEvent] = []
    private var diagnosticsHandler: DiagnosticsEventHandler?
    private var diagnostics: Diagnostics = Diagnostics()
    private var rng: SeededRandomGenerator
    private let clock = ContinuousClock()
    private var nextBandwidthAvailableInstant: ContinuousClock.Instant?
    private var nextOrderedDeliveryInstant: ContinuousClock.Instant?
    private var pendingDeliveries: [UUID: Task<Void, Never>] = [:]
    private var pendingCancellationReasons: [UUID: DropReason] = [:]

    public init(configuration: NetworkTransportConfiguration, behavior: Behavior = .init()) {
        self.configuration = configuration
        self.behavior = behavior
        self.rng = SeededRandomGenerator(seed: behavior.randomSeed)
    }

    /// Creates two transports that are already paired with one another. Each
    /// caller is still responsible for setting an event handler and calling
    /// `connect()` to start the flow of state updates.
    public static func makePair(
        hostConfiguration: NetworkTransportConfiguration,
        clientConfiguration: NetworkTransportConfiguration,
        hostBehavior: Behavior = .init(),
        clientBehavior: Behavior = .init()
    ) async -> (host: InProcessNetworkTransport, client: InProcessNetworkTransport) {
        let host = InProcessNetworkTransport(configuration: hostConfiguration, behavior: hostBehavior)
        let client = InProcessNetworkTransport(configuration: clientConfiguration, behavior: clientBehavior)
        await host.attachPeer(client)
        await client.attachPeer(host)
        return (host, client)
    }

    @discardableResult
    public func attachPeer(_ peer: InProcessNetworkTransport) async -> Bool {
        guard self.peer !== peer else { return true }
        self.peer = peer
        return true
    }

    public func currentState() async -> NetworkConnectionState {
        state
    }

    public func setEventHandler(_ handler: @escaping NetworkTransportEventHandler) async {
        eventHandler = handler
        if !bufferedEvents.isEmpty {
            let events = bufferedEvents
            bufferedEvents.removeAll()
            for event in events {
                await handler(event)
            }
        }
    }

    public func setDiagnosticsHandler(_ handler: DiagnosticsEventHandler?) async {
        diagnosticsHandler = handler
    }

    public func diagnosticsSnapshot() async -> Diagnostics {
        diagnostics
    }

    public func connect() async {
        let canReconnect: Bool
        switch state {
        case .idle, .disconnected:
            canReconnect = true
        default:
            canReconnect = false
        }

        guard canReconnect else { return }
        await transition(to: .connecting)
        guard let peer else {
            await transition(to: .disconnected(reason: .peerUnavailable))
            return
        }
        await transition(to: .connected(peer: peer.configuration.localPeer))
    }

    public func disconnect(reason: NetworkTransportError?) async {
        switch state {
        case .disconnected where reason == nil:
            return
        default:
            await transition(to: .disconnecting(reason: reason))
            cancelPendingDeliveries(reason: .disconnected)
            await transition(to: .disconnected(reason: reason))
            if let peer {
                await peer.handleRemoteDisconnect(reason ?? .peerUnavailable)
            }
        }
    }

    public func send(_ packet: NetworkPacket) async throws {
        guard state.isConnected else {
            throw NetworkTransportError.notConnected
        }
        guard let peer else {
            throw NetworkTransportError.peerUnavailable
        }

        diagnostics.packetsSent += 1
        diagnostics.bytesSent += packet.byteCount

        let destination = peer
        let destinationPeer = destination.configuration.localPeer

        let baseline = clock.now
        let latencyDelay = behavior.latencyDelay(using: &rng)
        let bandwidthDelay = bandwidthDelay(for: packet.byteCount, baseline: baseline)
        diagnostics.lastLatency = latencyDelay
        diagnostics.lastBandwidthDelay = bandwidthDelay
        diagnostics.inFlightPackets += 1

        let combinedDelay = latencyDelay + bandwidthDelay
        let totalDelay: Duration
        switch behavior.ordering {
        case .preserve:
            totalDelay = orderedDelay(from: baseline, combinedDelay: combinedDelay)
        case .allowReordering:
            totalDelay = combinedDelay
        }

        await emitDiagnostics(
            .scheduled(
                peer: destinationPeer,
                channel: packet.channel,
                delay: totalDelay,
                byteCount: packet.byteCount
            )
        )

        if behavior.shouldDrop(using: &rng) {
            diagnostics.packetsDropped += 1
            diagnostics.inFlightPackets = max(0, diagnostics.inFlightPackets - 1)
            await emitDiagnostics(.dropped(peer: destinationPeer, channel: packet.channel, reason: .simulatedLoss))
            return
        }

        scheduleDelivery(
            packet: packet,
            to: destination,
            destinationPeer: destinationPeer,
            delay: totalDelay,
            latency: latencyDelay
        )
    }

    /// Allows tests to feed deterministic latency measurements into the
    /// runtime without crafting transport-specific time sync packets.
    public func emitLatencySample(_ sample: LatencySample) async throws {
        do {
            _ = try sample.validate()
        } catch let error as PacketValidationError {
            throw NetworkTransportError.validation(error)
        }

        guard let peer else {
            throw NetworkTransportError.peerUnavailable
        }

        await publish(.latencySample(.init(peer: peer.configuration.localPeer, sample: sample)))
    }

    private func receive(_ packet: NetworkPacket, from sender: NetworkPeer) async {
        guard state.isConnected else { return }
        await publish(.packetReceived(.init(packet: packet, remotePeer: sender)))
    }

    private func handleRemoteDisconnect(_ reason: NetworkTransportError) async {
        cancelPendingDeliveries(reason: .peerUnavailable)
        switch state {
        case .disconnecting, .disconnected:
            return
        default:
            await transition(to: .disconnecting(reason: reason))
            await transition(to: .disconnected(reason: reason))
        }
    }

    private func transition(to newState: NetworkConnectionState) async {
        state = newState
        await publish(.stateChanged(newState))
    }

    private func publish(_ event: NetworkTransportEvent) async {
        if let handler = eventHandler {
            await handler(event)
        } else {
            bufferedEvents.append(event)
        }
    }

    private func bandwidthDelay(for byteCount: Int, baseline: ContinuousClock.Instant) -> Duration {
        guard let bytesPerSecond = behavior.bandwidthLimitBytesPerSecond, bytesPerSecond > 0 else {
            return .zero
        }

        let serializationDuration = Duration.seconds(Double(byteCount) / bytesPerSecond)
        let earliestStart: ContinuousClock.Instant
        if let next = nextBandwidthAvailableInstant, next > baseline {
            earliestStart = next
        } else {
            earliestStart = baseline
        }

        let finishInstant = earliestStart.advanced(by: serializationDuration)
        nextBandwidthAvailableInstant = finishInstant
        return baseline.duration(to: finishInstant)
    }

    private func orderedDelay(from baseline: ContinuousClock.Instant, combinedDelay: Duration) -> Duration {
        let arrivalWithoutOrdering = baseline.advanced(by: combinedDelay)
        let epsilon = Duration.nanoseconds(1)
        let target: ContinuousClock.Instant
        if let nextInstant = nextOrderedDeliveryInstant, nextInstant > arrivalWithoutOrdering {
            let adjusted = nextInstant.advanced(by: epsilon)
            nextOrderedDeliveryInstant = adjusted
            target = adjusted
        } else {
            let adjusted = arrivalWithoutOrdering
            nextOrderedDeliveryInstant = adjusted
            target = adjusted
        }
        return baseline.duration(to: target)
    }

    private func scheduleDelivery(
        packet: NetworkPacket,
        to destination: InProcessNetworkTransport,
        destinationPeer: NetworkPeer,
        delay: Duration,
        latency: Duration
    ) {
        let clock = self.clock
        let identifier = UUID()
        let sender = configuration.localPeer
        let task: Task<Void, Never> = Task(priority: .userInitiated) { [weak self, destination, packet, destinationPeer, latency, sender, delay, clock] in
            if delay > .zero {
                let deadline = clock.now.advanced(by: delay)
                do {
                    try await clock.sleep(until: deadline)
                } catch {
                    await self?.handleDeliveryCancellation(
                        from: identifier,
                        packet: packet,
                        destinationPeer: destinationPeer
                    )
                    return
                }

                // Guard against platforms that may resume early by sleeping any remaining span.
                let remaining = clock.now.duration(to: deadline)
                if remaining > .milliseconds(1) {
                    do {
                        try await Task.sleep(nanoseconds: remaining.nanosecondsClamped)
                    } catch {
                        await self?.handleDeliveryCancellation(
                            from: identifier,
                            packet: packet,
                            destinationPeer: destinationPeer
                        )
                        return
                    }
                }
            }

            if Task.isCancelled {
                await self?.handleDeliveryCancellation(
                    from: identifier,
                    packet: packet,
                    destinationPeer: destinationPeer
                )
                return
            }

            await destination.receive(packet, from: sender)
            await self?.handleDeliveryCompletion(
                from: identifier,
                packet: packet,
                destinationPeer: destinationPeer,
                latency: latency
            )
        }

        pendingDeliveries[identifier] = task
    }

    private func handleDeliveryCompletion(
        from identifier: UUID,
        packet: NetworkPacket,
        destinationPeer: NetworkPeer,
        latency: Duration
    ) async {
        pendingDeliveries[identifier] = nil
        pendingCancellationReasons.removeValue(forKey: identifier)
        diagnostics.packetsDelivered += 1
        diagnostics.bytesDelivered += packet.byteCount
        diagnostics.inFlightPackets = max(0, diagnostics.inFlightPackets - 1)
        await emitDiagnostics(
            .delivered(peer: destinationPeer, channel: packet.channel, latency: latency, byteCount: packet.byteCount)
        )
    }

    private func handleDeliveryCancellation(
        from identifier: UUID,
        packet: NetworkPacket,
        destinationPeer: NetworkPeer
    ) async {
        pendingDeliveries[identifier] = nil
        let reason = pendingCancellationReasons.removeValue(forKey: identifier) ?? .disconnected
        diagnostics.packetsDropped += 1
        diagnostics.inFlightPackets = max(0, diagnostics.inFlightPackets - 1)
        await emitDiagnostics(.dropped(peer: destinationPeer, channel: packet.channel, reason: reason))
        if pendingDeliveries.isEmpty {
            resetSchedulingDelays()
        }
    }

    private func cancelPendingDeliveries(reason: DropReason) {
        guard !pendingDeliveries.isEmpty else { return }
        for (identifier, task) in pendingDeliveries {
            pendingCancellationReasons[identifier] = reason
            task.cancel()
        }
        resetSchedulingDelays()
    }

    private func resetSchedulingDelays() {
        nextBandwidthAvailableInstant = nil
        nextOrderedDeliveryInstant = nil
    }

    private func emitDiagnostics(_ event: DiagnosticsEvent) async {
        guard let handler = diagnosticsHandler else { return }
        await handler(event)
    }
}

private extension InProcessNetworkTransport.Behavior {
    func shouldDrop(using rng: inout SeededRandomGenerator) -> Bool {
        guard dropRate > 0 else { return false }
        return rng.nextFraction() < dropRate
    }

    func latencyDelay(using rng: inout SeededRandomGenerator) -> Duration {
        let jitterOffset = self.jitterOffset(using: &rng)
        let candidate = baseLatency + jitterOffset
        return candidate >= .zero ? candidate : .zero
    }

    private func jitterOffset(using rng: inout SeededRandomGenerator) -> Duration {
        guard jitter > .zero else { return .zero }
        let amplitude = jitter.secondsDouble
        guard amplitude > 0 else { return .zero }
        let delta = (rng.nextFraction() * 2.0) - 1.0
        return Duration.seconds(delta * amplitude)
    }
}

private struct SeededRandomGenerator: RandomNumberGenerator, Sendable {
    private var state: UInt64

    init(seed: UInt64) {
        self.state = seed == 0 ? 0x1234_5678_9abc_def0 : seed
    }

    mutating func next() -> UInt64 {
        state = state &* 6364136223846793005 &+ 1
        return state
    }

    mutating func nextFraction() -> Double {
        Double(next()) / Double(UInt64.max)
    }
}

private extension Duration {
    var nanosecondsClamped: UInt64 {
        let ns = secondsDouble * 1_000_000_000
        if ns <= 0 { return 0 }
        if ns >= Double(UInt64.max) { return UInt64.max }
        return UInt64(ns.rounded())
    }
}

private extension Duration {
    static func seconds(_ value: Double) -> Duration {
        let nanosecondsPerSecond: Double = 1_000_000_000
        let totalNanoseconds = value * nanosecondsPerSecond
        return .nanoseconds(Int64(totalNanoseconds))
    }

    var secondsDouble: Double {
        let components = self.components
        let attosecondsPerSecond: Double = 1_000_000_000_000_000_000
        return Double(components.seconds) + Double(components.attoseconds) / attosecondsPerSecond
    }
}
