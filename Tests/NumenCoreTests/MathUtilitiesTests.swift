import Foundation
import Testing
@testable import NumenCore

@Test func simVec2ArithmeticFixtures() async throws {
    let a = SimVec2(x: 0.25, y: -1.5)
    let b = SimVec2(x: -2, y: 0.5)

    #expect((a + b).almostEquals(SimVec2(x: -1.75, y: -1.0)))
    #expect((a - b).almostEquals(SimVec2(x: 2.25, y: -2.0)))

    let scaled = a.multiplied(by: -2)
    #expect(scaled.almostEquals(SimVec2(x: -0.5, y: 3.0)))

    MathAssert.almostEqual(a.dot(b), -1.25)
    MathAssert.almostEqual(a.length, 1.5206906, tolerance: 1e-6)

    let normalized = a.normalized()
    MathAssert.almostEqual(normalized.length, 1)

    let clamped = SimVec2(x: -3, y: 2).clamped(min: SimVec2(x: -1, y: -1), max: SimVec2(x: 1, y: 1))
    #expect(clamped.almostEquals(SimVec2(x: -1, y: 1)))
}

@Test func simVec3DotCrossAndClamp() async throws {
    let forward = SimVec3.forward
    let right = SimVec3.right
    let up = SimVec3.up

    MathAssert.almostEqual(right.dot(forward), 0)
    #expect(right.cross(forward).almostEquals(SimVec3(x: 0, y: -1, z: 0)))
    #expect(up.cross(right).almostEquals(SimVec3(x: 0, y: 0, z: -1)))

    let vector = SimVec3(x: 3, y: 4, z: 12)
    MathAssert.almostEqual(vector.length, 13)
    MathAssert.almostEqual(vector.normalized().length, 1)

    let clamped = vector.clampedMagnitude(maxLength: 5)
    MathAssert.almostEqual(clamped.length, 5)

    let componentClamp = vector.clamped(min: SimVec3(x: -1, y: -2, z: -3), max: SimVec3(x: 2, y: 2, z: 10))
    #expect(componentClamp.almostEquals(SimVec3(x: 2, y: 2, z: 10)))
}

@Test func simAngleConversionsAndWrapping() async throws {
    let angle = SimAngle(degrees: 180)
    MathAssert.almostEqual(angle.radians, Float.pi)
    MathAssert.almostEqual(angle.degrees, 180)

    let wrapped = SimAngle(radians: Float.pi * 3).wrapped()
    MathAssert.almostEqual(wrapped.radians, Float.pi)

    let delta = SimAngle(degrees: 170).deltaRadians(to: SimAngle(degrees: -170))
    MathAssert.almostEqual(delta * 180 / Float.pi, 20)

    let interpolated = SimAngle(degrees: 170).lerp(to: SimAngle(degrees: -170), t: 0.5)
    MathAssert.almostEqual(interpolated.degrees, 180)
}

@Test func simTransformCompositionAndInverse() async throws {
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

    let composed = parent.composed(with: child)

    #expect(composed.position.almostEquals(SimVec3(x: 4, y: 3, z: -3)))
    MathAssert.almostEqual(composed.rotation.degrees, 45)
    #expect(composed.scale.almostEquals(SimVec3.one))

    let roundTripPoint = SimVec3(x: -0.5, y: 0.25, z: 1.5)
    let worldPoint = parent.applying(to: roundTripPoint)
    let recovered = parent.inverted().applying(to: worldPoint)
    #expect(recovered.almostEquals(roundTripPoint))

    #expect(parent.inverted().inverted().almostEquals(parent))
}

@Test func simTransformInverseHandlesNonUniformScaleAndRotation() async throws {
    let transform = SimTransform(
        position: SimVec3(x: 1, y: 2, z: 3),
        rotation: SimAngle(degrees: 45),
        scale: SimVec3(x: 2, y: 3, z: 4)
    )

    let point = SimVec3(x: -2.5, y: 1.25, z: 0.75)
    let worldPoint = transform.applying(to: point)
    let recovered = transform.inverted().applying(to: worldPoint)

    #expect(recovered.almostEquals(point))
}

@Test func simTransformInverseTranslationRespectsRotationAndScaleOrder() async throws {
    let transform = SimTransform(
        position: SimVec3(x: 1, y: 2, z: 3),
        rotation: SimAngle(degrees: 45),
        scale: SimVec3(x: 2, y: 3, z: 4)
    )

    let worldOrigin = transform.applying(to: .zero)
    #expect(worldOrigin.almostEquals(transform.position))

    let recoveredOrigin = transform.inverted().applying(to: worldOrigin)
    #expect(recoveredOrigin.almostEquals(.zero))
}

@Test func simTransformInterpolationIsDeterministic() async throws {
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

    let midpoint = start.interpolated(to: end, t: 0.5)
    #expect(midpoint.position.almostEquals(SimVec3(x: 5, y: 2.5, z: -5)))
    MathAssert.almostEqual(midpoint.rotation.degrees, 0)
    #expect(midpoint.scale.almostEquals(SimVec3(x: 1.5, y: 2, z: 2.5)))
}
