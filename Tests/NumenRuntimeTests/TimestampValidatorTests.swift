import Foundation
import Testing
@testable import NumenRuntime
import NumenCore

@Suite("TimestampValidator")
struct TimestampValidatorTests {

    // MARK: - Valid Timestamps

    @Test("Valid timestamp within range passes")
    func validTimestampPasses() {
        var validator = TimestampValidator()
        let serverTick = Tick(rawValue: 100)
        let clientTick = Tick(rawValue: 95)  // 5 ticks behind - within 12 tick max

        let result = validator.validate(clientTick: clientTick, serverTick: serverTick)
        #expect(result == .valid)
    }

    @Test("Timestamp at exact max rewind is valid")
    func timestampAtMaxRewindIsValid() {
        var validator = TimestampValidator()
        let serverTick = Tick(rawValue: 100)
        let clientTick = Tick(rawValue: 88)  // Exactly 12 ticks behind

        let result = validator.validate(clientTick: clientTick, serverTick: serverTick)
        #expect(result == .valid)
    }

    @Test("Current tick is valid")
    func currentTickIsValid() {
        var validator = TimestampValidator()
        let serverTick = Tick(rawValue: 100)
        let clientTick = serverTick  // Same tick

        let result = validator.validate(clientTick: clientTick, serverTick: serverTick)
        #expect(result == .valid)
    }

    @Test("Timestamp slightly in future within tolerance is valid")
    func slightlyFutureTimestampIsValid() {
        var validator = TimestampValidator()
        let serverTick = Tick(rawValue: 100)
        let clientTick = Tick(rawValue: 102)  // 2 ticks ahead (within tolerance)

        let result = validator.validate(clientTick: clientTick, serverTick: serverTick)
        #expect(result == .valid)
    }

    // MARK: - Clamped Timestamps

    @Test("Timestamp too old is clamped")
    func timestampTooOldIsClamped() {
        var validator = TimestampValidator()
        let serverTick = Tick(rawValue: 100)
        let clientTick = Tick(rawValue: 80)  // 20 ticks behind (max is 12)

        let result = validator.validate(clientTick: clientTick, serverTick: serverTick)

        if case .clamped(let clampedTick) = result {
            #expect(clampedTick.rawValue == 88)  // 100 - 12 = 88
        } else {
            Issue.record("Expected clamped result, got \(result)")
        }
    }

    @Test("Timestamp just past max is clamped")
    func timestampJustPastMaxIsClamped() {
        var validator = TimestampValidator()
        let serverTick = Tick(rawValue: 100)
        let clientTick = Tick(rawValue: 87)  // 13 ticks behind (max is 12)

        let result = validator.validate(clientTick: clientTick, serverTick: serverTick)

        if case .clamped(let clampedTick) = result {
            #expect(clampedTick.rawValue == 88)
        } else {
            Issue.record("Expected clamped result, got \(result)")
        }
    }

    @Test("Very old timestamp is clamped to max rewind")
    func veryOldTimestampIsClamped() {
        var validator = TimestampValidator()
        let serverTick = Tick(rawValue: 1000)
        let clientTick = Tick(rawValue: 100)  // 900 ticks behind

        let result = validator.validate(clientTick: clientTick, serverTick: serverTick)

        if case .clamped(let clampedTick) = result {
            #expect(clampedTick.rawValue == 988)  // 1000 - 12 = 988
        } else {
            Issue.record("Expected clamped result, got \(result)")
        }
    }

    // MARK: - Rejected Timestamps

    @Test("Future timestamp is rejected")
    func futureTimestampIsRejected() {
        var validator = TimestampValidator()
        let serverTick = Tick(rawValue: 100)
        let clientTick = Tick(rawValue: 110)  // 10 ticks ahead (tolerance is 2)

        let result = validator.validate(clientTick: clientTick, serverTick: serverTick)
        #expect(result == .rejected(.futureTimestamp))
    }

    @Test("Timestamp just past future tolerance is rejected")
    func timestampJustPastFutureToleranceIsRejected() {
        var validator = TimestampValidator()
        let serverTick = Tick(rawValue: 100)
        let clientTick = Tick(rawValue: 103)  // 3 ticks ahead (tolerance is 2)

        let result = validator.validate(clientTick: clientTick, serverTick: serverTick)
        #expect(result == .rejected(.futureTimestamp))
    }

    // MARK: - Unknown Timestamps

    @Test("Zero client tick is valid by default")
    func zeroClientTickIsValidByDefault() {
        var validator = TimestampValidator()
        let serverTick = Tick(rawValue: 100)

        let result = validator.validate(clientTick: .zero, serverTick: serverTick)
        #expect(result == .valid)
    }

    @Test("Zero client tick is rejected when required")
    func zeroClientTickIsRejectedWhenRequired() {
        let config = TimestampValidationConfiguration(requireKnownClientTick: true)
        var validator = TimestampValidator(configuration: config)
        let serverTick = Tick(rawValue: 100)

        let result = validator.validate(clientTick: .zero, serverTick: serverTick)
        #expect(result == .rejected(.unknownTimestamp))
    }

    // MARK: - Configuration

    @Test("Custom max rewind is respected")
    func customMaxRewindIsRespected() {
        let config = TimestampValidationConfiguration(maxRewindTicks: 5)
        var validator = TimestampValidator(configuration: config)
        let serverTick = Tick(rawValue: 100)

        // 6 ticks behind with max of 5 should be clamped
        let result = validator.validate(clientTick: Tick(rawValue: 94), serverTick: serverTick)

        if case .clamped(let clampedTick) = result {
            #expect(clampedTick.rawValue == 95)  // 100 - 5 = 95
        } else {
            Issue.record("Expected clamped result, got \(result)")
        }
    }

    @Test("Custom future tolerance is respected")
    func customFutureToleranceIsRespected() {
        let config = TimestampValidationConfiguration(toleranceFutureTicks: 5)
        var validator = TimestampValidator(configuration: config)
        let serverTick = Tick(rawValue: 100)

        // 4 ticks ahead with tolerance of 5 should be valid
        let validResult = validator.validate(clientTick: Tick(rawValue: 104), serverTick: serverTick)
        #expect(validResult == .valid)

        // 6 ticks ahead with tolerance of 5 should be rejected
        let rejectedResult = validator.validate(clientTick: Tick(rawValue: 106), serverTick: serverTick)
        #expect(rejectedResult == .rejected(.futureTimestamp))
    }

    // MARK: - Suspicious Activity Tracking

    @Test("Tracks suspicious timestamps per player")
    func tracksSuspiciousTimestamps() {
        var validator = TimestampValidator()
        let player1 = PlayerID(rawValue: 1)
        let player2 = PlayerID(rawValue: 2)
        let serverTick = Tick(rawValue: 100)

        // Player 1 sends future timestamps (rejected)
        _ = validator.validate(clientTick: Tick(rawValue: 110), serverTick: serverTick, playerID: player1)
        _ = validator.validate(clientTick: Tick(rawValue: 110), serverTick: serverTick, playerID: player1)

        // Player 2 sends old timestamps (clamped)
        _ = validator.validate(clientTick: Tick(rawValue: 50), serverTick: serverTick, playerID: player2)

        #expect(validator.suspiciousCountFor(playerID: player1) == 2)
        #expect(validator.suspiciousCountFor(playerID: player2) == 1)
    }

    @Test("Reports when player exceeds suspicious threshold")
    func reportsAboveThreshold() {
        let config = TimestampValidationConfiguration(suspiciousThreshold: 3)
        var validator = TimestampValidator(configuration: config)
        let player = PlayerID(rawValue: 1)
        let serverTick = Tick(rawValue: 100)

        // Send 2 suspicious - not above threshold yet
        _ = validator.validate(clientTick: Tick(rawValue: 110), serverTick: serverTick, playerID: player)
        _ = validator.validate(clientTick: Tick(rawValue: 110), serverTick: serverTick, playerID: player)
        #expect(!validator.isAboveSuspiciousThreshold(playerID: player))

        // Send 3rd - now above threshold
        _ = validator.validate(clientTick: Tick(rawValue: 110), serverTick: serverTick, playerID: player)
        #expect(validator.isAboveSuspiciousThreshold(playerID: player))
    }

    @Test("Reset clears suspicious counts")
    func resetClearsCounts() {
        var validator = TimestampValidator()
        let player = PlayerID(rawValue: 1)
        let serverTick = Tick(rawValue: 100)

        _ = validator.validate(clientTick: Tick(rawValue: 110), serverTick: serverTick, playerID: player)
        #expect(validator.suspiciousCountFor(playerID: player) == 1)

        validator.resetSuspiciousCounts()
        #expect(validator.suspiciousCountFor(playerID: player) == 0)
    }

    // MARK: - PlayerCommand Convenience

    @Test("Validates PlayerCommand directly")
    func validatesPlayerCommand() {
        var validator = TimestampValidator()
        let serverTick = Tick(rawValue: 100)

        let command = PlayerCommand(
            schemaVersion: 2,
            playerID: PlayerID(rawValue: 5),
            tick: serverTick,
            clientTick: Tick(rawValue: 95),
            issuedAt: SimTime.seconds(1.5)
        )

        let result = validator.validate(command: command, serverTick: serverTick)
        #expect(result == .valid)
    }

    // MARK: - Edge Cases

    @Test("Handles tick 0 server tick")
    func handlesTickZeroServerTick() {
        var validator = TimestampValidator()

        let result = validator.validate(clientTick: .zero, serverTick: .zero)
        #expect(result == .valid)
    }

    @Test("Handles large but representable tick numbers")
    func handlesLargeTicks() {
        var validator = TimestampValidator()
        // Use large but Int64-representable tick numbers
        let serverTick = Tick(rawValue: 1_000_000_000)
        let clientTick = Tick(rawValue: 1_000_000_000 - 5)

        let result = validator.validate(clientTick: clientTick, serverTick: serverTick)
        #expect(result == .valid)
    }

    // MARK: - Debug State

    @Test("Debug state reports correct values")
    func debugStateReportsCorrectValues() {
        let config = TimestampValidationConfiguration(
            maxRewindTicks: 20,
            toleranceFutureTicks: 3,
            suspiciousThreshold: 10
        )
        var validator = TimestampValidator(configuration: config)
        let player = PlayerID(rawValue: 1)

        // Generate some suspicious activity
        _ = validator.validate(clientTick: Tick(rawValue: 200), serverTick: Tick(rawValue: 100), playerID: player)

        let debug = validator.debugState

        #expect(debug.configuration.maxRewindTicks == 20)
        #expect(debug.configuration.toleranceFutureTicks == 3)
        #expect(debug.trackedPlayerCount == 1)
        #expect(debug.suspiciousCounts[player] == 1)
    }
}
