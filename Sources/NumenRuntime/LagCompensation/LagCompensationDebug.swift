import Foundation
import NumenCore
import NumenSimulation

// MARK: - LagCompensationDebugState

/// Debug state for lag compensation visualization and diagnostics.
///
/// This struct provides visibility into the lag compensation system for debugging,
/// including the last hit detection event, history buffer status, and per-player rewind info.
public struct LagCompensationDebugState: Sendable, Equatable {
    /// Whether lag compensation debug visualization is enabled.
    public let enabled: Bool

    /// Maximum rewind window in ticks.
    public let maxRewindTicks: Int

    /// Current history depth (number of ticks stored).
    public let historyDepth: Int

    /// Total history capacity.
    public let historyCapacity: Int

    /// Available tick range in history, if any.
    public let availableTickRange: ClosedRange<Tick>?

    /// Information about the most recent lag-compensated hit detection.
    public let lastHitInfo: HitDebugInfo?

    /// Per-player rewind statistics.
    public let playerRewindStats: [PlayerRewindStats]

    public init(
        enabled: Bool = false,
        maxRewindTicks: Int = 12,
        historyDepth: Int = 0,
        historyCapacity: Int = 12,
        availableTickRange: ClosedRange<Tick>? = nil,
        lastHitInfo: HitDebugInfo? = nil,
        playerRewindStats: [PlayerRewindStats] = []
    ) {
        self.enabled = enabled
        self.maxRewindTicks = maxRewindTicks
        self.historyDepth = historyDepth
        self.historyCapacity = historyCapacity
        self.availableTickRange = availableTickRange
        self.lastHitInfo = lastHitInfo
        self.playerRewindStats = playerRewindStats
    }

    /// Empty/default debug state.
    public static let empty = LagCompensationDebugState()
}

// MARK: - HitDebugInfo

/// Debug information about a lag-compensated hit detection event.
public struct HitDebugInfo: Sendable, Equatable {
    /// The entity that fired/initiated the hit detection.
    public let shooterID: EntityID

    /// The entity that was hit.
    public let targetID: EntityID

    /// Number of ticks the world state was rewound.
    public let rewindTicks: Int

    /// Rewind duration in milliseconds.
    public let rewindMilliseconds: Int

    /// The historical tick used for hit detection.
    public let historicalTick: Tick

    /// The current server tick when hit was processed.
    public let currentTick: Tick

    /// Position of the target at the historical tick (where hit was detected).
    public let historicalPosition: SimVec3

    /// Current position of the target (where they actually are now).
    public let currentPosition: SimVec3

    /// The raycast origin (shooter position).
    public let rayOrigin: SimVec3

    /// The raycast direction.
    public let rayDirection: SimVec3

    /// The hit point on the target.
    public let hitPoint: SimVec3

    /// Timestamp when this hit was recorded.
    public let timestamp: Date

    public init(
        shooterID: EntityID,
        targetID: EntityID,
        rewindTicks: Int,
        rewindMilliseconds: Int,
        historicalTick: Tick,
        currentTick: Tick,
        historicalPosition: SimVec3,
        currentPosition: SimVec3,
        rayOrigin: SimVec3,
        rayDirection: SimVec3,
        hitPoint: SimVec3,
        timestamp: Date = Date()
    ) {
        self.shooterID = shooterID
        self.targetID = targetID
        self.rewindTicks = rewindTicks
        self.rewindMilliseconds = rewindMilliseconds
        self.historicalTick = historicalTick
        self.currentTick = currentTick
        self.historicalPosition = historicalPosition
        self.currentPosition = currentPosition
        self.rayOrigin = rayOrigin
        self.rayDirection = rayDirection
        self.hitPoint = hitPoint
        self.timestamp = timestamp
    }

    /// The displacement between historical and current position.
    public var positionDelta: SimVec3 {
        currentPosition.subtracting(historicalPosition)
    }

    /// Distance the target moved between historical and current tick.
    public var positionDeltaMagnitude: Float {
        positionDelta.length
    }
}

// MARK: - PlayerRewindStats

/// Per-player statistics about lag compensation usage.
public struct PlayerRewindStats: Sendable, Equatable, Identifiable {
    public var id: EntityID { playerID }

    /// The player entity ID.
    public let playerID: EntityID

    /// Average rewind ticks for this player's recent hits.
    public let averageRewindTicks: Float

    /// Maximum rewind ticks observed.
    public let maxRewindTicks: Int

    /// Number of hit detections processed.
    public let hitCount: Int

    /// Number of hits that required maximum rewind (high latency indicator).
    public let maxRewindHitCount: Int

    /// Estimated player latency in milliseconds based on rewind patterns.
    public let estimatedLatencyMs: Int

    public init(
        playerID: EntityID,
        averageRewindTicks: Float = 0,
        maxRewindTicks: Int = 0,
        hitCount: Int = 0,
        maxRewindHitCount: Int = 0,
        estimatedLatencyMs: Int = 0
    ) {
        self.playerID = playerID
        self.averageRewindTicks = averageRewindTicks
        self.maxRewindTicks = maxRewindTicks
        self.hitCount = hitCount
        self.maxRewindHitCount = maxRewindHitCount
        self.estimatedLatencyMs = estimatedLatencyMs
    }
}

// MARK: - LagCompensationDebugRecorder

/// Records lag compensation debug events for visualization.
///
/// This actor collects hit detection events and maintains statistics
/// for the debug dashboard.
public actor LagCompensationDebugRecorder {
    private var enabled: Bool
    private var maxRewindTicks: Int
    private var historyState: WorldStateHistoryDebugState?
    private var lastHitInfo: HitDebugInfo?
    private var playerStats: [EntityID: MutablePlayerStats] = [:]
    private let maxHitsToTrack: Int

    /// Mutable stats for accumulation.
    private struct MutablePlayerStats {
        var totalRewindTicks: Int = 0
        var maxRewindTicks: Int = 0
        var hitCount: Int = 0
        var maxRewindHitCount: Int = 0
    }

    public init(enabled: Bool = false, maxRewindTicks: Int = 12, maxHitsToTrack: Int = 100) {
        self.enabled = enabled
        self.maxRewindTicks = maxRewindTicks
        self.maxHitsToTrack = maxHitsToTrack
    }

    // MARK: - Control

    public func setEnabled(_ isEnabled: Bool) {
        enabled = isEnabled
    }

    public func isEnabled() -> Bool {
        enabled
    }

    public func configure(maxRewindTicks: Int) {
        self.maxRewindTicks = maxRewindTicks
    }

    // MARK: - Recording

    /// Record a lag-compensated hit detection event.
    public func recordHit(_ hitInfo: HitDebugInfo) {
        guard enabled else { return }

        lastHitInfo = hitInfo

        // Update player stats
        var stats = playerStats[hitInfo.shooterID] ?? MutablePlayerStats()
        stats.totalRewindTicks += hitInfo.rewindTicks
        stats.hitCount += 1
        stats.maxRewindTicks = max(stats.maxRewindTicks, hitInfo.rewindTicks)
        if hitInfo.rewindTicks >= maxRewindTicks - 1 {
            stats.maxRewindHitCount += 1
        }
        playerStats[hitInfo.shooterID] = stats
    }

    /// Update the history state from WorldStateHistory.
    public func updateHistoryState(_ debugState: WorldStateHistoryDebugState) {
        historyState = debugState
    }

    // MARK: - State Access

    /// Get the current debug state snapshot.
    public func currentState() -> LagCompensationDebugState {
        let playerRewindStats = playerStats.map { (playerID, stats) -> PlayerRewindStats in
            let avgRewind = stats.hitCount > 0 ? Float(stats.totalRewindTicks) / Float(stats.hitCount) : 0
            let estimatedLatency = Int(avgRewind * 1000 / 60)  // Assuming 60Hz

            return PlayerRewindStats(
                playerID: playerID,
                averageRewindTicks: avgRewind,
                maxRewindTicks: stats.maxRewindTicks,
                hitCount: stats.hitCount,
                maxRewindHitCount: stats.maxRewindHitCount,
                estimatedLatencyMs: estimatedLatency
            )
        }.sorted { $0.playerID.rawValue < $1.playerID.rawValue }

        var availableRange: ClosedRange<Tick>?
        if let history = historyState, let oldest = history.oldestTick, let newest = history.newestTick {
            availableRange = oldest...newest
        }

        return LagCompensationDebugState(
            enabled: enabled,
            maxRewindTicks: maxRewindTicks,
            historyDepth: historyState?.count ?? 0,
            historyCapacity: historyState?.capacity ?? maxRewindTicks,
            availableTickRange: availableRange,
            lastHitInfo: lastHitInfo,
            playerRewindStats: playerRewindStats
        )
    }

    /// Clear all recorded statistics.
    public func reset() {
        lastHitInfo = nil
        playerStats.removeAll()
    }
}

// MARK: - Debug Text Generation

extension LagCompensationDebugState {
    /// Generate a text representation suitable for debug overlay.
    public var debugText: String {
        var lines: [String] = []

        lines.append("┌─ Lag Compensation ─────────────────┐")
        lines.append("│ Status: \(enabled ? "Enabled" : "Disabled")".padding(toLength: 37, withPad: " ", startingAt: 0) + "│")
        lines.append("│ Max rewind: \(maxRewindTicks) ticks (\(maxRewindTicks * 1000 / 60)ms)".padding(toLength: 37, withPad: " ", startingAt: 0) + "│")
        lines.append("│ History depth: \(historyDepth)/\(historyCapacity) ticks".padding(toLength: 37, withPad: " ", startingAt: 0) + "│")

        if let range = availableTickRange {
            lines.append("│ Tick range: \(range.lowerBound.rawValue)-\(range.upperBound.rawValue)".padding(toLength: 37, withPad: " ", startingAt: 0) + "│")
        }

        lines.append("│".padding(toLength: 37, withPad: " ", startingAt: 0) + "│")

        if let hit = lastHitInfo {
            lines.append("│ Last hit:".padding(toLength: 37, withPad: " ", startingAt: 0) + "│")
            lines.append("│   Shooter: \(hit.shooterID.rawValue)".padding(toLength: 37, withPad: " ", startingAt: 0) + "│")
            lines.append("│   Target: \(hit.targetID.rawValue)".padding(toLength: 37, withPad: " ", startingAt: 0) + "│")
            lines.append("│   Rewind: \(hit.rewindTicks) ticks (\(hit.rewindMilliseconds)ms)".padding(toLength: 37, withPad: " ", startingAt: 0) + "│")
            lines.append("│   Tick: \(hit.historicalTick.rawValue) → \(hit.currentTick.rawValue)".padding(toLength: 37, withPad: " ", startingAt: 0) + "│")
            let delta = String(format: "%.2f", hit.positionDeltaMagnitude)
            lines.append("│   Position delta: \(delta)m".padding(toLength: 37, withPad: " ", startingAt: 0) + "│")
        } else {
            lines.append("│ No hits recorded".padding(toLength: 37, withPad: " ", startingAt: 0) + "│")
        }

        lines.append("└────────────────────────────────────┘")

        return lines.joined(separator: "\n")
    }
}

// MARK: - Convenience Factory

extension HitDebugInfo {
    /// Create debug info from a lag-compensated raycast hit.
    public static func from(
        hit: LagCompensatedRaycastHit,
        shooterID: EntityID,
        currentTick: Tick,
        currentTargetPosition: SimVec3,
        rayOrigin: SimVec3,
        rayDirection: SimVec3,
        tickRate: UInt16 = 60
    ) -> HitDebugInfo {
        let rewindTicks = Int(currentTick.rawValue) - Int(hit.historicalTick.rawValue)
        let rewindMs = rewindTicks * 1000 / Int(tickRate)

        return HitDebugInfo(
            shooterID: shooterID,
            targetID: hit.entityID,
            rewindTicks: rewindTicks,
            rewindMilliseconds: rewindMs,
            historicalTick: hit.historicalTick,
            currentTick: currentTick,
            historicalPosition: hit.point,  // Hit point as historical position
            currentPosition: currentTargetPosition,
            rayOrigin: rayOrigin,
            rayDirection: rayDirection,
            hitPoint: hit.point
        )
    }
}
