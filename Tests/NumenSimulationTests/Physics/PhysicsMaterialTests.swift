import Testing
import Foundation
import NumenCore
@testable import NumenSimulation

// MARK: - CombineMode Tests

@Suite("CombineMode Tests")
struct CombineModeTests {
    @Test("Average combine")
    func averageCombine() {
        let result = CombineMode.average.combine(0.4, 0.6)
        #expect(abs(result - 0.5) < 0.001)
    }

    @Test("Minimum combine")
    func minimumCombine() {
        let result = CombineMode.minimum.combine(0.3, 0.8)
        #expect(abs(result - 0.3) < 0.001)
    }

    @Test("Maximum combine")
    func maximumCombine() {
        let result = CombineMode.maximum.combine(0.3, 0.8)
        #expect(abs(result - 0.8) < 0.001)
    }

    @Test("Multiply combine")
    func multiplyCombine() {
        let result = CombineMode.multiply.combine(0.5, 0.4)
        #expect(abs(result - 0.2) < 0.001)
    }

    @Test("Geometric combine")
    func geometricCombine() {
        let result = CombineMode.geometric.combine(0.25, 1.0)
        #expect(abs(result - 0.5) < 0.001)  // sqrt(0.25 * 1.0) = 0.5
    }

    @Test("CombineMode is codable")
    func isCodable() throws {
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()

        let original = CombineMode.geometric
        let data = try encoder.encode(original)
        let decoded = try decoder.decode(CombineMode.self, from: data)

        #expect(decoded == original)
    }
}

// MARK: - PhysicsMaterial Tests

@Suite("PhysicsMaterial Tests")
struct PhysicsMaterialTests {
    @Test("Default material creation")
    func defaultCreation() {
        let material = PhysicsMaterial()

        #expect(material.staticFriction == 0.6)
        #expect(material.dynamicFriction == 0.4)
        #expect(material.restitution == 0.0)
        #expect(material.frictionCombine == .geometric)
        #expect(material.restitutionCombine == .geometric)
    }

    @Test("Custom material creation")
    func customCreation() {
        let material = PhysicsMaterial(
            staticFriction: 0.9,
            dynamicFriction: 0.7,
            restitution: 0.5,
            frictionCombine: .average,
            restitutionCombine: .maximum
        )

        #expect(material.staticFriction == 0.9)
        #expect(material.dynamicFriction == 0.7)
        #expect(material.restitution == 0.5)
        #expect(material.frictionCombine == .average)
        #expect(material.restitutionCombine == .maximum)
    }

    @Test("Uniform friction convenience initializer")
    func uniformFriction() {
        let material = PhysicsMaterial(friction: 0.5, restitution: 0.3)

        #expect(material.staticFriction == 0.5)
        #expect(material.dynamicFriction == 0.5)
        #expect(material.restitution == 0.3)
    }

    @Test("Values are clamped")
    func valuesClamped() {
        let material = PhysicsMaterial(
            staticFriction: -0.5,
            dynamicFriction: -1.0,
            restitution: 1.5
        )

        #expect(material.staticFriction >= 0)
        #expect(material.dynamicFriction >= 0)
        #expect(material.restitution >= 0 && material.restitution <= 1)
    }

    @Test("Material is codable")
    func isCodable() throws {
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()

        let original = PhysicsMaterial(
            staticFriction: 0.8,
            dynamicFriction: 0.6,
            restitution: 0.4,
            frictionCombine: .minimum,
            restitutionCombine: .average
        )
        let data = try encoder.encode(original)
        let decoded = try decoder.decode(PhysicsMaterial.self, from: data)

        #expect(decoded == original)
    }

    @Test("Material is hashable")
    func isHashable() {
        let material1 = PhysicsMaterial.rubber
        let material2 = PhysicsMaterial.rubber
        let material3 = PhysicsMaterial.ice

        var set = Set<PhysicsMaterial>()
        set.insert(material1)
        set.insert(material2)

        #expect(set.count == 1)

        set.insert(material3)
        #expect(set.count == 2)
    }
}

// MARK: - Predefined Materials Tests

@Suite("Predefined Materials Tests")
struct PredefinedMaterialsTests {
    @Test("Metal material properties")
    func metalMaterial() {
        let metal = PhysicsMaterial.metal

        #expect(metal.staticFriction == 0.5)
        #expect(metal.dynamicFriction == 0.4)
        #expect(metal.restitution == 0.3)
    }

    @Test("Wood material properties")
    func woodMaterial() {
        let wood = PhysicsMaterial.wood

        #expect(wood.staticFriction == 0.5)
        #expect(wood.dynamicFriction == 0.35)
        #expect(wood.restitution == 0.15)
    }

    @Test("Rubber has high friction and high bounce")
    func rubberMaterial() {
        let rubber = PhysicsMaterial.rubber

        #expect(rubber.staticFriction > 0.8)
        #expect(rubber.dynamicFriction > 0.7)
        #expect(rubber.restitution > 0.7)
    }

    @Test("Ice has very low friction")
    func iceMaterial() {
        let ice = PhysicsMaterial.ice

        #expect(ice.staticFriction < 0.1)
        #expect(ice.dynamicFriction < 0.05)
        #expect(ice.restitution < 0.2)
    }

    @Test("Concrete has high friction")
    func concreteMaterial() {
        let concrete = PhysicsMaterial.concrete

        #expect(concrete.staticFriction > 0.7)
        #expect(concrete.dynamicFriction > 0.5)
        #expect(concrete.restitution < 0.2)
    }

    @Test("Bouncy has very high restitution")
    func bouncyMaterial() {
        let bouncy = PhysicsMaterial.bouncy

        #expect(bouncy.restitution > 0.9)
    }

    @Test("Frictionless has zero friction")
    func frictionlessMaterial() {
        let frictionless = PhysicsMaterial.frictionless

        #expect(frictionless.staticFriction == 0)
        #expect(frictionless.dynamicFriction == 0)
        #expect(frictionless.restitution == 0)
    }

    @Test("All predefined materials exist")
    func allPredefinedExist() {
        // Just ensure they compile and have valid values
        let materials: [PhysicsMaterial] = [
            .default,
            .metal,
            .wood,
            .rubber,
            .ice,
            .concrete,
            .bouncy,
            .glass,
            .stone,
            .fabric,
            .mud,
            .frictionless
        ]

        for material in materials {
            #expect(material.staticFriction >= 0)
            #expect(material.dynamicFriction >= 0)
            #expect(material.restitution >= 0 && material.restitution <= 1)
        }
    }
}

// MARK: - Material Combination Tests

@Suite("Material Combination Tests")
struct MaterialCombinationTests {
    @Test("Combine two materials")
    func combineTwoMaterials() {
        let rubber = PhysicsMaterial.rubber
        let ice = PhysicsMaterial.ice

        let combined = rubber.combined(with: ice)

        // Geometric mean of friction
        let expectedStaticFriction = sqrt(rubber.staticFriction * ice.staticFriction)
        let expectedDynamicFriction = sqrt(rubber.dynamicFriction * ice.dynamicFriction)
        let expectedRestitution = sqrt(rubber.restitution * ice.restitution)

        #expect(abs(combined.staticFriction - expectedStaticFriction) < 0.001)
        #expect(abs(combined.dynamicFriction - expectedDynamicFriction) < 0.001)
        #expect(abs(combined.restitution - expectedRestitution) < 0.001)
    }

    @Test("Static combine function")
    func staticCombine() {
        let a = PhysicsMaterial(
            staticFriction: 0.4,
            dynamicFriction: 0.3,
            restitution: 0.2
        )
        let b = PhysicsMaterial(
            staticFriction: 0.8,
            dynamicFriction: 0.6,
            restitution: 0.5
        )

        let combined = PhysicsMaterial.combine(a, b)

        #expect(combined.staticFriction > 0)
        #expect(combined.dynamicFriction > 0)
        #expect(combined.restitution > 0)
    }

    @Test("Combine with different modes")
    func combineWithDifferentModes() {
        let a = PhysicsMaterial(
            staticFriction: 0.3,
            dynamicFriction: 0.2,
            restitution: 0.4,
            frictionCombine: .minimum,
            restitutionCombine: .maximum
        )
        let b = PhysicsMaterial(
            staticFriction: 0.8,
            dynamicFriction: 0.6,
            restitution: 0.2
        )

        let combined = a.combined(with: b)

        // Using a's modes: minimum for friction, maximum for restitution
        #expect(abs(combined.staticFriction - 0.3) < 0.001)  // min(0.3, 0.8)
        #expect(abs(combined.dynamicFriction - 0.2) < 0.001)  // min(0.2, 0.6)
        #expect(abs(combined.restitution - 0.4) < 0.001)  // max(0.4, 0.2)
    }

    @Test("Mode priority in static combine")
    func modePriority() {
        let maxFriction = PhysicsMaterial(friction: 0.5, frictionCombine: .maximum)
        let minFriction = PhysicsMaterial(friction: 0.5, frictionCombine: .minimum)

        // Maximum should take priority over minimum
        let combined1 = PhysicsMaterial.combine(maxFriction, minFriction)
        let combined2 = PhysicsMaterial.combine(minFriction, maxFriction)

        // Both should use maximum mode (higher priority)
        #expect(combined1.staticFriction == combined2.staticFriction)
    }

    @Test("Friction at velocity threshold")
    func frictionAtVelocity() {
        let material = PhysicsMaterial(
            staticFriction: 0.8,
            dynamicFriction: 0.5,
            restitution: 0.0,
            staticFrictionThreshold: 0.2
        )

        // Below threshold - static friction
        #expect(material.friction(atVelocity: 0.1) == 0.8)

        // Above threshold - dynamic friction
        #expect(material.friction(atVelocity: 0.3) == 0.5)

        // At threshold boundary
        #expect(material.friction(atVelocity: 0.2) == 0.5)  // >= threshold uses dynamic
    }

    @Test("Combined material friction at velocity")
    func combinedFrictionAtVelocity() {
        let combined = CombinedMaterial(
            staticFriction: 0.6,
            dynamicFriction: 0.4,
            restitution: 0.3,
            staticFrictionThreshold: 0.15
        )

        #expect(combined.friction(atVelocity: 0.1) == 0.6)  // Below threshold
        #expect(combined.friction(atVelocity: 0.2) == 0.4)  // Above threshold
    }
}

// MARK: - Material Builder Tests

@Suite("Material Builder Tests")
struct MaterialBuilderTests {
    @Test("withStaticFriction builder")
    func withStaticFriction() {
        let base = PhysicsMaterial.metal
        let modified = base.withStaticFriction(0.9)

        #expect(modified.staticFriction == 0.9)
        #expect(modified.dynamicFriction == base.dynamicFriction)
        #expect(modified.restitution == base.restitution)
    }

    @Test("withDynamicFriction builder")
    func withDynamicFriction() {
        let base = PhysicsMaterial.metal
        let modified = base.withDynamicFriction(0.8)

        #expect(modified.staticFriction == base.staticFriction)
        #expect(modified.dynamicFriction == 0.8)
        #expect(modified.restitution == base.restitution)
    }

    @Test("withRestitution builder")
    func withRestitution() {
        let base = PhysicsMaterial.metal
        let modified = base.withRestitution(0.9)

        #expect(modified.staticFriction == base.staticFriction)
        #expect(modified.dynamicFriction == base.dynamicFriction)
        #expect(modified.restitution == 0.9)
    }

    @Test("withFrictionCombine builder")
    func withFrictionCombine() {
        let base = PhysicsMaterial.default
        let modified = base.withFrictionCombine(.minimum)

        #expect(modified.frictionCombine == .minimum)
        #expect(modified.restitutionCombine == base.restitutionCombine)
    }

    @Test("withRestitutionCombine builder")
    func withRestitutionCombine() {
        let base = PhysicsMaterial.default
        let modified = base.withRestitutionCombine(.maximum)

        #expect(modified.frictionCombine == base.frictionCombine)
        #expect(modified.restitutionCombine == .maximum)
    }

    @Test("withFrictionScale builder")
    func withFrictionScale() {
        let base = PhysicsMaterial(staticFriction: 0.8, dynamicFriction: 0.6, restitution: 0.5)
        let modified = base.withFrictionScale(0.5)

        #expect(abs(modified.staticFriction - 0.4) < 0.001)
        #expect(abs(modified.dynamicFriction - 0.3) < 0.001)
        #expect(modified.restitution == base.restitution)  // Unchanged
    }

    @Test("Chained builders")
    func chainedBuilders() {
        let material = PhysicsMaterial.default
            .withStaticFriction(0.9)
            .withDynamicFriction(0.7)
            .withRestitution(0.5)
            .withFrictionCombine(.average)

        #expect(material.staticFriction == 0.9)
        #expect(material.dynamicFriction == 0.7)
        #expect(material.restitution == 0.5)
        #expect(material.frictionCombine == .average)
    }
}

// MARK: - ContactConstraint Material Integration Tests

@Suite("ContactConstraint Material Integration Tests")
struct ContactConstraintMaterialTests {
    @Test("Create contact with materials")
    func createWithMaterials() {
        let contact = ContactConstraint(
            bodyA: EntityID(rawValue: 1),
            bodyB: EntityID(rawValue: 2),
            contactPoint: .zero,
            normal: SimVec3(x: 0, y: 1, z: 0),
            penetration: 0.01,
            materialA: .rubber,
            materialB: .ice
        )

        // Should use combined values
        let combined = PhysicsMaterial.combine(.rubber, .ice)
        #expect(abs(contact.restitution - combined.restitution) < 0.001)
        #expect(abs(contact.friction - combined.dynamicFriction) < 0.001)
    }

    @Test("Create contacts from manifold with materials")
    func fromManifoldWithMaterials() {
        let manifold = ContactManifold(
            points: [
                ContactPoint(position: SimVec3(x: -1, y: 0, z: 0), normal: SimVec3(x: 0, y: 1, z: 0), depth: 0.01),
                ContactPoint(position: SimVec3(x: 1, y: 0, z: 0), normal: SimVec3(x: 0, y: 1, z: 0), depth: 0.02),
            ],
            normal: SimVec3(x: 0, y: 1, z: 0)
        )

        let contacts = ContactConstraint.fromManifold(
            manifold,
            bodyA: EntityID(rawValue: 1),
            bodyB: EntityID(rawValue: 2),
            materialA: .metal,
            materialB: .concrete
        )

        #expect(contacts.count == 2)

        // All contacts should have same combined material properties
        let combined = PhysicsMaterial.combine(.metal, .concrete)
        for contact in contacts {
            #expect(abs(contact.restitution - combined.restitution) < 0.001)
            #expect(abs(contact.friction - combined.dynamicFriction) < 0.001)
        }
    }

    @Test("Rubber on rubber is very bouncy")
    func rubberOnRubber() {
        let contact = ContactConstraint(
            bodyA: EntityID(rawValue: 1),
            bodyB: EntityID(rawValue: 2),
            contactPoint: .zero,
            normal: SimVec3(x: 0, y: 1, z: 0),
            penetration: 0.01,
            materialA: .rubber,
            materialB: .rubber
        )

        // Rubber on rubber should be very bouncy
        #expect(contact.restitution > 0.7)
    }

    @Test("Ice on ice is very slippery")
    func iceOnIce() {
        let contact = ContactConstraint(
            bodyA: EntityID(rawValue: 1),
            bodyB: EntityID(rawValue: 2),
            contactPoint: .zero,
            normal: SimVec3(x: 0, y: 1, z: 0),
            penetration: 0.01,
            materialA: .ice,
            materialB: .ice
        )

        // Ice on ice should be very slippery
        #expect(contact.friction < 0.05)
    }
}
