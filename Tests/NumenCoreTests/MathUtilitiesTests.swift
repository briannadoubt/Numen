import Foundation
import Testing
@testable import NumenCore

// MARK: - SimVec2 Determinism Tests

@Test func simVec2ArithmeticIsDeterministic() async throws {
    func computeOperations() -> (add: SimVec2, sub: SimVec2, scaled: SimVec2, dot: Float, length: Float, normalized: SimVec2, clamped: SimVec2) {
        let a = SimVec2(x: 0.25, y: -1.5)
        let b = SimVec2(x: -2, y: 0.5)
        return (
            add: a + b,
            sub: a - b,
            scaled: a.multiplied(by: -2),
            dot: a.dot(b),
            length: a.length,
            normalized: a.normalized(),
            clamped: SimVec2(x: -3, y: 2).clamped(min: SimVec2(x: -1, y: -1), max: SimVec2(x: 1, y: 1))
        )
    }

    let result1 = computeOperations()
    let result2 = computeOperations()

    #expect(result1.add == result2.add)
    #expect(result1.sub == result2.sub)
    #expect(result1.scaled == result2.scaled)
    #expect(result1.dot == result2.dot)
    #expect(result1.length == result2.length)
    #expect(result1.normalized == result2.normalized)
    #expect(result1.clamped == result2.clamped)
}

// MARK: - SimVec3 Determinism Tests

@Test func simVec3DotCrossAndClampAreDeterministic() async throws {
    func computeOperations() -> (dot: Float, cross1: SimVec3, cross2: SimVec3, length: Float, normalizedLength: Float, clampedMag: SimVec3, componentClamp: SimVec3) {
        let forward = SimVec3.forward
        let right = SimVec3.right
        let up = SimVec3.up
        let vector = SimVec3(x: 3, y: 4, z: 12)

        return (
            dot: right.dot(forward),
            cross1: right.cross(forward),
            cross2: up.cross(right),
            length: vector.length,
            normalizedLength: vector.normalized().length,
            clampedMag: vector.clampedMagnitude(maxLength: 5),
            componentClamp: vector.clamped(min: SimVec3(x: -1, y: -2, z: -3), max: SimVec3(x: 2, y: 2, z: 10))
        )
    }

    let result1 = computeOperations()
    let result2 = computeOperations()

    #expect(result1.dot == result2.dot)
    #expect(result1.cross1 == result2.cross1)
    #expect(result1.cross2 == result2.cross2)
    #expect(result1.length == result2.length)
    #expect(result1.normalizedLength == result2.normalizedLength)
    #expect(result1.clampedMag == result2.clampedMag)
    #expect(result1.componentClamp == result2.componentClamp)
}

// MARK: - SimAngle Determinism Tests

@Test func simAngleConversionsAndWrappingAreDeterministic() async throws {
    func computeOperations() -> (radians: Float, degrees: Float, wrapped: SimAngle, delta: Float, interpolated: SimAngle) {
        let angle = SimAngle(degrees: 180)
        let wrapped = SimAngle(radians: Float.pi * 3).wrapped()
        let delta = SimAngle(degrees: 170).deltaRadians(to: SimAngle(degrees: -170))
        let interpolated = SimAngle(degrees: 170).lerp(to: SimAngle(degrees: -170), t: 0.5)

        return (
            radians: angle.radians,
            degrees: angle.degrees,
            wrapped: wrapped,
            delta: delta,
            interpolated: interpolated
        )
    }

    let result1 = computeOperations()
    let result2 = computeOperations()

    #expect(result1.radians == result2.radians)
    #expect(result1.degrees == result2.degrees)
    #expect(result1.wrapped == result2.wrapped)
    #expect(result1.delta == result2.delta)
    #expect(result1.interpolated == result2.interpolated)
}

// MARK: - SimTransform Determinism Tests

@Test func simTransformCompositionIsDeterministic() async throws {
    func computeComposition() -> SimTransform {
        let parent = SimTransform(
            position: SimVec3(x: 2, y: 1, z: -3),
            rotation: SimAngle(degrees: 90),
            scale: SimVec3(x: 2, y: 1, z: 2)
        )
        let child = SimTransform(
            position: SimVec3(x: 0, y: 2, z: 1),
            rotation: SimAngle(degrees: -45),
            scale: SimVec3(x: 0.5, y: 1, z: 0.5)
        )
        return parent.composed(with: child)
    }

    let result1 = computeComposition()
    let result2 = computeComposition()
    #expect(result1 == result2)
}

@Test func simTransformInverseRoundTripIsDeterministic() async throws {
    func computeRoundTrip() -> (worldPoint: SimVec3, recovered: SimVec3, doubleInverse: SimTransform) {
        let transform = SimTransform(
            position: SimVec3(x: 2, y: 1, z: -3),
            rotation: SimAngle(degrees: 90),
            scale: SimVec3(x: 2, y: 1, z: 2)
        )
        let point = SimVec3(x: -0.5, y: 0.25, z: 1.5)
        let worldPoint = transform.applying(to: point)
        let recovered = transform.inverted().applying(to: worldPoint)
        let doubleInverse = transform.inverted().inverted()

        return (worldPoint: worldPoint, recovered: recovered, doubleInverse: doubleInverse)
    }

    let result1 = computeRoundTrip()
    let result2 = computeRoundTrip()

    #expect(result1.worldPoint == result2.worldPoint)
    #expect(result1.recovered == result2.recovered)
    #expect(result1.doubleInverse == result2.doubleInverse)
}

@Test func simTransformInverseHandlesNonUniformScaleAndRotation() async throws {
    func computeRoundTrip() -> (worldPoint: SimVec3, recovered: SimVec3) {
        let transform = SimTransform(
            position: SimVec3(x: 1, y: 2, z: 3),
            rotation: SimAngle(degrees: 45),
            scale: SimVec3(x: 2, y: 3, z: 4)
        )
        let point = SimVec3(x: -2.5, y: 1.25, z: 0.75)
        let worldPoint = transform.applying(to: point)
        let recovered = transform.inverted().applying(to: worldPoint)

        return (worldPoint: worldPoint, recovered: recovered)
    }

    let result1 = computeRoundTrip()
    let result2 = computeRoundTrip()

    #expect(result1.worldPoint == result2.worldPoint)
    #expect(result1.recovered == result2.recovered)
}

@Test func simTransformApplyingToZeroGivesPosition() async throws {
    func computeOriginTransform() -> (worldOrigin: SimVec3, recoveredOrigin: SimVec3) {
        let transform = SimTransform(
            position: SimVec3(x: 1, y: 2, z: 3),
            rotation: SimAngle(degrees: 45),
            scale: SimVec3(x: 2, y: 3, z: 4)
        )
        let worldOrigin = transform.applying(to: .zero)
        let recoveredOrigin = transform.inverted().applying(to: worldOrigin)

        return (worldOrigin: worldOrigin, recoveredOrigin: recoveredOrigin)
    }

    let result1 = computeOriginTransform()
    let result2 = computeOriginTransform()

    #expect(result1.worldOrigin == result2.worldOrigin)
    #expect(result1.recoveredOrigin == result2.recoveredOrigin)
}

@Test func simTransformInterpolationIsDeterministic() async throws {
    func computeInterpolation() -> SimTransform {
        let start = SimTransform(
            position: SimVec3(x: 0, y: 0, z: 0),
            rotation: SimAngle(degrees: -45),
            scale: SimVec3(x: 1, y: 1, z: 1)
        )
        let end = SimTransform(
            position: SimVec3(x: 10, y: 5, z: -10),
            rotation: SimAngle(degrees: 45),
            scale: SimVec3(x: 2, y: 3, z: 4)
        )
        return start.interpolated(to: end, t: 0.5)
    }

    let result1 = computeInterpolation()
    let result2 = computeInterpolation()
    #expect(result1 == result2)
}
