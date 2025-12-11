import Foundation
import Testing
@testable import NumenRuntime
import NumenCore
import NumenSimulation

@Suite("LagCompensationDebug")
struct LagCompensationDebugTests {

    // MARK: - LagCompensationDebugState Tests

    @Test("Default debug state is empty")
    func defaultDebugStateIsEmpty() {
        let state = LagCompensationDebugState.empty

        #expect(state.enabled == false)
        #expect(state.maxRewindTicks == 12)
        #expect(state.historyDepth == 0)
        #expect(state.lastHitInfo == nil)
        #expect(state.playerRewindStats.isEmpty)
    }

    @Test("Debug state stores configuration")
    func debugStateStoresConfiguration() {
        let state = LagCompensationDebugState(
            enabled: true,
            maxRewindTicks: 18,
            historyDepth: 10,
            historyCapacity: 18,
            availableTickRange: Tick(rawValue: 5)...Tick(rawValue: 14)
        )

        #expect(state.enabled == true)
        #expect(state.maxRewindTicks == 18)
        #expect(state.historyDepth == 10)
        #expect(state.historyCapacity == 18)
        #expect(state.availableTickRange?.lowerBound == Tick(rawValue: 5))
        #expect(state.availableTickRange?.upperBound == Tick(rawValue: 14))
    }

    // MARK: - HitDebugInfo Tests

    @Test("HitDebugInfo stores hit information")
    func hitDebugInfoStoresHitInfo() {
        let hitInfo = HitDebugInfo(
            shooterID: EntityID(rawValue: 1),
            targetID: EntityID(rawValue: 2),
            rewindTicks: 6,
            rewindMilliseconds: 100,
            historicalTick: Tick(rawValue: 94),
            currentTick: Tick(rawValue: 100),
            historicalPosition: SimVec3(x: 10, y: 0, z: 0),
            currentPosition: SimVec3(x: 12, y: 0, z: 0),
            rayOrigin: SimVec3.zero,
            rayDirection: SimVec3(x: 1, y: 0, z: 0),
            hitPoint: SimVec3(x: 10, y: 0, z: 0)
        )

        #expect(hitInfo.shooterID == EntityID(rawValue: 1))
        #expect(hitInfo.targetID == EntityID(rawValue: 2))
        #expect(hitInfo.rewindTicks == 6)
        #expect(hitInfo.rewindMilliseconds == 100)
        #expect(hitInfo.historicalTick == Tick(rawValue: 94))
        #expect(hitInfo.currentTick == Tick(rawValue: 100))
    }

    @Test("HitDebugInfo computes position delta")
    func hitDebugInfoComputesPositionDelta() {
        let hitInfo = HitDebugInfo(
            shooterID: EntityID(rawValue: 1),
            targetID: EntityID(rawValue: 2),
            rewindTicks: 6,
            rewindMilliseconds: 100,
            historicalTick: Tick(rawValue: 94),
            currentTick: Tick(rawValue: 100),
            historicalPosition: SimVec3(x: 10, y: 0, z: 0),
            currentPosition: SimVec3(x: 13, y: 4, z: 0),  // Moved 3 in x, 4 in y = 5 distance
            rayOrigin: SimVec3.zero,
            rayDirection: SimVec3(x: 1, y: 0, z: 0),
            hitPoint: SimVec3(x: 10, y: 0, z: 0)
        )

        let delta = hitInfo.positionDelta
        #expect(delta.x == 3)
        #expect(delta.y == 4)
        #expect(delta.z == 0)
        #expect(hitInfo.positionDeltaMagnitude == 5)
    }

    // MARK: - PlayerRewindStats Tests

    @Test("PlayerRewindStats stores player statistics")
    func playerRewindStatsStoresStats() {
        let stats = PlayerRewindStats(
            playerID: EntityID(rawValue: 42),
            averageRewindTicks: 5.5,
            maxRewindTicks: 10,
            hitCount: 20,
            maxRewindHitCount: 3,
            estimatedLatencyMs: 92
        )

        #expect(stats.playerID == EntityID(rawValue: 42))
        #expect(stats.averageRewindTicks == 5.5)
        #expect(stats.maxRewindTicks == 10)
        #expect(stats.hitCount == 20)
        #expect(stats.maxRewindHitCount == 3)
        #expect(stats.estimatedLatencyMs == 92)
        #expect(stats.id == EntityID(rawValue: 42))  // Identifiable conformance
    }

    // MARK: - LagCompensationDebugRecorder Tests

    @Test("Recorder starts disabled by default")
    func recorderStartsDisabled() async {
        let recorder = LagCompensationDebugRecorder()

        let isEnabled = await recorder.isEnabled()
        #expect(isEnabled == false)
    }

    @Test("Recorder can be enabled and disabled")
    func recorderCanBeEnabledAndDisabled() async {
        let recorder = LagCompensationDebugRecorder()

        await recorder.setEnabled(true)
        var isEnabled = await recorder.isEnabled()
        #expect(isEnabled == true)

        await recorder.setEnabled(false)
        isEnabled = await recorder.isEnabled()
        #expect(isEnabled == false)
    }

    @Test("Recorder records hits when enabled")
    func recorderRecordsHitsWhenEnabled() async {
        let recorder = LagCompensationDebugRecorder(enabled: true)

        let hitInfo = HitDebugInfo(
            shooterID: EntityID(rawValue: 1),
            targetID: EntityID(rawValue: 2),
            rewindTicks: 6,
            rewindMilliseconds: 100,
            historicalTick: Tick(rawValue: 94),
            currentTick: Tick(rawValue: 100),
            historicalPosition: SimVec3(x: 10, y: 0, z: 0),
            currentPosition: SimVec3(x: 12, y: 0, z: 0),
            rayOrigin: SimVec3.zero,
            rayDirection: SimVec3(x: 1, y: 0, z: 0),
            hitPoint: SimVec3(x: 10, y: 0, z: 0)
        )

        await recorder.recordHit(hitInfo)

        let state = await recorder.currentState()
        #expect(state.lastHitInfo != nil)
        #expect(state.lastHitInfo?.shooterID == EntityID(rawValue: 1))
        #expect(state.lastHitInfo?.targetID == EntityID(rawValue: 2))
        #expect(state.lastHitInfo?.rewindTicks == 6)
    }

    @Test("Recorder ignores hits when disabled")
    func recorderIgnoresHitsWhenDisabled() async {
        let recorder = LagCompensationDebugRecorder(enabled: false)

        let hitInfo = HitDebugInfo(
            shooterID: EntityID(rawValue: 1),
            targetID: EntityID(rawValue: 2),
            rewindTicks: 6,
            rewindMilliseconds: 100,
            historicalTick: Tick(rawValue: 94),
            currentTick: Tick(rawValue: 100),
            historicalPosition: SimVec3(x: 10, y: 0, z: 0),
            currentPosition: SimVec3(x: 12, y: 0, z: 0),
            rayOrigin: SimVec3.zero,
            rayDirection: SimVec3(x: 1, y: 0, z: 0),
            hitPoint: SimVec3(x: 10, y: 0, z: 0)
        )

        await recorder.recordHit(hitInfo)

        let state = await recorder.currentState()
        #expect(state.lastHitInfo == nil)
    }

    @Test("Recorder tracks player statistics")
    func recorderTracksPlayerStatistics() async {
        let recorder = LagCompensationDebugRecorder(enabled: true, maxRewindTicks: 12)

        let player1 = EntityID(rawValue: 1)
        let player2 = EntityID(rawValue: 2)

        // Player 1 fires 3 shots with rewind 4, 6, 8
        for rewind in [4, 6, 8] {
            await recorder.recordHit(makeHit(shooter: player1, rewindTicks: rewind))
        }

        // Player 2 fires 2 shots with rewind 10, 11 (near max)
        for rewind in [10, 11] {
            await recorder.recordHit(makeHit(shooter: player2, rewindTicks: rewind))
        }

        let state = await recorder.currentState()
        #expect(state.playerRewindStats.count == 2)

        let player1Stats = state.playerRewindStats.first { $0.playerID == player1 }
        #expect(player1Stats?.hitCount == 3)
        #expect(player1Stats?.maxRewindTicks == 8)
        #expect(player1Stats?.averageRewindTicks == 6)  // (4+6+8)/3

        let player2Stats = state.playerRewindStats.first { $0.playerID == player2 }
        #expect(player2Stats?.hitCount == 2)
        #expect(player2Stats?.maxRewindTicks == 11)
        #expect(player2Stats?.maxRewindHitCount == 1)  // Only 11 is >= maxRewindTicks - 1 (11)
    }

    @Test("Recorder can be reset")
    func recorderCanBeReset() async {
        let recorder = LagCompensationDebugRecorder(enabled: true)

        await recorder.recordHit(makeHit(shooter: EntityID(rawValue: 1), rewindTicks: 5))

        var state = await recorder.currentState()
        #expect(state.lastHitInfo != nil)
        #expect(state.playerRewindStats.count == 1)

        await recorder.reset()

        state = await recorder.currentState()
        #expect(state.lastHitInfo == nil)
        #expect(state.playerRewindStats.isEmpty)
    }

    @Test("Recorder can update history state")
    func recorderCanUpdateHistoryState() async {
        let recorder = LagCompensationDebugRecorder(enabled: true)

        let historyState = WorldStateHistoryDebugState(
            capacity: 12,
            count: 8,
            oldestTick: Tick(rawValue: 100),
            newestTick: Tick(rawValue: 107)
        )

        await recorder.updateHistoryState(historyState)

        let state = await recorder.currentState()
        #expect(state.historyDepth == 8)
        #expect(state.historyCapacity == 12)
        #expect(state.availableTickRange?.lowerBound == Tick(rawValue: 100))
        #expect(state.availableTickRange?.upperBound == Tick(rawValue: 107))
    }

    // MARK: - Debug Text Tests

    @Test("Debug state generates readable text")
    func debugStateGeneratesText() {
        let state = LagCompensationDebugState(
            enabled: true,
            maxRewindTicks: 12,
            historyDepth: 10,
            historyCapacity: 12
        )

        let text = state.debugText
        #expect(text.contains("Lag Compensation"))
        #expect(text.contains("Enabled"))
        #expect(text.contains("12 ticks"))
        #expect(text.contains("10/12"))
    }

    @Test("Debug text includes hit info when present")
    func debugTextIncludesHitInfo() {
        let hitInfo = HitDebugInfo(
            shooterID: EntityID(rawValue: 1),
            targetID: EntityID(rawValue: 2),
            rewindTicks: 6,
            rewindMilliseconds: 100,
            historicalTick: Tick(rawValue: 94),
            currentTick: Tick(rawValue: 100),
            historicalPosition: SimVec3(x: 10, y: 0, z: 0),
            currentPosition: SimVec3(x: 12, y: 0, z: 0),
            rayOrigin: SimVec3.zero,
            rayDirection: SimVec3(x: 1, y: 0, z: 0),
            hitPoint: SimVec3(x: 10, y: 0, z: 0)
        )

        let state = LagCompensationDebugState(
            enabled: true,
            maxRewindTicks: 12,
            historyDepth: 10,
            historyCapacity: 12,
            lastHitInfo: hitInfo
        )

        let text = state.debugText
        #expect(text.contains("Last hit"))
        #expect(text.contains("Shooter: 1"))
        #expect(text.contains("Target: 2"))
        #expect(text.contains("6 ticks"))
        #expect(text.contains("100ms"))
    }

    // MARK: - HitDebugInfo Factory Tests

    @Test("HitDebugInfo factory creates from raycast hit")
    func hitDebugInfoFactoryCreatesFromRaycastHit() {
        let raycastHit = LagCompensatedRaycastHit(
            entityID: EntityID(rawValue: 2),
            point: SimVec3(x: 10, y: 1, z: 0),
            normal: SimVec3(x: -1, y: 0, z: 0),
            distance: 10,
            historicalTick: Tick(rawValue: 94)
        )

        let hitInfo = HitDebugInfo.from(
            hit: raycastHit,
            shooterID: EntityID(rawValue: 1),
            currentTick: Tick(rawValue: 100),
            currentTargetPosition: SimVec3(x: 12, y: 1, z: 0),
            rayOrigin: SimVec3.zero,
            rayDirection: SimVec3(x: 1, y: 0, z: 0),
            tickRate: 60
        )

        #expect(hitInfo.shooterID == EntityID(rawValue: 1))
        #expect(hitInfo.targetID == EntityID(rawValue: 2))
        #expect(hitInfo.rewindTicks == 6)
        #expect(hitInfo.rewindMilliseconds == 100)
        #expect(hitInfo.historicalTick == Tick(rawValue: 94))
        #expect(hitInfo.currentTick == Tick(rawValue: 100))
    }

    // MARK: - Helpers

    private func makeHit(shooter: EntityID, rewindTicks: Int) -> HitDebugInfo {
        HitDebugInfo(
            shooterID: shooter,
            targetID: EntityID(rawValue: 100),
            rewindTicks: rewindTicks,
            rewindMilliseconds: rewindTicks * 1000 / 60,
            historicalTick: Tick(rawValue: 100 - UInt64(rewindTicks)),
            currentTick: Tick(rawValue: 100),
            historicalPosition: SimVec3.zero,
            currentPosition: SimVec3.zero,
            rayOrigin: SimVec3.zero,
            rayDirection: SimVec3(x: 1, y: 0, z: 0),
            hitPoint: SimVec3.zero
        )
    }
}
