import Foundation
import NumenCore
import NumenNetwork

public protocol PlayerSessionAuthenticator: Sendable {
    func authenticate(peer: NetworkPeer, claimedPlayerUUID: UUID?) -> PlayerSessionAuthenticatorResult
}

public enum PlayerSessionAuthenticatorResult: Sendable, Equatable {
    case accepted(canonicalPlayerUUID: UUID)
    case rejected(reason: String)
}

public struct PassthroughSessionAuthenticator: PlayerSessionAuthenticator {
    public init() {}

    public func authenticate(peer: NetworkPeer, claimedPlayerUUID: UUID?) -> PlayerSessionAuthenticatorResult {
        .accepted(canonicalPlayerUUID: claimedPlayerUUID ?? peer.id.rawValue)
    }
}

public struct PlayerSession: Sendable, Equatable {
    public enum State: Sendable, Equatable {
        case joining
        case authenticated
        case disconnected(DisconnectReason)
    }

    public enum DisconnectReason: Sendable, Equatable {
        case transport(NetworkTransportError?)
        case timedOut
        case authenticationFailed(String)
        case remoteClosed
    }

    public var playerID: PlayerID?
    public var peer: NetworkPeer
    public var state: State
    public var lastActivity: ContinuousClock.Instant
    public var lastSequence: UInt32?
    public var acknowledgedSequence: UInt32?
    public var acknowledgementMask: UInt32?
    public var canonicalPlayerUUID: UUID?
}

enum SessionLifecycleEvent: Sendable, Equatable {
    case joined(PlayerSession)
    case authenticated(PlayerSession)
    case authenticationFailed(PlayerSession, String)
    case disconnected(PlayerSession)
    case timedOut(PlayerSession)
}

struct SessionManager {
    struct AuthenticationOutcome {
        var canonicalPlayerUUID: UUID?
        var playerID: PlayerID?
        var events: [SessionLifecycleEvent]
        var accepted: Bool
    }

    private struct SessionRecord {
        var peer: NetworkPeer
        var playerID: PlayerID?
        var canonicalPlayerUUID: UUID?
        var state: PlayerSession.State
        var lastActivity: ContinuousClock.Instant
        var lastSequence: UInt32?
        var acknowledgedSequence: UInt32?
        var acknowledgementMask: UInt32?
        var pending: [UInt32: [PlayerCommand]] = [:]
    }

    private var sessions: [NetworkPeerID: SessionRecord] = [:]
    private var authenticator: any PlayerSessionAuthenticator
    private let configuration: NetworkConfiguration.SessionRoutingConfiguration
    /// Throttle idle timeout checks to once per second instead of every tick
    private var idleCheckCounter: UInt64 = 0
    private let idleCheckIntervalTicks: UInt64 = 60  // ~1 second at 60Hz
    /// Cached sorted session keys to avoid sorting every tick
    private var sortedSessionKeys: [NetworkPeerID] = []
    private var sortedKeysNeedUpdate: Bool = true

    init(
        configuration: NetworkConfiguration.SessionRoutingConfiguration,
        authenticator: any PlayerSessionAuthenticator = PassthroughSessionAuthenticator()
    ) {
        self.configuration = configuration
        self.authenticator = authenticator
    }

    mutating func updateAuthenticator(_ authenticator: any PlayerSessionAuthenticator) {
        self.authenticator = authenticator
    }

    mutating func registerConnection(peer: NetworkPeer, now: ContinuousClock.Instant) -> SessionLifecycleEvent? {
        guard sessions[peer.id] == nil else { return nil }
        let record = SessionRecord(
            peer: peer,
            playerID: nil,
            canonicalPlayerUUID: nil,
            state: .joining,
            lastActivity: now,
            lastSequence: nil,
            acknowledgedSequence: nil,
            acknowledgementMask: nil
        )
        sessions[peer.id] = record
        sortedKeysNeedUpdate = true  // Mark for re-sort
        // Use the record directly to create snapshot - avoids force unwrap
        guard let session = snapshot(for: peer.id, using: record) else { return nil }
        return .joined(session)
    }

    mutating func recordDisconnect(
        peerID: NetworkPeerID,
        reason: PlayerSession.DisconnectReason,
        now: ContinuousClock.Instant
    ) -> SessionLifecycleEvent? {
        guard var record = sessions[peerID] else { return nil }
        record.state = .disconnected(reason)
        record.lastActivity = now
        record.pending.removeAll()
        // Create snapshot from record before removing from sessions
        guard let session = snapshot(for: peerID, using: record) else { return nil }
        sessions.removeValue(forKey: peerID)
        sortedKeysNeedUpdate = true  // Mark for re-sort
        return .disconnected(session)
    }

    mutating func ensureAuthenticated(
        peer: NetworkPeer,
        claimedPlayerUUID: UUID?,
        resolvePlayerID: (UUID) -> PlayerID,
        now: ContinuousClock.Instant
    ) -> AuthenticationOutcome {
        var events: [SessionLifecycleEvent] = []
        var record = sessions[peer.id] ?? SessionRecord(
            peer: peer,
            playerID: nil,
            canonicalPlayerUUID: nil,
            state: .joining,
            lastActivity: now,
            lastSequence: nil,
            acknowledgedSequence: nil,
            acknowledgementMask: nil
        )

        record.lastActivity = now

        switch record.state {
        case .authenticated:
            sessions[peer.id] = record
            return AuthenticationOutcome(
                canonicalPlayerUUID: record.canonicalPlayerUUID,
                playerID: record.playerID,
                events: events,
                accepted: true
            )
        case .joining:
            let result = authenticator.authenticate(peer: peer, claimedPlayerUUID: claimedPlayerUUID)
            switch result {
            case .accepted(let canonical):
                record.canonicalPlayerUUID = canonical
                record.playerID = resolvePlayerID(canonical)
                record.state = .authenticated
                sessions[peer.id] = record
                if let snapshot = snapshot(for: peer.id, using: record) {
                    events.append(.authenticated(snapshot))
                }
                return AuthenticationOutcome(
                    canonicalPlayerUUID: canonical,
                    playerID: record.playerID,
                    events: events,
                    accepted: true
                )
            case .rejected(let reason):
                record.state = .disconnected(.authenticationFailed(reason))
                sessions[peer.id] = record
                if let snapshot = snapshot(for: peer.id, using: record) {
                    events.append(.authenticationFailed(snapshot, reason))
                    events.append(.disconnected(snapshot))
                }
                sessions.removeValue(forKey: peer.id)
                sortedKeysNeedUpdate = true  // Mark for re-sort
                return AuthenticationOutcome(
                    canonicalPlayerUUID: nil,
                    playerID: nil,
                    events: events,
                    accepted: false
                )
            }
        case .disconnected:
            return AuthenticationOutcome(
                canonicalPlayerUUID: nil,
                playerID: nil,
                events: events,
                accepted: false
            )
        }
    }

    mutating func enqueueCommands(
        from peer: NetworkPeer,
        sequence: UInt32,
        acknowledgedSequence: UInt32,
        acknowledgementMask: UInt32,
        commands: [PlayerCommand],
        now: ContinuousClock.Instant
    ) -> [SessionLifecycleEvent] {
        var events: [SessionLifecycleEvent] = []
        guard !commands.isEmpty else { return events }
        guard var record = sessions[peer.id] else { return events }

        guard case .authenticated = record.state else { return events }
        // Safe: guard !commands.isEmpty above ensures first exists
        guard let firstCommand = commands.first else { return events }

        if record.playerID != firstCommand.playerID {
            let reason = "player mismatch"
            record.state = .disconnected(.authenticationFailed(reason))
            sessions[peer.id] = record
            if let snapshot = snapshot(for: peer.id, using: record) {
                events.append(.authenticationFailed(snapshot, reason))
                events.append(.disconnected(snapshot))
            }
            sessions.removeValue(forKey: peer.id)
            sortedKeysNeedUpdate = true  // Mark for re-sort
            return events
        }

        let expectedTick = firstCommand.tick
        let expectedPlayer = firstCommand.playerID
        let hasMismatchedTick = commands.contains { $0.tick != expectedTick }
        let hasMismatchedPlayer = commands.contains { $0.playerID != expectedPlayer }
        if hasMismatchedTick || hasMismatchedPlayer {
            let reason = hasMismatchedTick ? "command tick mismatch" : "command player mismatch"
            record.state = .disconnected(.authenticationFailed(reason))
            sessions[peer.id] = record
            if let snapshot = snapshot(for: peer.id, using: record) {
                events.append(.authenticationFailed(snapshot, reason))
                events.append(.disconnected(snapshot))
            }
            sessions.removeValue(forKey: peer.id)
            sortedKeysNeedUpdate = true  // Mark for re-sort
            return events
        }

        record.lastActivity = now
        record.lastSequence = sequence
        record.acknowledgedSequence = acknowledgedSequence
        record.acknowledgementMask = acknowledgementMask
        record.pending[sequence] = commands
        sessions[peer.id] = record
        return events
    }

    func pendingSequences(for peerID: NetworkPeerID) -> [UInt32] {
        guard let record = sessions[peerID] else { return [] }
        return record.pending.keys.sorted()
    }

    mutating func drainCommands(
        upTo tick: Tick,
        now: ContinuousClock.Instant
    ) -> (commands: [PlayerCommand], events: [SessionLifecycleEvent]) {
        var drained: [PlayerCommand] = []
        var events: [SessionLifecycleEvent] = []

        // Throttle idle timeout checks to ~once per second instead of every tick
        // This reduces O(n) session iteration from 60x/sec to 1x/sec
        idleCheckCounter &+= 1
        if idleCheckCounter >= idleCheckIntervalTicks {
            idleCheckCounter = 0
            events.append(contentsOf: expireIdle(now: now))
        }

        // Use cached sorted keys for deterministic command emission order across players.
        // Only re-sort when sessions change, not every tick.
        if sortedKeysNeedUpdate {
            sortedSessionKeys = sessions.keys.sorted { $0.rawValue.uuidString < $1.rawValue.uuidString }
            sortedKeysNeedUpdate = false
        }
        for key in sortedSessionKeys {
            guard var record = sessions[key] else { continue }
            guard case .authenticated = record.state else { continue }

            let sequences = record.pending.keys.sorted()
            var emitted = 0
            for sequence in sequences {
                guard let batch = record.pending[sequence], let firstTick = batch.first?.tick else {
                    record.pending.removeValue(forKey: sequence)
                    continue
                }

                guard firstTick <= tick else { continue }
                if emitted + batch.count > configuration.maxCommandsPerTick {
                    break
                }

                drained.append(contentsOf: batch)
                emitted += batch.count
                record.pending.removeValue(forKey: sequence)
            }

            sessions[key] = record
        }

        return (drained, events)
    }

    mutating func expireIdle(now: ContinuousClock.Instant) -> [SessionLifecycleEvent] {
        var events: [SessionLifecycleEvent] = []
        var removedAny = false
        for key in Array(sessions.keys) {
            guard let record = sessions[key] else { continue }
            if case .disconnected = record.state { continue }

            let delta = now - record.lastActivity
            let timeoutNanoseconds = Int64(configuration.idleTimeoutSeconds * 1_000_000_000)
            if timeoutNanoseconds > 0 && delta >= .nanoseconds(timeoutNanoseconds) {
                var updated = record
                updated.state = .disconnected(.timedOut)
                sessions[key] = updated
                if let snapshot = snapshot(for: key, using: updated) {
                    events.append(.timedOut(snapshot))
                    events.append(.disconnected(snapshot))
                }
                sessions.removeValue(forKey: key)
                removedAny = true
            }
        }
        if removedAny {
            sortedKeysNeedUpdate = true  // Mark for re-sort
        }
        return events
    }

    private func snapshot(for key: NetworkPeerID, using record: SessionRecord? = nil) -> PlayerSession? {
        guard let record = record ?? sessions[key] else { return nil }
        return PlayerSession(
            playerID: record.playerID,
            peer: record.peer,
            state: record.state,
            lastActivity: record.lastActivity,
            lastSequence: record.lastSequence,
            acknowledgedSequence: record.acknowledgedSequence,
            acknowledgementMask: record.acknowledgementMask,
            canonicalPlayerUUID: record.canonicalPlayerUUID
        )
    }
}

private extension Duration {
    var seconds: TimeInterval {
        TimeInterval(components.seconds) + TimeInterval(components.attoseconds) / 1_000_000_000_000_000_000
    }
}
