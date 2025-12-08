import Testing
import NumenCore
@testable import NumenSimulation

// MARK: - Sphere Shape Tests

@Suite("SphereShape Tests")
struct SphereShapeTests {
    @Test("Sphere bounding box at origin")
    func boundingBoxAtOrigin() {
        let sphere = SphereShape(radius: 1.0)
        let transform = SimTransform.identity
        let bounds = sphere.boundingBox(at: transform)

        #expect(bounds.center == SimVec3.zero)
        #expect(bounds.halfExtents.x == 1.0)
        #expect(bounds.halfExtents.y == 1.0)
        #expect(bounds.halfExtents.z == 1.0)
    }

    @Test("Sphere bounding box with offset")
    func boundingBoxWithOffset() {
        let sphere = SphereShape(radius: 2.0, center: SimVec3(x: 1, y: 0, z: 0))
        let transform = SimTransform(position: SimVec3(x: 10, y: 0, z: 0))
        let bounds = sphere.boundingBox(at: transform)

        #expect(bounds.center.x == 11.0)
        #expect(bounds.halfExtents.x == 2.0)
    }

    @Test("Sphere support function")
    func supportFunction() {
        let sphere = SphereShape(radius: 1.0)
        let transform = SimTransform.identity

        let supportRight = sphere.support(direction: SimVec3(x: 1, y: 0, z: 0), at: transform)
        #expect(abs(supportRight.x - 1.0) < 0.001)

        let supportUp = sphere.support(direction: SimVec3(x: 0, y: 1, z: 0), at: transform)
        #expect(abs(supportUp.y - 1.0) < 0.001)
    }

    @Test("Sphere contains point")
    func containsPoint() {
        let sphere = SphereShape(radius: 1.0)
        let transform = SimTransform.identity

        #expect(sphere.contains(point: SimVec3.zero, at: transform))
        #expect(sphere.contains(point: SimVec3(x: 0.5, y: 0, z: 0), at: transform))
        #expect(!sphere.contains(point: SimVec3(x: 2, y: 0, z: 0), at: transform))
    }

    @Test("Sphere closest point")
    func closestPoint() {
        let sphere = SphereShape(radius: 1.0)
        let transform = SimTransform.identity

        // Point outside - closest is on surface
        let closest = sphere.closestPoint(to: SimVec3(x: 3, y: 0, z: 0), at: transform)
        #expect(abs(closest.x - 1.0) < 0.001)
        #expect(abs(closest.y) < 0.001)

        // Point inside - closest is on surface in same direction
        let closestInside = sphere.closestPoint(to: SimVec3(x: 0.5, y: 0, z: 0), at: transform)
        #expect(abs(closestInside.x - 1.0) < 0.001)
    }
}

// MARK: - Box Shape Tests

@Suite("BoxShape Tests")
struct BoxShapeTests {
    @Test("Box bounding box at origin")
    func boundingBoxAtOrigin() {
        let box = BoxShape(halfExtents: SimVec3(x: 1, y: 2, z: 3))
        let transform = SimTransform.identity
        let bounds = box.boundingBox(at: transform)

        #expect(bounds.center == SimVec3.zero)
        #expect(bounds.halfExtents.x == 1.0)
        #expect(bounds.halfExtents.y == 2.0)
        #expect(bounds.halfExtents.z == 3.0)
    }

    @Test("Box bounding box rotated 45 degrees")
    func boundingBoxRotated() {
        let box = BoxShape(halfExtents: SimVec3(x: 1, y: 1, z: 0.5))
        let transform = SimTransform(rotation: SimAngle(degrees: 45))
        let bounds = box.boundingBox(at: transform)

        // Rotated 45 degrees: extentX = halfX * |cos(45)| + halfZ * |sin(45)|
        let cos45: Float = 0.7071068 // cos(45 degrees)
        let sin45: Float = 0.7071068 // sin(45 degrees)
        let expectedExtentX = 1.0 * cos45 + 0.5 * sin45 // ~1.06
        #expect(abs(bounds.halfExtents.x - expectedExtentX) < 0.01)
        #expect(bounds.halfExtents.y == 1.0) // Y unchanged
    }

    @Test("Box support function")
    func supportFunction() {
        let box = BoxShape(halfExtents: SimVec3(x: 1, y: 2, z: 3))
        let transform = SimTransform.identity

        let supportRight = box.support(direction: SimVec3(x: 1, y: 0, z: 0), at: transform)
        #expect(supportRight.x == 1.0)

        let supportCorner = box.support(direction: SimVec3(x: 1, y: 1, z: 1), at: transform)
        #expect(supportCorner.x == 1.0)
        #expect(supportCorner.y == 2.0)
        #expect(supportCorner.z == 3.0)
    }

    @Test("Box contains point")
    func containsPoint() {
        let box = BoxShape(halfExtents: SimVec3(x: 1, y: 1, z: 1))
        let transform = SimTransform.identity

        #expect(box.contains(point: SimVec3.zero, at: transform))
        #expect(box.contains(point: SimVec3(x: 0.9, y: 0.9, z: 0.9), at: transform))
        #expect(!box.contains(point: SimVec3(x: 2, y: 0, z: 0), at: transform))
    }

    @Test("Box corners")
    func corners() {
        let box = BoxShape(halfExtents: SimVec3(x: 1, y: 1, z: 1))
        let transform = SimTransform.identity
        let corners = box.corners(at: transform)

        #expect(corners.count == 8)
        // All corners should be at distance sqrt(3) from origin
        let expectedDist = Float(3).squareRoot()
        for corner in corners {
            #expect(abs(corner.length - expectedDist) < 0.001)
        }
    }

    @Test("Box axes")
    func axes() {
        let box = BoxShape(halfExtents: SimVec3(x: 1, y: 1, z: 1))
        let transform = SimTransform.identity
        let axes = box.axes(at: transform)

        #expect(axes.count == 3)
        #expect(axes[0] == SimVec3(x: 1, y: 0, z: 0))
        #expect(axes[1] == SimVec3(x: 0, y: 1, z: 0))
        #expect(axes[2] == SimVec3(x: 0, y: 0, z: 1))
    }

    @Test("Box closest point outside")
    func closestPointOutside() {
        let box = BoxShape(halfExtents: SimVec3(x: 1, y: 1, z: 1))
        let transform = SimTransform.identity

        let closest = box.closestPoint(to: SimVec3(x: 3, y: 0, z: 0), at: transform)
        #expect(closest.x == 1.0)
        #expect(closest.y == 0.0)
        #expect(closest.z == 0.0)
    }

    @Test("Box closest point inside")
    func closestPointInside() {
        let box = BoxShape(halfExtents: SimVec3(x: 1, y: 1, z: 1))
        let transform = SimTransform.identity

        // Point inside near +X face
        let closest = box.closestPoint(to: SimVec3(x: 0.9, y: 0, z: 0), at: transform)
        #expect(closest.x == 1.0) // Pushed to +X face
    }
}

// MARK: - Capsule Shape Tests

@Suite("CapsuleShape Tests")
struct CapsuleShapeTests {
    @Test("Capsule total height")
    func totalHeight() {
        let capsule = CapsuleShape(radius: 0.5, cylinderHeight: 1.0)
        #expect(capsule.totalHeight == 2.0) // 1.0 + 2*0.5
    }

    @Test("Capsule bounding box")
    func boundingBox() {
        let capsule = CapsuleShape(radius: 0.5, totalHeight: 2.0)
        let transform = SimTransform.identity
        let bounds = capsule.boundingBox(at: transform)

        #expect(bounds.halfExtents.x == 0.5)
        #expect(bounds.halfExtents.y == 1.0) // half total height
        #expect(bounds.halfExtents.z == 0.5)
    }

    @Test("Capsule hemisphere centers")
    func hemisphereCenters() {
        let capsule = CapsuleShape(radius: 0.5, cylinderHeight: 2.0)
        let transform = SimTransform.identity
        let centers = capsule.hemisphereCenters(at: transform)

        #expect(centers.top.y == 1.0)
        #expect(centers.bottom.y == -1.0)
    }

    @Test("Capsule contains point")
    func containsPoint() {
        let capsule = CapsuleShape(radius: 1.0, cylinderHeight: 2.0)
        let transform = SimTransform.identity

        // Center
        #expect(capsule.contains(point: SimVec3.zero, at: transform))
        // Inside cylinder
        #expect(capsule.contains(point: SimVec3(x: 0.5, y: 0.5, z: 0), at: transform))
        // Inside top hemisphere
        #expect(capsule.contains(point: SimVec3(x: 0, y: 1.5, z: 0), at: transform))
        // Outside
        #expect(!capsule.contains(point: SimVec3(x: 2, y: 0, z: 0), at: transform))
    }

    @Test("Capsule axis segment")
    func axisSegment() {
        let capsule = CapsuleShape(radius: 0.5, cylinderHeight: 2.0)
        let transform = SimTransform.identity
        let segment = capsule.axisSegment(at: transform)

        #expect(segment.start.y == -1.0)
        #expect(segment.end.y == 1.0)
    }

    @Test("Closest points between parallel segments")
    func closestPointsParallelSegments() {
        // Two parallel vertical segments
        let (c1, c2) = CapsuleShape.closestPointsBetweenSegments(
            p1: SimVec3(x: 0, y: -1, z: 0), q1: SimVec3(x: 0, y: 1, z: 0),
            p2: SimVec3(x: 2, y: -1, z: 0), q2: SimVec3(x: 2, y: 1, z: 0)
        )

        // Closest points should be at same Y level
        #expect(abs(c1.y - c2.y) < 0.001)
    }

    @Test("Closest points between perpendicular segments")
    func closestPointsPerpendicularSegments() {
        // Vertical and horizontal segments
        let (c1, c2) = CapsuleShape.closestPointsBetweenSegments(
            p1: SimVec3(x: 0, y: -1, z: 0), q1: SimVec3(x: 0, y: 1, z: 0),
            p2: SimVec3(x: -1, y: 0, z: 0), q2: SimVec3(x: 1, y: 0, z: 0)
        )

        // Should meet at origin
        #expect(c1.length < 0.001)
        #expect(c2.length < 0.001)
    }
}

// MARK: - Plane Shape Tests

@Suite("PlaneShape Tests")
struct PlaneShapeTests {
    @Test("Ground plane creation")
    func groundPlane() {
        let plane = PlaneShape.ground(height: 0)
        #expect(plane.normal == SimVec3(x: 0, y: 1, z: 0))
        #expect(plane.distance == 0)
    }

    @Test("Plane signed distance")
    func signedDistance() {
        let plane = PlaneShape.ground(height: 0)

        #expect(plane.signedDistance(to: SimVec3(x: 0, y: 1, z: 0)) == 1.0)
        #expect(plane.signedDistance(to: SimVec3(x: 0, y: -1, z: 0)) == -1.0)
        #expect(plane.signedDistance(to: SimVec3.zero) == 0.0)
    }

    @Test("Plane side of point")
    func sideOfPoint() {
        let plane = PlaneShape.ground(height: 0)

        #expect(plane.side(of: SimVec3(x: 0, y: 1, z: 0)) == 1)
        #expect(plane.side(of: SimVec3(x: 0, y: -1, z: 0)) == -1)
        #expect(plane.side(of: SimVec3.zero) == 0)
    }

    @Test("Plane project point")
    func projectPoint() {
        let plane = PlaneShape.ground(height: 0)
        let projected = plane.project(SimVec3(x: 5, y: 10, z: 3))

        #expect(projected.x == 5)
        #expect(projected.y == 0)
        #expect(projected.z == 3)
    }

    @Test("Plane reflect point")
    func reflectPoint() {
        let plane = PlaneShape.ground(height: 0)
        let reflected = plane.reflect(SimVec3(x: 0, y: 2, z: 0))

        #expect(reflected.x == 0)
        #expect(reflected.y == -2)
        #expect(reflected.z == 0)
    }

    @Test("Plane reflect direction")
    func reflectDirection() {
        let plane = PlaneShape.ground(height: 0)
        let incoming = SimVec3(x: 1, y: -1, z: 0).normalized()
        let reflected = plane.reflectDirection(incoming)

        #expect(abs(reflected.x - incoming.x) < 0.001)
        #expect(abs(reflected.y + incoming.y) < 0.001) // Y flipped
    }

    @Test("Plane contains point on plane")
    func containsPoint() {
        let plane = PlaneShape.ground(height: 0)
        let transform = SimTransform.identity

        #expect(plane.contains(point: SimVec3(x: 100, y: 0, z: -50), at: transform))
        #expect(!plane.contains(point: SimVec3(x: 0, y: 1, z: 0), at: transform))
    }

    @Test("Plane closest point")
    func closestPoint() {
        let plane = PlaneShape.ground(height: 0)
        let transform = SimTransform.identity

        let closest = plane.closestPoint(to: SimVec3(x: 5, y: 10, z: 3), at: transform)
        #expect(closest.x == 5)
        #expect(closest.y == 0)
        #expect(closest.z == 3)
    }
}

// MARK: - Shape Collision Tests

@Suite("ShapeCollision Tests")
struct ShapeCollisionTests {
    // MARK: - Sphere vs Sphere

    @Test("Sphere vs sphere collision")
    func sphereVsSphereCollision() {
        let sphereA = SphereShape(radius: 1.0)
        let sphereB = SphereShape(radius: 1.0)

        let transformA = SimTransform.identity
        let transformB = SimTransform(position: SimVec3(x: 1.5, y: 0, z: 0))

        let manifold = ShapeCollision.sphereVsSphere(
            sphereA, transformA: transformA,
            sphereB, transformB: transformB
        )

        #expect(manifold != nil)
        #expect(manifold!.points.count == 1)
        #expect(manifold!.points[0].depth > 0) // Penetration depth
    }

    @Test("Sphere vs sphere no collision")
    func sphereVsSphereNoCollision() {
        let sphereA = SphereShape(radius: 1.0)
        let sphereB = SphereShape(radius: 1.0)

        let transformA = SimTransform.identity
        let transformB = SimTransform(position: SimVec3(x: 3.0, y: 0, z: 0))

        let manifold = ShapeCollision.sphereVsSphere(
            sphereA, transformA: transformA,
            sphereB, transformB: transformB
        )

        #expect(manifold == nil)
    }

    // MARK: - Sphere vs Plane

    @Test("Sphere vs plane collision")
    func sphereVsPlaneCollision() {
        let sphere = SphereShape(radius: 1.0)
        let plane = PlaneShape.ground(height: 0)

        let sphereTransform = SimTransform(position: SimVec3(x: 0, y: 0.5, z: 0))
        let planeTransform = SimTransform.identity

        let manifold = ShapeCollision.sphereVsPlane(
            sphere, transformA: sphereTransform,
            plane, transformB: planeTransform
        )

        #expect(manifold != nil)
        #expect(manifold!.points[0].depth == 0.5)
        #expect(manifold!.normal.y > 0.9) // Normal pointing up
    }

    @Test("Sphere vs plane no collision")
    func sphereVsPlaneNoCollision() {
        let sphere = SphereShape(radius: 1.0)
        let plane = PlaneShape.ground(height: 0)

        let sphereTransform = SimTransform(position: SimVec3(x: 0, y: 2.0, z: 0))
        let planeTransform = SimTransform.identity

        let manifold = ShapeCollision.sphereVsPlane(
            sphere, transformA: sphereTransform,
            plane, transformB: planeTransform
        )

        #expect(manifold == nil)
    }

    // MARK: - Sphere vs Box

    @Test("Sphere vs box collision")
    func sphereVsBoxCollision() {
        let sphere = SphereShape(radius: 1.0)
        let box = BoxShape(halfExtents: SimVec3(x: 1, y: 1, z: 1))

        let sphereTransform = SimTransform(position: SimVec3(x: 1.5, y: 0, z: 0))
        let boxTransform = SimTransform.identity

        let manifold = ShapeCollision.sphereVsBox(
            sphere, transformA: sphereTransform,
            box, transformB: boxTransform
        )

        #expect(manifold != nil)
        #expect(manifold!.points[0].depth > 0)
    }

    @Test("Sphere overlapping box edge")
    func sphereOverlappingBoxEdge() {
        let sphere = SphereShape(radius: 1.0)
        let box = BoxShape(halfExtents: SimVec3(x: 1, y: 1, z: 1))

        // Sphere center at corner region
        let sphereTransform = SimTransform(position: SimVec3(x: 1.5, y: 1.5, z: 0))
        let boxTransform = SimTransform.identity

        let manifold = ShapeCollision.sphereVsBox(
            sphere, transformA: sphereTransform,
            box, transformB: boxTransform
        )

        #expect(manifold != nil) // Sphere overlaps the box corner
    }

    // MARK: - Sphere vs Capsule

    @Test("Sphere vs capsule collision")
    func sphereVsCapsuleCollision() {
        let sphere = SphereShape(radius: 1.0)
        let capsule = CapsuleShape(radius: 0.5, cylinderHeight: 2.0)

        let sphereTransform = SimTransform(position: SimVec3(x: 1.0, y: 0, z: 0))
        let capsuleTransform = SimTransform.identity

        let manifold = ShapeCollision.sphereVsCapsule(
            sphere, transformA: sphereTransform,
            capsule, transformB: capsuleTransform
        )

        #expect(manifold != nil)
        #expect(manifold!.points[0].depth > 0)
    }

    // MARK: - Capsule vs Capsule

    @Test("Capsule vs capsule collision")
    func capsuleVsCapsuleCollision() {
        let capsuleA = CapsuleShape(radius: 0.5, cylinderHeight: 2.0)
        let capsuleB = CapsuleShape(radius: 0.5, cylinderHeight: 2.0)

        let transformA = SimTransform.identity
        let transformB = SimTransform(position: SimVec3(x: 0.8, y: 0, z: 0))

        let manifold = ShapeCollision.capsuleVsCapsule(
            capsuleA, transformA: transformA,
            capsuleB, transformB: transformB
        )

        #expect(manifold != nil)
        #expect(manifold!.points[0].depth > 0)
    }

    // MARK: - Capsule vs Plane

    @Test("Capsule vs plane collision")
    func capsuleVsPlaneCollision() {
        let capsule = CapsuleShape(radius: 0.5, cylinderHeight: 1.0)
        let plane = PlaneShape.ground(height: 0)

        // Capsule bottom at y = -0.75, with radius 0.5, bottom surface at y = -1.25
        // Moving up so bottom is at y = 0.5
        let capsuleTransform = SimTransform(position: SimVec3(x: 0, y: 0.5, z: 0))
        let planeTransform = SimTransform.identity

        let manifold = ShapeCollision.capsuleVsPlane(
            capsule, transformA: capsuleTransform,
            plane, transformB: planeTransform
        )

        #expect(manifold != nil)
    }

    // MARK: - Box vs Plane

    @Test("Box vs plane collision")
    func boxVsPlaneCollision() {
        let box = BoxShape(halfExtents: SimVec3(x: 1, y: 1, z: 1))
        let plane = PlaneShape.ground(height: 0)

        let boxTransform = SimTransform(position: SimVec3(x: 0, y: 0.5, z: 0))
        let planeTransform = SimTransform.identity

        let manifold = ShapeCollision.boxVsPlane(
            box, transformA: boxTransform,
            plane, transformB: planeTransform
        )

        #expect(manifold != nil)
        #expect(manifold!.points.count >= 1)
    }

    // MARK: - Box vs Box (SAT)

    @Test("Box vs box collision")
    func boxVsBoxCollision() {
        let boxA = BoxShape(halfExtents: SimVec3(x: 1, y: 1, z: 1))
        let boxB = BoxShape(halfExtents: SimVec3(x: 1, y: 1, z: 1))

        let transformA = SimTransform.identity
        let transformB = SimTransform(position: SimVec3(x: 1.5, y: 0, z: 0))

        let manifold = ShapeCollision.boxVsBox(
            boxA, transformA: transformA,
            boxB, transformB: transformB
        )

        #expect(manifold != nil)
        #expect(manifold!.points[0].depth > 0)
    }

    @Test("Box vs box no collision")
    func boxVsBoxNoCollision() {
        let boxA = BoxShape(halfExtents: SimVec3(x: 1, y: 1, z: 1))
        let boxB = BoxShape(halfExtents: SimVec3(x: 1, y: 1, z: 1))

        let transformA = SimTransform.identity
        let transformB = SimTransform(position: SimVec3(x: 3.0, y: 0, z: 0))

        let manifold = ShapeCollision.boxVsBox(
            boxA, transformA: transformA,
            boxB, transformB: transformB
        )

        #expect(manifold == nil)
    }

    @Test("Box vs box rotated collision")
    func boxVsBoxRotatedCollision() {
        let boxA = BoxShape(halfExtents: SimVec3(x: 1, y: 1, z: 1))
        let boxB = BoxShape(halfExtents: SimVec3(x: 1, y: 1, z: 1))

        let transformA = SimTransform.identity
        let transformB = SimTransform(
            position: SimVec3(x: 1.8, y: 0, z: 0),
            rotation: SimAngle(degrees: 45)
        )

        let manifold = ShapeCollision.boxVsBox(
            boxA, transformA: transformA,
            boxB, transformB: transformB
        )

        // Rotated box should still collide
        #expect(manifold != nil)
    }

    // MARK: - Generic Test Dispatch

    @Test("Generic test dispatches correctly")
    func genericTestDispatch() {
        let sphereA = SphereShape(radius: 1.0)
        let sphereB = SphereShape(radius: 1.0)

        let transformA = SimTransform.identity
        let transformB = SimTransform(position: SimVec3(x: 1.5, y: 0, z: 0))

        let manifold = ShapeCollision.test(
            sphereA, transformA: transformA,
            sphereB, transformB: transformB
        )

        #expect(manifold != nil)
    }

    @Test("Generic test with any collision shape")
    func genericTestAnyShape() {
        let sphere: any CollisionShape = SphereShape(radius: 1.0)
        let box: any CollisionShape = BoxShape(halfExtents: SimVec3(x: 1, y: 1, z: 1))

        let transformA = SimTransform.identity
        let transformB = SimTransform(position: SimVec3(x: 1.5, y: 0, z: 0))

        let manifold = ShapeCollision.test(
            sphere, transformA: transformA,
            box, transformB: transformB
        )

        #expect(manifold != nil)
    }
}

// MARK: - Compound Shape Tests

@Suite("CompoundShape Tests")
struct CompoundShapeTests {
    @Test("Compound shape creation")
    func compoundCreation() {
        let compound = CompoundShape(children: [
            CompoundChild(SphereShape(radius: 1.0), offset: SimVec3(x: -1, y: 0, z: 0)),
            CompoundChild(SphereShape(radius: 1.0), offset: SimVec3(x: 1, y: 0, z: 0))
        ])

        #expect(compound.count == 2)
        #expect(!compound.isEmpty)
    }

    @Test("Compound shape from shapes array")
    func compoundFromArray() {
        let compound = CompoundShape(shapes: [
            SphereShape(radius: 1.0),
            SphereShape(radius: 0.5)
        ])

        #expect(compound.count == 2)
    }

    @Test("Compound shape bounding box")
    func compoundBoundingBox() {
        let compound = CompoundShape(children: [
            CompoundChild(SphereShape(radius: 1.0), offset: SimVec3(x: -2, y: 0, z: 0)),
            CompoundChild(SphereShape(radius: 1.0), offset: SimVec3(x: 2, y: 0, z: 0))
        ])

        let transform = SimTransform.identity
        let bounds = compound.boundingBox(at: transform)

        // Should span from x=-3 to x=3
        #expect(bounds.minimum.x == -3)
        #expect(bounds.maximum.x == 3)
    }

    @Test("Compound shape contains point")
    func compoundContainsPoint() {
        let compound = CompoundShape(children: [
            CompoundChild(SphereShape(radius: 1.0), offset: SimVec3(x: -2, y: 0, z: 0)),
            CompoundChild(SphereShape(radius: 1.0), offset: SimVec3(x: 2, y: 0, z: 0))
        ])

        let transform = SimTransform.identity

        #expect(compound.contains(point: SimVec3(x: -2, y: 0, z: 0), at: transform))
        #expect(compound.contains(point: SimVec3(x: 2, y: 0, z: 0), at: transform))
        #expect(!compound.contains(point: SimVec3.zero, at: transform)) // Between spheres
    }

    @Test("Compound shape closest point")
    func compoundClosestPoint() {
        let compound = CompoundShape(children: [
            CompoundChild(SphereShape(radius: 1.0), offset: SimVec3(x: -2, y: 0, z: 0)),
            CompoundChild(SphereShape(radius: 1.0), offset: SimVec3(x: 2, y: 0, z: 0))
        ])

        let transform = SimTransform.identity

        // Point at origin - closest should be on left sphere (x=-1)
        let closest = compound.closestPoint(to: SimVec3.zero, at: transform)
        #expect(abs(closest.x) == 1.0) // Either -1 or 1
    }

    @Test("Compound shape support")
    func compoundSupport() {
        let compound = CompoundShape(children: [
            CompoundChild(SphereShape(radius: 1.0), offset: SimVec3(x: -2, y: 0, z: 0)),
            CompoundChild(SphereShape(radius: 1.0), offset: SimVec3(x: 2, y: 0, z: 0))
        ])

        let transform = SimTransform.identity

        // Support in +X direction should be on right sphere
        let supportRight = compound.support(direction: SimVec3(x: 1, y: 0, z: 0), at: transform)
        #expect(supportRight.x == 3.0) // Right sphere at x=2, radius 1

        // Support in -X direction should be on left sphere
        let supportLeft = compound.support(direction: SimVec3(x: -1, y: 0, z: 0), at: transform)
        #expect(supportLeft.x == -3.0) // Left sphere at x=-2, radius 1
    }

    @Test("Compound world transform for children")
    func compoundWorldTransform() {
        let compound = CompoundShape(children: [
            CompoundChild(SphereShape(radius: 1.0), offset: SimVec3(x: 2, y: 0, z: 0))
        ])

        let parentTransform = SimTransform(position: SimVec3(x: 10, y: 0, z: 0))

        // Child should be at world position (12, 0, 0)
        let childWorldTransform = compound.children[0].worldTransform(parentTransform: parentTransform)
        #expect(childWorldTransform.position.x == 12.0)
    }

    @Test("Compound child with rotation")
    func compoundChildWithRotation() {
        let child = CompoundChild(
            SphereShape(radius: 1.0),
            offset: SimVec3(x: 1, y: 0, z: 0),
            rotation: SimAngle(degrees: 90)
        )

        let parentTransform = SimTransform(rotation: SimAngle(degrees: 90))
        let worldTransform = child.worldTransform(parentTransform: parentTransform)

        // Rotation should combine: 90 + 90 = 180 degrees
        #expect(abs(worldTransform.rotation.degrees - 180) < 0.01)
    }

    @Test("Compound shape result builder")
    func compoundResultBuilder() {
        let compound = CompoundShape {
            SphereShape(radius: 1.0).offset(x: -1)
            BoxShape(halfExtents: SimVec3(x: 0.5, y: 0.5, z: 0.5)).offset(x: 1)
        }

        #expect(compound.count == 2)
    }

    @Test("Empty compound shape")
    func emptyCompound() {
        let compound = CompoundShape(children: [])

        #expect(compound.isEmpty)
        #expect(compound.count == 0)

        let transform = SimTransform.identity
        let bounds = compound.boundingBox(at: transform)
        #expect(bounds.halfExtents == .zero)
    }
}

// MARK: - Contact Manifold Tests

@Suite("ContactManifold Tests")
struct ContactManifoldTests {
    @Test("Contact manifold creation")
    func manifoldCreation() {
        let contact = ContactPoint(
            position: SimVec3.zero,
            normal: SimVec3(x: 0, y: 1, z: 0),
            depth: 0.5
        )
        let manifold = ContactManifold(points: [contact], normal: SimVec3(x: 0, y: 1, z: 0))

        #expect(manifold.points.count == 1)
        #expect(manifold.normal.y == 1.0)
        #expect(manifold.points[0].depth == 0.5)
    }

    @Test("Contact manifold single point init")
    func manifoldSinglePointInit() {
        let contact = ContactPoint(
            position: SimVec3(x: 1, y: 0, z: 0),
            normal: SimVec3(x: 1, y: 0, z: 0),
            depth: 0.3
        )
        let manifold = ContactManifold(point: contact)

        #expect(manifold.count == 1)
        #expect(manifold.normal.x == 1.0)
    }

    @Test("Contact manifold add point")
    func manifoldAddPoint() {
        var manifold = ContactManifold(points: [], normal: SimVec3(x: 0, y: 1, z: 0))

        for i in 0..<4 {
            let point = ContactPoint(
                position: SimVec3(x: Float(i), y: 0, z: 0),
                normal: SimVec3(x: 0, y: 1, z: 0),
                depth: 0.1
            )
            manifold.addPoint(point)
        }

        #expect(manifold.points.count == 4)
    }

    @Test("Contact manifold max depth")
    func manifoldMaxDepth() {
        let points = [
            ContactPoint(position: SimVec3.zero, normal: SimVec3(x: 0, y: 1, z: 0), depth: 0.1),
            ContactPoint(position: SimVec3(x: 1, y: 0, z: 0), normal: SimVec3(x: 0, y: 1, z: 0), depth: 0.5),
            ContactPoint(position: SimVec3(x: 2, y: 0, z: 0), normal: SimVec3(x: 0, y: 1, z: 0), depth: 0.3)
        ]
        let manifold = ContactManifold(points: points, normal: SimVec3(x: 0, y: 1, z: 0))

        #expect(manifold.maxDepth == 0.5)
    }

    @Test("Contact manifold empty")
    func manifoldEmpty() {
        let manifold = ContactManifold.empty

        #expect(manifold.isEmpty)
        #expect(manifold.count == 0)
        #expect(manifold.maxDepth == 0)
    }
}

// MARK: - AnyCollisionShape Tests

@Suite("AnyCollisionShape Tests")
struct AnyCollisionShapeTests {
    @Test("AnyCollisionShape wraps sphere")
    func anyShapeWrapsSphere() {
        let sphere = SphereShape(radius: 1.0)
        let anyShape = AnyCollisionShape(sphere)

        #expect(anyShape.shapeType == .sphere)

        let transform = SimTransform.identity
        let bounds = anyShape.boundingBox(at: transform)
        #expect(bounds.halfExtents.x == 1.0)
    }

    @Test("AnyCollisionShape wraps box")
    func anyShapeWrapsBox() {
        let box = BoxShape(halfExtents: SimVec3(x: 1, y: 2, z: 3))
        let anyShape = AnyCollisionShape(box)

        #expect(anyShape.shapeType == .box)
    }

    @Test("AnyCollisionShape support function")
    func anyShapeSupportFunction() {
        let sphere = SphereShape(radius: 1.0)
        let anyShape = AnyCollisionShape(sphere)

        let transform = SimTransform.identity
        let support = anyShape.support(direction: SimVec3(x: 1, y: 0, z: 0), at: transform)

        #expect(abs(support.x - 1.0) < 0.001)
    }

    @Test("AnyCollisionShape contains point")
    func anyShapeContainsPoint() {
        let sphere = SphereShape(radius: 1.0)
        let anyShape = AnyCollisionShape(sphere)

        let transform = SimTransform.identity
        #expect(anyShape.contains(point: SimVec3.zero, at: transform))
        #expect(!anyShape.contains(point: SimVec3(x: 2, y: 0, z: 0), at: transform))
    }
}

// MARK: - Shape Type Tests

@Suite("ShapeType Tests")
struct ShapeTypeTests {
    @Test("Shape type values")
    func shapeTypeValues() {
        #expect(SphereShape(radius: 1.0).shapeType == .sphere)
        #expect(BoxShape(halfExtents: SimVec3(x: 1, y: 1, z: 1)).shapeType == .box)
        #expect(CapsuleShape(radius: 0.5, cylinderHeight: 1.0).shapeType == .capsule)
        #expect(PlaneShape.ground().shapeType == .plane)
        #expect(CompoundShape(children: []).shapeType == .compound)
    }
}
