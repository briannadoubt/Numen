import Foundation
import NumenCore

// MARK: - Shape Collision

/// Collision detection between pairs of collision shapes.
/// Returns contact manifolds with contact points, normals, and penetration depths.
public enum ShapeCollision {

    // MARK: - Sphere vs Sphere

    /// Tests collision between two spheres.
    public static func sphereVsSphere(
        _ sphereA: SphereShape, transformA: SimTransform,
        _ sphereB: SphereShape, transformB: SimTransform
    ) -> ContactManifold? {
        let centerA = sphereA.worldCenter(at: transformA)
        let centerB = sphereB.worldCenter(at: transformB)

        let delta = centerB - centerA
        let distanceSquared = delta.lengthSquared
        let combinedRadius = sphereA.radius + sphereB.radius

        if distanceSquared > combinedRadius * combinedRadius {
            return nil // No collision
        }

        let distance = sqrt(distanceSquared)
        let penetration = combinedRadius - distance

        let normal: SimVec3
        if distance > SimMath.defaultTolerance {
            normal = delta * (1.0 / distance)
        } else {
            // Spheres are at same position, use arbitrary normal
            normal = SimVec3(x: 0, y: 1, z: 0)
        }

        let contactPoint = centerA + normal * (sphereA.radius - penetration * 0.5)

        return ContactManifold(point: ContactPoint(
            position: contactPoint,
            normal: normal,
            depth: penetration
        ))
    }

    // MARK: - Sphere vs Plane

    /// Tests collision between a sphere and an infinite plane.
    public static func sphereVsPlane(
        _ sphere: SphereShape, transformA: SimTransform,
        _ plane: PlaneShape, transformB: SimTransform
    ) -> ContactManifold? {
        let center = sphere.worldCenter(at: transformA)
        let signedDistance = plane.signedDistance(to: center)

        if signedDistance > sphere.radius {
            return nil // No collision
        }

        let penetration = sphere.radius - signedDistance
        let contactPoint = center - plane.normal * signedDistance

        return ContactManifold(point: ContactPoint(
            position: contactPoint,
            normal: plane.normal,
            depth: penetration
        ))
    }

    // MARK: - Sphere vs Box

    /// Tests collision between a sphere and an oriented box.
    public static func sphereVsBox(
        _ sphere: SphereShape, transformA: SimTransform,
        _ box: BoxShape, transformB: SimTransform
    ) -> ContactManifold? {
        let sphereCenter = sphere.worldCenter(at: transformA)
        let closestPoint = box.closestPoint(to: sphereCenter, at: transformB)

        let delta = sphereCenter - closestPoint
        let distanceSquared = delta.lengthSquared

        if distanceSquared > sphere.radius * sphere.radius {
            return nil // No collision
        }

        let distance = sqrt(distanceSquared)

        let normal: SimVec3
        let penetration: Float

        if distance > SimMath.defaultTolerance {
            normal = delta * (1.0 / distance)
            penetration = sphere.radius - distance
        } else {
            // Sphere center is inside box, find the closest face
            let boxCenter = box.worldCenter(at: transformB)
            let toSphere = sphereCenter - boxCenter
            let localToSphere = transformB.inverseTransformDirection(toSphere)

            // Find which face is closest
            let distX = box.halfExtents.x - abs(localToSphere.x)
            let distY = box.halfExtents.y - abs(localToSphere.y)
            let distZ = box.halfExtents.z - abs(localToSphere.z)

            var localNormal = SimVec3.zero
            if distX <= distY && distX <= distZ {
                localNormal.x = localToSphere.x >= 0 ? 1 : -1
                penetration = distX + sphere.radius
            } else if distY <= distX && distY <= distZ {
                localNormal.y = localToSphere.y >= 0 ? 1 : -1
                penetration = distY + sphere.radius
            } else {
                localNormal.z = localToSphere.z >= 0 ? 1 : -1
                penetration = distZ + sphere.radius
            }

            normal = transformB.transformDirection(localNormal)
        }

        let contactPoint = closestPoint

        return ContactManifold(point: ContactPoint(
            position: contactPoint,
            normal: normal,
            depth: penetration
        ))
    }

    // MARK: - Sphere vs Capsule

    /// Tests collision between a sphere and a capsule.
    public static func sphereVsCapsule(
        _ sphere: SphereShape, transformA: SimTransform,
        _ capsule: CapsuleShape, transformB: SimTransform
    ) -> ContactManifold? {
        let sphereCenter = sphere.worldCenter(at: transformA)
        let capsuleCenter = capsule.worldCenter(at: transformB)

        // Find closest point on capsule axis to sphere center
        let axisPoint = capsule.closestPointOnAxis(to: sphereCenter, worldCenter: capsuleCenter)

        let delta = sphereCenter - axisPoint
        let distanceSquared = delta.lengthSquared
        let combinedRadius = sphere.radius + capsule.radius

        if distanceSquared > combinedRadius * combinedRadius {
            return nil // No collision
        }

        let distance = sqrt(distanceSquared)
        let penetration = combinedRadius - distance

        let normal: SimVec3
        if distance > SimMath.defaultTolerance {
            normal = delta * (1.0 / distance)
        } else {
            normal = SimVec3(x: 1, y: 0, z: 0) // Arbitrary
        }

        let contactPoint = axisPoint + normal * capsule.radius

        return ContactManifold(point: ContactPoint(
            position: contactPoint,
            normal: normal,
            depth: penetration
        ))
    }

    // MARK: - Capsule vs Capsule

    /// Tests collision between two capsules.
    public static func capsuleVsCapsule(
        _ capsuleA: CapsuleShape, transformA: SimTransform,
        _ capsuleB: CapsuleShape, transformB: SimTransform
    ) -> ContactManifold? {
        let segA = capsuleA.axisSegment(at: transformA)
        let segB = capsuleB.axisSegment(at: transformB)

        // Find closest points between the two axis segments
        let (closestA, closestB) = CapsuleShape.closestPointsBetweenSegments(
            p1: segA.start, q1: segA.end,
            p2: segB.start, q2: segB.end
        )

        let delta = closestB - closestA
        let distanceSquared = delta.lengthSquared
        let combinedRadius = capsuleA.radius + capsuleB.radius

        if distanceSquared > combinedRadius * combinedRadius {
            return nil // No collision
        }

        let distance = sqrt(distanceSquared)
        let penetration = combinedRadius - distance

        let normal: SimVec3
        if distance > SimMath.defaultTolerance {
            normal = delta * (1.0 / distance)
        } else {
            normal = SimVec3(x: 1, y: 0, z: 0) // Arbitrary
        }

        let contactPoint = closestA + normal * capsuleA.radius

        return ContactManifold(point: ContactPoint(
            position: contactPoint,
            normal: normal,
            depth: penetration
        ))
    }

    // MARK: - Capsule vs Plane

    /// Tests collision between a capsule and an infinite plane.
    public static func capsuleVsPlane(
        _ capsule: CapsuleShape, transformA: SimTransform,
        _ plane: PlaneShape, transformB: SimTransform
    ) -> ContactManifold? {
        let centers = capsule.hemisphereCenters(at: transformA)

        let distTop = plane.signedDistance(to: centers.top)
        let distBottom = plane.signedDistance(to: centers.bottom)

        // Check if either hemisphere intersects the plane
        if distTop > capsule.radius && distBottom > capsule.radius {
            return nil // No collision
        }

        var points: [ContactPoint] = []

        if distBottom <= capsule.radius {
            let penetration = capsule.radius - distBottom
            let contactPoint = centers.bottom - plane.normal * distBottom
            points.append(ContactPoint(
                position: contactPoint,
                normal: plane.normal,
                depth: penetration
            ))
        }

        if distTop <= capsule.radius && distTop != distBottom {
            let penetration = capsule.radius - distTop
            let contactPoint = centers.top - plane.normal * distTop
            points.append(ContactPoint(
                position: contactPoint,
                normal: plane.normal,
                depth: penetration
            ))
        }

        guard !points.isEmpty else { return nil }

        return ContactManifold(points: points, normal: plane.normal)
    }

    // MARK: - Box vs Plane

    /// Tests collision between an oriented box and an infinite plane.
    public static func boxVsPlane(
        _ box: BoxShape, transformA: SimTransform,
        _ plane: PlaneShape, transformB: SimTransform
    ) -> ContactManifold? {
        let corners = box.corners(at: transformA)
        var points: [ContactPoint] = []

        for corner in corners {
            let signedDist = plane.signedDistance(to: corner)
            if signedDist < SimMath.defaultTolerance {
                let penetration = -signedDist
                let contactPoint = corner - plane.normal * signedDist
                points.append(ContactPoint(
                    position: contactPoint,
                    normal: plane.normal,
                    depth: penetration
                ))
            }
        }

        guard !points.isEmpty else { return nil }

        return ContactManifold(points: points, normal: plane.normal)
    }

    // MARK: - Box vs Box (SAT)

    /// Tests collision between two oriented boxes using Separating Axis Theorem.
    public static func boxVsBox(
        _ boxA: BoxShape, transformA: SimTransform,
        _ boxB: BoxShape, transformB: SimTransform
    ) -> ContactManifold? {
        let centerA = boxA.worldCenter(at: transformA)
        let centerB = boxB.worldCenter(at: transformB)
        let axesA = boxA.axes(at: transformA)
        let axesB = boxB.axes(at: transformB)

        let toB = centerB - centerA

        var minPenetration: Float = .greatestFiniteMagnitude
        var minAxis = SimVec3.zero

        // Test 6 face axes (3 from each box)
        for axis in axesA + axesB {
            if let penetration = testSATAxis(
                axis: axis,
                boxA: boxA, transformA: transformA,
                boxB: boxB, transformB: transformB,
                centerDiff: toB
            ) {
                if penetration < minPenetration {
                    minPenetration = penetration
                    minAxis = axis
                }
            } else {
                return nil // Separating axis found
            }
        }

        // Test 9 edge cross-product axes
        for axisA in axesA {
            for axisB in axesB {
                let crossAxis = axisA.cross(axisB)
                let crossLen = crossAxis.length
                if crossLen > SimMath.defaultTolerance {
                    let normalizedCross = crossAxis * (1.0 / crossLen)
                    if let penetration = testSATAxis(
                        axis: normalizedCross,
                        boxA: boxA, transformA: transformA,
                        boxB: boxB, transformB: transformB,
                        centerDiff: toB
                    ) {
                        if penetration < minPenetration {
                            minPenetration = penetration
                            minAxis = normalizedCross
                        }
                    } else {
                        return nil // Separating axis found
                    }
                }
            }
        }

        // Ensure normal points from A to B
        if minAxis.dot(toB) < 0 {
            minAxis = minAxis * -1
        }

        // Generate contact points
        let contactPoints = generateBoxBoxContacts(
            boxA: boxA, transformA: transformA,
            boxB: boxB, transformB: transformB,
            normal: minAxis,
            penetration: minPenetration
        )

        return ContactManifold(points: contactPoints, normal: minAxis)
    }

    // MARK: - SAT Helpers

    /// Tests a single axis for box-box SAT.
    /// Returns penetration if overlapping, nil if separated.
    private static func testSATAxis(
        axis: SimVec3,
        boxA: BoxShape, transformA: SimTransform,
        boxB: BoxShape, transformB: SimTransform,
        centerDiff: SimVec3
    ) -> Float? {
        let axesA = boxA.axes(at: transformA)
        let axesB = boxB.axes(at: transformB)

        // Project half extents onto axis
        let extentA = abs(axesA[0].dot(axis)) * boxA.halfExtents.x +
                      abs(axesA[1].dot(axis)) * boxA.halfExtents.y +
                      abs(axesA[2].dot(axis)) * boxA.halfExtents.z

        let extentB = abs(axesB[0].dot(axis)) * boxB.halfExtents.x +
                      abs(axesB[1].dot(axis)) * boxB.halfExtents.y +
                      abs(axesB[2].dot(axis)) * boxB.halfExtents.z

        let separation = abs(centerDiff.dot(axis))
        let overlap = extentA + extentB - separation

        if overlap < 0 {
            return nil // Separated on this axis
        }

        return overlap
    }

    /// Generates contact points for box-box collision.
    private static func generateBoxBoxContacts(
        boxA: BoxShape, transformA: SimTransform,
        boxB: BoxShape, transformB: SimTransform,
        normal: SimVec3,
        penetration: Float
    ) -> [ContactPoint] {
        // For simplicity, use closest points approach
        // A more sophisticated implementation would clip faces

        let centerA = boxA.worldCenter(at: transformA)
        let centerB = boxB.worldCenter(at: transformB)

        // Find the closest points on each box to the other's center
        let closestOnA = boxA.closestPoint(to: centerB, at: transformA)
        let closestOnB = boxB.closestPoint(to: centerA, at: transformB)

        // Average for contact point
        let contactPoint = (closestOnA + closestOnB) * 0.5

        return [ContactPoint(
            position: contactPoint,
            normal: normal,
            depth: penetration
        )]
    }

    // MARK: - Generic Dispatch

    /// Tests collision between two shapes of any type.
    /// Dispatches to the appropriate specialized function.
    public static func test(
        _ shapeA: any CollisionShape, transformA: SimTransform,
        _ shapeB: any CollisionShape, transformB: SimTransform
    ) -> ContactManifold? {
        // Dispatch based on shape types
        switch (shapeA.shapeType, shapeB.shapeType) {
        case (.sphere, .sphere):
            guard let a = shapeA as? SphereShape, let b = shapeB as? SphereShape else { return nil }
            return sphereVsSphere(a, transformA: transformA, b, transformB: transformB)

        case (.sphere, .plane):
            guard let a = shapeA as? SphereShape, let b = shapeB as? PlaneShape else { return nil }
            return sphereVsPlane(a, transformA: transformA, b, transformB: transformB)

        case (.plane, .sphere):
            guard let a = shapeA as? PlaneShape, let b = shapeB as? SphereShape else { return nil }
            if let result = sphereVsPlane(b, transformA: transformB, a, transformB: transformA) {
                return flipManifold(result)
            }
            return nil

        case (.sphere, .box):
            guard let a = shapeA as? SphereShape, let b = shapeB as? BoxShape else { return nil }
            return sphereVsBox(a, transformA: transformA, b, transformB: transformB)

        case (.box, .sphere):
            guard let a = shapeA as? BoxShape, let b = shapeB as? SphereShape else { return nil }
            if let result = sphereVsBox(b, transformA: transformB, a, transformB: transformA) {
                return flipManifold(result)
            }
            return nil

        case (.sphere, .capsule):
            guard let a = shapeA as? SphereShape, let b = shapeB as? CapsuleShape else { return nil }
            return sphereVsCapsule(a, transformA: transformA, b, transformB: transformB)

        case (.capsule, .sphere):
            guard let a = shapeA as? CapsuleShape, let b = shapeB as? SphereShape else { return nil }
            if let result = sphereVsCapsule(b, transformA: transformB, a, transformB: transformA) {
                return flipManifold(result)
            }
            return nil

        case (.capsule, .capsule):
            guard let a = shapeA as? CapsuleShape, let b = shapeB as? CapsuleShape else { return nil }
            return capsuleVsCapsule(a, transformA: transformA, b, transformB: transformB)

        case (.capsule, .plane):
            guard let a = shapeA as? CapsuleShape, let b = shapeB as? PlaneShape else { return nil }
            return capsuleVsPlane(a, transformA: transformA, b, transformB: transformB)

        case (.plane, .capsule):
            guard let a = shapeA as? PlaneShape, let b = shapeB as? CapsuleShape else { return nil }
            if let result = capsuleVsPlane(b, transformA: transformB, a, transformB: transformA) {
                return flipManifold(result)
            }
            return nil

        case (.box, .plane):
            guard let a = shapeA as? BoxShape, let b = shapeB as? PlaneShape else { return nil }
            return boxVsPlane(a, transformA: transformA, b, transformB: transformB)

        case (.plane, .box):
            guard let a = shapeA as? PlaneShape, let b = shapeB as? BoxShape else { return nil }
            if let result = boxVsPlane(b, transformA: transformB, a, transformB: transformA) {
                return flipManifold(result)
            }
            return nil

        case (.box, .box):
            guard let a = shapeA as? BoxShape, let b = shapeB as? BoxShape else { return nil }
            return boxVsBox(a, transformA: transformA, b, transformB: transformB)

        default:
            // Unsupported combination
            return nil
        }
    }

    /// Flips a contact manifold (swaps normal direction).
    private static func flipManifold(_ manifold: ContactManifold) -> ContactManifold {
        let flippedPoints = manifold.points.map { point in
            ContactPoint(
                position: point.position,
                normal: point.normal * -1,
                depth: point.depth
            )
        }
        return ContactManifold(points: flippedPoints, normal: manifold.normal * -1)
    }
}
