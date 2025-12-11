import Foundation
import NumenCore

// MARK: - TimestampValidationResult

/// Result of validating an input timestamp.
public enum TimestampValidationResult: Sendable, Equatable {
    /// Timestamp is valid and within acceptable bounds.
    case valid

    /// Timestamp was too old and has been clamped to the maximum rewind tick.
    case clamped(to: Tick)

    /// Timestamp was rejected (e.g., future timestamp).
    case rejected(TimestampRejectionReason)
}

/// Reasons why a timestamp might be rejected.
public enum TimestampRejectionReason: Sendable, Equatable, CustomStringConvertible {
    /// Client tick is in the future (beyond tolerance).
    case futureTimestamp

    /// Client tick is unknown/zero (required validation enabled).
    case unknownTimestamp

    public var description: String {
        switch self {
        case .futureTimestamp:
            return "Client tick is in the future"
        case .unknownTimestamp:
            return "Client tick is unknown (zero)"
        }
    }
}

// MARK: - TimestampValidationConfiguration

/// Configuration for timestamp validation.
public struct TimestampValidationConfiguration: Sendable, Codable, Equatable {
    /// Maximum number of ticks to rewind for lag compensation.
    /// Timestamps older than this will be clamped.
    /// Default: 12 ticks (~200ms at 60Hz)
    public var maxRewindTicks: Int

    /// Tolerance for future timestamps (accounts for clock drift).
    /// Timestamps this many ticks ahead of server are allowed.
    /// Default: 2 ticks
    public var toleranceFutureTicks: Int

    /// Number of suspicious timestamps before logging a warning.
    /// Default: 5
    public var suspiciousThreshold: Int

    /// Whether to require known client ticks (reject .zero).
    /// When false, unknown client ticks are treated as valid (no rewind).
    /// Default: false (for backwards compatibility)
    public var requireKnownClientTick: Bool

    /// Creates a timestamp validation configuration.
    public init(
        maxRewindTicks: Int = 12,
        toleranceFutureTicks: Int = 2,
        suspiciousThreshold: Int = 5,
        requireKnownClientTick: Bool = false
    ) {
        self.maxRewindTicks = maxRewindTicks
        self.toleranceFutureTicks = toleranceFutureTicks
        self.suspiciousThreshold = suspiciousThreshold
        self.requireKnownClientTick = requireKnownClientTick
    }

    /// Default configuration with standard values.
    public static let `default` = TimestampValidationConfiguration()
}

// MARK: - TimestampValidator

/// Validates input timestamps to prevent exploitation via artificially delayed
/// or future-dated packets.
///
/// ## Usage
/// ```swift
/// let validator = TimestampValidator(configuration: .default)
///
/// let result = validator.validate(clientTick: input.clientTick, serverTick: currentTick)
/// switch result {
/// case .valid:
///     processInput(input)
/// case .clamped(let clampedTick):
///     var adjusted = input
///     adjusted.clientTick = clampedTick
///     processInput(adjusted)
/// case .rejected(let reason):
///     log.warning("Rejected input: \(reason)")
/// }
/// ```
public struct TimestampValidator: Sendable {
    /// The validation configuration.
    public let configuration: TimestampValidationConfiguration

    /// Per-player suspicious activity tracking.
    private var suspiciousCount: [PlayerID: Int] = [:]

    /// Creates a timestamp validator with the given configuration.
    public init(configuration: TimestampValidationConfiguration = .default) {
        self.configuration = configuration
    }

    // MARK: - Validation

    /// Validates a client tick against the current server tick.
    ///
    /// - Parameters:
    ///   - clientTick: The client's reported tick when the input was generated
    ///   - serverTick: The current server tick
    ///   - playerID: The player who sent the input (for tracking)
    /// - Returns: Validation result (valid, clamped, or rejected)
    public mutating func validate(
        clientTick: Tick,
        serverTick: Tick,
        playerID: PlayerID? = nil
    ) -> TimestampValidationResult {
        // Handle unknown client tick (schema v1 or unset)
        if clientTick == .zero {
            if configuration.requireKnownClientTick {
                if let playerID {
                    recordSuspicious(playerID: playerID)
                }
                return .rejected(.unknownTimestamp)
            }
            // Allow unknown - treat as "current" (no rewind needed)
            return .valid
        }

        // Calculate delta: positive means client tick is in the past
        let serverRaw = Int64(serverTick.rawValue)
        let clientRaw = Int64(clientTick.rawValue)
        let delta = serverRaw - clientRaw

        // Check for future timestamp
        if delta < -Int64(configuration.toleranceFutureTicks) {
            if let playerID {
                recordSuspicious(playerID: playerID)
            }
            return .rejected(.futureTimestamp)
        }

        // Check for timestamp too far in the past
        if delta > Int64(configuration.maxRewindTicks) {
            if let playerID {
                recordSuspicious(playerID: playerID)
            }
            let clampedRaw = serverRaw - Int64(configuration.maxRewindTicks)
            let clampedTick = Tick(rawValue: UInt64(max(0, clampedRaw)))
            return .clamped(to: clampedTick)
        }

        // Valid timestamp
        return .valid
    }

    /// Validates a player command's client tick.
    ///
    /// Convenience method that extracts the client tick from a PlayerCommand.
    public mutating func validate(
        command: PlayerCommand,
        serverTick: Tick
    ) -> TimestampValidationResult {
        validate(
            clientTick: command.clientTick,
            serverTick: serverTick,
            playerID: command.playerID
        )
    }

    // MARK: - Suspicious Activity Tracking

    /// Records a suspicious timestamp for a player.
    private mutating func recordSuspicious(playerID: PlayerID) {
        let count = (suspiciousCount[playerID] ?? 0) + 1
        suspiciousCount[playerID] = count
    }

    /// Returns the suspicious timestamp count for a player.
    public func suspiciousCountFor(playerID: PlayerID) -> Int {
        suspiciousCount[playerID] ?? 0
    }

    /// Returns whether a player has exceeded the suspicious threshold.
    public func isAboveSuspiciousThreshold(playerID: PlayerID) -> Bool {
        suspiciousCountFor(playerID: playerID) >= configuration.suspiciousThreshold
    }

    /// Resets suspicious counts for all players.
    public mutating func resetSuspiciousCounts() {
        suspiciousCount.removeAll()
    }

    /// Resets suspicious count for a specific player.
    public mutating func resetSuspiciousCount(for playerID: PlayerID) {
        suspiciousCount.removeValue(forKey: playerID)
    }

    // MARK: - Debug

    /// Debug state for diagnostics.
    public var debugState: TimestampValidatorDebugState {
        TimestampValidatorDebugState(
            configuration: configuration,
            suspiciousCounts: suspiciousCount
        )
    }
}

// MARK: - Debug State

/// Debug information about timestamp validator state.
public struct TimestampValidatorDebugState: Sendable, Equatable {
    /// Current configuration.
    public let configuration: TimestampValidationConfiguration

    /// Per-player suspicious counts.
    public let suspiciousCounts: [PlayerID: Int]

    /// Total players being tracked.
    public var trackedPlayerCount: Int {
        suspiciousCounts.count
    }

    /// Players above suspicious threshold.
    public var playersAboveThreshold: [PlayerID] {
        suspiciousCounts.filter { $0.value >= configuration.suspiciousThreshold }.map(\.key)
    }
}
