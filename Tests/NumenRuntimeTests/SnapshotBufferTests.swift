import Foundation
import Testing
@testable import NumenRuntime
@testable import NumenSimulation
import NumenCore

// MARK: - Basic Buffer Operations

@Suite("SnapshotBuffer Basic Operations")
struct SnapshotBufferBasicTests {
    @Test("Empty buffer returns nil for interpolation")
    func emptyBufferReturnsNil() async {
        let buffer = SnapshotBuffer(capacity: 3)

        let pair = await buffer.snapshots(for: SimTime(rawValue: 1000))
        #expect(pair == nil)
        #expect(await buffer.isEmpty == true)
        #expect(await buffer.count == 0)
    }

    @Test("Single snapshot returns same for from and to")
    func singleSnapshotReturnsSelf() async {
        let buffer = SnapshotBuffer(capacity: 3)
        let snapshot = makeSnapshot(tick: 1, timestamp: 1000, positionX: 5.0)

        await buffer.push(snapshot)

        let pair = await buffer.snapshots(for: SimTime(rawValue: 1000))
        #expect(pair != nil)
        #expect(pair?.from.tick == snapshot.tick)
        #expect(pair?.to.tick == snapshot.tick)
        #expect(pair?.alpha == 0)
        #expect(pair?.isSameSnapshot == true)
    }

    @Test("Buffer stores correct number of snapshots")
    func bufferStoresCorrectCount() async {
        let buffer = SnapshotBuffer(capacity: 3)

        await buffer.push(makeSnapshot(tick: 1, timestamp: 1000))
        #expect(await buffer.count == 1)

        await buffer.push(makeSnapshot(tick: 2, timestamp: 2000))
        #expect(await buffer.count == 2)

        await buffer.push(makeSnapshot(tick: 3, timestamp: 3000))
        #expect(await buffer.count == 3)
    }

    @Test("Clear removes all snapshots")
    func clearRemovesAll() async {
        let buffer = SnapshotBuffer(capacity: 3)
        await buffer.push(makeSnapshot(tick: 1, timestamp: 1000))
        await buffer.push(makeSnapshot(tick: 2, timestamp: 2000))

        #expect(await buffer.count == 2)
        await buffer.clear()
        #expect(await buffer.count == 0)
        #expect(await buffer.isEmpty == true)
    }
}

// MARK: - Pruning

@Suite("SnapshotBuffer Pruning")
struct SnapshotBufferPruningTests {
    @Test("Buffer prunes oldest when over capacity")
    func prunesOldestWhenOverCapacity() async {
        let buffer = SnapshotBuffer(capacity: 3)

        await buffer.push(makeSnapshot(tick: 1, timestamp: 1000))
        await buffer.push(makeSnapshot(tick: 2, timestamp: 2000))
        await buffer.push(makeSnapshot(tick: 3, timestamp: 3000))
        await buffer.push(makeSnapshot(tick: 4, timestamp: 4000))

        #expect(await buffer.count == 3)

        let debug = await buffer.debugState
        #expect(debug.oldestTick == Tick(rawValue: 2))
        #expect(debug.newestTick == Tick(rawValue: 4))
    }

    @Test("Multiple pushes beyond capacity retain newest")
    func multipleOverCapacityRetainsNewest() async {
        let buffer = SnapshotBuffer(capacity: 2)

        for i: UInt64 in 1...10 {
            await buffer.push(makeSnapshot(tick: i, timestamp: i * 1000))
        }

        #expect(await buffer.count == 2)

        let debug = await buffer.debugState
        #expect(debug.oldestTick == Tick(rawValue: 9))
        #expect(debug.newestTick == Tick(rawValue: 10))
    }
}

// MARK: - Interpolation

@Suite("SnapshotBuffer Interpolation")
struct SnapshotBufferInterpolationTests {
    @Test("Returns correct interpolation pair")
    func returnsCorrectPair() async {
        let buffer = SnapshotBuffer(capacity: 3)

        await buffer.push(makeSnapshot(tick: 1, timestamp: 1000))
        await buffer.push(makeSnapshot(tick: 2, timestamp: 2000))
        await buffer.push(makeSnapshot(tick: 3, timestamp: 3000))

        // Query at timestamp 1500 (between tick 1 and 2)
        let pair = await buffer.snapshots(for: SimTime(rawValue: 1500))
        #expect(pair != nil)
        #expect(pair?.from.tick == Tick(rawValue: 1))
        #expect(pair?.to.tick == Tick(rawValue: 2))
        #expect(pair?.alpha == 0.5)
    }

    @Test("Alpha is 0 at start of interval")
    func alphaZeroAtStart() async {
        let buffer = SnapshotBuffer(capacity: 3)

        await buffer.push(makeSnapshot(tick: 1, timestamp: 1000))
        await buffer.push(makeSnapshot(tick: 2, timestamp: 2000))

        let pair = await buffer.snapshots(for: SimTime(rawValue: 1000))
        #expect(pair?.alpha == 0)
    }

    @Test("Alpha approaches 1 near end of interval")
    func alphaApproachesOneNearEnd() async {
        let buffer = SnapshotBuffer(capacity: 3)

        await buffer.push(makeSnapshot(tick: 1, timestamp: 1000))
        await buffer.push(makeSnapshot(tick: 2, timestamp: 2000))
        await buffer.push(makeSnapshot(tick: 3, timestamp: 3000))

        // At timestamp 1900 (90% through tick1-tick2 interval)
        let pair = await buffer.snapshots(for: SimTime(rawValue: 1900))
        #expect(pair != nil)
        #expect(pair?.from.tick == Tick(rawValue: 1))
        #expect(pair?.to.tick == Tick(rawValue: 2))
        #expect(pair?.alpha == 0.9)
    }

    @Test("Query before buffer returns first snapshot")
    func queryBeforeBufferReturnsFirst() async {
        let buffer = SnapshotBuffer(capacity: 3)

        await buffer.push(makeSnapshot(tick: 10, timestamp: 10000))
        await buffer.push(makeSnapshot(tick: 11, timestamp: 11000))

        let pair = await buffer.snapshots(for: SimTime(rawValue: 5000))
        #expect(pair != nil)
        #expect(pair?.from.tick == Tick(rawValue: 10))
        #expect(pair?.to.tick == Tick(rawValue: 11))
        #expect(pair?.alpha == 0) // Before the interval
    }

    @Test("Query after buffer returns last pair")
    func queryAfterBufferReturnsLastPair() async {
        let buffer = SnapshotBuffer(capacity: 3)

        await buffer.push(makeSnapshot(tick: 1, timestamp: 1000))
        await buffer.push(makeSnapshot(tick: 2, timestamp: 2000))

        let pair = await buffer.snapshots(for: SimTime(rawValue: 3000))
        #expect(pair != nil)
        #expect(pair?.from.tick == Tick(rawValue: 2))
        #expect(pair?.to.tick == Tick(rawValue: 2))
    }

    @Test("Tick-based query with sub-tick alpha")
    func tickBasedQueryWithSubTickAlpha() async {
        let buffer = SnapshotBuffer(capacity: 3)

        await buffer.push(makeSnapshot(tick: 1, timestamp: 1000))
        await buffer.push(makeSnapshot(tick: 2, timestamp: 2000))
        await buffer.push(makeSnapshot(tick: 3, timestamp: 3000))

        // Query tick 2 with 0.5 sub-tick alpha (should be 50% between tick 2 and 3)
        let pair = await buffer.snapshots(for: Tick(rawValue: 2), subTickAlpha: 0.5)
        #expect(pair != nil)
        #expect(pair?.from.tick == Tick(rawValue: 2))
        #expect(pair?.to.tick == Tick(rawValue: 3))
        #expect(pair?.alpha == 0.5)
    }
}

// MARK: - Correction Handling

@Suite("SnapshotBuffer Correction Handling")
struct SnapshotBufferCorrectionTests {
    @Test("Out-of-order snapshot discards newer")
    func outOfOrderDiscardsNewer() async {
        let buffer = SnapshotBuffer(capacity: 5)

        await buffer.push(makeSnapshot(tick: 1, timestamp: 1000))
        await buffer.push(makeSnapshot(tick: 2, timestamp: 2000))
        await buffer.push(makeSnapshot(tick: 3, timestamp: 3000))

        // Push a correction at tick 2 (should discard tick 2 and 3)
        await buffer.push(makeSnapshot(tick: 2, timestamp: 2000, positionX: 99))

        #expect(await buffer.count == 2)

        let debug = await buffer.debugState
        #expect(debug.newestTick == Tick(rawValue: 2))
    }

    @Test("Earlier tick discards all newer")
    func earlierTickDiscardsAllNewer() async {
        let buffer = SnapshotBuffer(capacity: 5)

        await buffer.push(makeSnapshot(tick: 5, timestamp: 5000))
        await buffer.push(makeSnapshot(tick: 6, timestamp: 6000))
        await buffer.push(makeSnapshot(tick: 7, timestamp: 7000))

        // Server correction back to tick 4
        await buffer.push(makeSnapshot(tick: 4, timestamp: 4000))

        #expect(await buffer.count == 1)

        let debug = await buffer.debugState
        #expect(debug.oldestTick == Tick(rawValue: 4))
        #expect(debug.newestTick == Tick(rawValue: 4))
    }
}

// MARK: - Debug State

@Suite("SnapshotBuffer Debug State")
struct SnapshotBufferDebugStateTests {
    @Test("Debug state reflects buffer state")
    func debugStateReflectsBuffer() async {
        let buffer = SnapshotBuffer(capacity: 5)

        await buffer.push(makeSnapshot(tick: 10, timestamp: 10000))
        await buffer.push(makeSnapshot(tick: 12, timestamp: 12000))
        await buffer.push(makeSnapshot(tick: 14, timestamp: 14000))

        let debug = await buffer.debugState
        #expect(debug.count == 3)
        #expect(debug.capacity == 5)
        #expect(debug.oldestTick == Tick(rawValue: 10))
        #expect(debug.newestTick == Tick(rawValue: 14))
        #expect(debug.tickRange == Tick(rawValue: 10)...Tick(rawValue: 14))
        #expect(debug.bufferedTicks == 5) // 10, 11, 12, 13, 14 (range)
        #expect(debug.fillPercentage == 0.6) // 3/5
    }

    @Test("Tick range returns nil when empty")
    func tickRangeNilWhenEmpty() async {
        let buffer = SnapshotBuffer(capacity: 3)
        let range = await buffer.tickRange
        #expect(range == nil)
    }
}

// MARK: - InterpolationPair

@Suite("InterpolationPair")
struct InterpolationPairTests {
    @Test("isSameSnapshot when ticks match")
    func isSameSnapshotWhenTicksMatch() {
        let snapshot = makeSnapshot(tick: 5, timestamp: 5000)
        let pair = InterpolationPair(from: snapshot, to: snapshot, alpha: 0)
        #expect(pair.isSameSnapshot == true)
        #expect(pair.tickSpan == 0)
    }

    @Test("tickSpan calculates correctly")
    func tickSpanCalculatesCorrectly() {
        let from = makeSnapshot(tick: 10, timestamp: 10000)
        let to = makeSnapshot(tick: 15, timestamp: 15000)
        let pair = InterpolationPair(from: from, to: to, alpha: 0.5)
        #expect(pair.isSameSnapshot == false)
        #expect(pair.tickSpan == 5)
    }
}

// MARK: - Helpers

private func makeSnapshot(
    tick: UInt64,
    timestamp: UInt64,
    positionX: Float = 0
) -> WorldSnapshot {
    let entity = EntityState(
        id: 1,
        transform: SimTransform(position: SimVec3(x: positionX, y: 0, z: 0))
    )
    return WorldSnapshot(
        tick: Tick(rawValue: tick),
        timestamp: SimTime(rawValue: timestamp),
        entities: [
            WorldSnapshot.EntityState(
                entity: entity.id,
                components: entity.makeSnapshotComponents()
            )
        ]
    )
}
