import Foundation
import NumenCore
import NumenNetwork
import Testing
@testable import NumenRuntime

private struct SessionRejectingAuthenticator: PlayerSessionAuthenticator {
    func authenticate(peer: NetworkPeer, claimedPlayerUUID: UUID?) -> PlayerSessionAuthenticatorResult {
        .rejected(reason: "rejected for testing")
    }
}

@Test func sessionManagerEnforcesOrderingAndRateLimit() async throws {
    let config = NetworkConfiguration.SessionRoutingConfiguration(maxCommandsPerTick: 2, idleTimeoutSeconds: 60)
    var manager = SessionManager(configuration: config)
    let now = ContinuousClock().now

    let peerA = NetworkPeer(id: NetworkPeerID(rawValue: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!), label: "peer-a")
    let peerB = NetworkPeer(id: NetworkPeerID(rawValue: UUID(uuidString: "00000000-0000-0000-0000-000000000002")!), label: "peer-b")

    _ = manager.registerConnection(peer: peerA, now: now)
    _ = manager.registerConnection(peer: peerB, now: now)

    let authA = manager.ensureAuthenticated(
        peer: peerA,
        claimedPlayerUUID: peerA.id.rawValue,
        resolvePlayerID: { _ in PlayerID(rawValue: 1) },
        now: now
    )
    let authB = manager.ensureAuthenticated(
        peer: peerB,
        claimedPlayerUUID: peerB.id.rawValue,
        resolvePlayerID: { _ in PlayerID(rawValue: 2) },
        now: now
    )

    #expect(authA.accepted)
    #expect(authB.accepted)

    let cmdA1 = PlayerCommand(playerID: PlayerID(rawValue: 1), tick: Tick(rawValue: 1), issuedAt: .zero)
    let cmdA2 = PlayerCommand(playerID: PlayerID(rawValue: 1), tick: Tick(rawValue: 2), issuedAt: .zero)
    let cmdA3 = PlayerCommand(playerID: PlayerID(rawValue: 1), tick: Tick(rawValue: 3), issuedAt: .zero)
    let cmdB1 = PlayerCommand(playerID: PlayerID(rawValue: 2), tick: Tick(rawValue: 1), issuedAt: .zero)

    _ = manager.enqueueCommands(from: peerA, sequence: 2, acknowledgedSequence: 0, acknowledgementMask: 0, commands: [cmdA2], now: now)
    _ = manager.enqueueCommands(from: peerA, sequence: 1, acknowledgedSequence: 0, acknowledgementMask: 0, commands: [cmdA1], now: now)
    _ = manager.enqueueCommands(from: peerA, sequence: 3, acknowledgedSequence: 0, acknowledgementMask: 0, commands: [cmdA3], now: now)
    _ = manager.enqueueCommands(from: peerB, sequence: 1, acknowledgedSequence: 0, acknowledgementMask: 0, commands: [cmdB1], now: now)

    let drained = manager.drainCommands(upTo: Tick(rawValue: 5), now: now)
    #expect(drained.events.isEmpty)
    #expect(drained.commands.map { $0.tick.rawValue } == [1, 2, 1])

    let secondDrain = manager.drainCommands(upTo: Tick(rawValue: 5), now: now)
    #expect(secondDrain.commands.map { $0.tick.rawValue } == [3])
}

@Test func sessionManagerTimesOutIdleSessions() async throws {
    let config = NetworkConfiguration.SessionRoutingConfiguration(maxCommandsPerTick: 4, idleTimeoutSeconds: 0.01)
    var manager = SessionManager(configuration: config)
    let clock = ContinuousClock()
    let now = clock.now

    let peer = NetworkPeer(id: NetworkPeerID(rawValue: UUID(uuidString: "00000000-0000-0000-0000-00000000000A")!), label: "peer-timeout")
    _ = manager.registerConnection(peer: peer, now: now)
    _ = manager.ensureAuthenticated(
        peer: peer,
        claimedPlayerUUID: peer.id.rawValue,
        resolvePlayerID: { _ in PlayerID(rawValue: 3) },
        now: now
    )

    let later = now + .seconds(2)
    let events = manager.expireIdle(now: later)
    #expect(events.contains { if case .timedOut = $0 { return true } else { return false } })
    #expect(events.contains { if case .disconnected = $0 { return true } else { return false } })
    let followUp = manager.drainCommands(upTo: Tick(rawValue: 10), now: later)
    #expect(followUp.commands.isEmpty)
}

@Test func sessionManagerTimesOutIdleJoiningSessions() async throws {
    let config = NetworkConfiguration.SessionRoutingConfiguration(maxCommandsPerTick: 4, idleTimeoutSeconds: 0.01)
    var manager = SessionManager(configuration: config)
    let clock = ContinuousClock()
    let now = clock.now

    let peer = NetworkPeer(id: NetworkPeerID(rawValue: UUID(uuidString: "00000000-0000-0000-0000-0000000000AC")!), label: "peer-joining-timeout")
    _ = manager.registerConnection(peer: peer, now: now)

    let later = now + .seconds(2)
    let events = manager.expireIdle(now: later)
    #expect(events.contains { if case .timedOut = $0 { return true } else { return false } })
    #expect(events.contains { if case .disconnected = $0 { return true } else { return false } })
    #expect(manager.pendingSequences(for: peer.id).isEmpty)
}

@Test func drainingWithoutActivityDoesNotResetIdleTimer() async throws {
    let config = NetworkConfiguration.SessionRoutingConfiguration(maxCommandsPerTick: 4, idleTimeoutSeconds: 1)
    var manager = SessionManager(configuration: config)
    let clock = ContinuousClock()
    let now = clock.now

    let peer = NetworkPeer(id: NetworkPeerID(rawValue: UUID(uuidString: "00000000-0000-0000-0000-0000000000AB")!), label: "peer-drain")
    _ = manager.registerConnection(peer: peer, now: now)
    _ = manager.ensureAuthenticated(
        peer: peer,
        claimedPlayerUUID: peer.id.rawValue,
        resolvePlayerID: { _ in PlayerID(rawValue: 7) },
        now: now
    )

    // Drain periodically without any inbound commands; this should not refresh lastActivity.
    _ = manager.drainCommands(upTo: Tick(rawValue: 1), now: now + .milliseconds(300))
    _ = manager.drainCommands(upTo: Tick(rawValue: 2), now: now + .milliseconds(600))
    _ = manager.drainCommands(upTo: Tick(rawValue: 3), now: now + .milliseconds(900))

    let later = now + .seconds(2)
    let events = manager.expireIdle(now: later)
    #expect(events.contains { if case .timedOut = $0 { return true } else { return false } })
    #expect(events.contains { if case .disconnected = $0 { return true } else { return false } })
}

@Test func sessionManagerSurfacesAuthenticationFailures() async throws {
    let config = NetworkConfiguration.SessionRoutingConfiguration()
    var manager = SessionManager(configuration: config, authenticator: SessionRejectingAuthenticator())
    let now = ContinuousClock().now
    let peer = NetworkPeer(id: NetworkPeerID(rawValue: UUID(uuidString: "00000000-0000-0000-0000-0000000000FF")!), label: "peer-auth")

    _ = manager.registerConnection(peer: peer, now: now)
    let auth = manager.ensureAuthenticated(
        peer: peer,
        claimedPlayerUUID: peer.id.rawValue,
        resolvePlayerID: { _ in PlayerID(rawValue: 9) },
        now: now
    )

    #expect(auth.accepted == false)
    #expect(auth.events.contains { if case .authenticationFailed = $0 { return true } else { return false } })
    #expect(auth.events.contains { if case .disconnected = $0 { return true } else { return false } })
}

@Test func sessionManagerRejectsMismatchedCommandTicks() async throws {
    let config = NetworkConfiguration.SessionRoutingConfiguration()
    var manager = SessionManager(configuration: config)
    let now = ContinuousClock().now
    let peer = NetworkPeer(id: NetworkPeerID(rawValue: UUID(uuidString: "00000000-0000-0000-0000-0000000000EE")!), label: "peer-tick-mismatch")

    _ = manager.registerConnection(peer: peer, now: now)
    _ = manager.ensureAuthenticated(
        peer: peer,
        claimedPlayerUUID: peer.id.rawValue,
        resolvePlayerID: { _ in PlayerID(rawValue: 11) },
        now: now
    )

    let cmd1 = PlayerCommand(playerID: PlayerID(rawValue: 11), tick: Tick(rawValue: 1), issuedAt: .zero)
    let cmd2 = PlayerCommand(playerID: PlayerID(rawValue: 11), tick: Tick(rawValue: 5), issuedAt: .zero)

    let events = manager.enqueueCommands(
        from: peer,
        sequence: 1,
        acknowledgedSequence: 0,
        acknowledgementMask: 0,
        commands: [cmd1, cmd2],
        now: now
    )

    #expect(events.contains { if case .authenticationFailed = $0 { return true } else { return false } })
    #expect(events.contains { if case .disconnected = $0 { return true } else { return false } })
}
