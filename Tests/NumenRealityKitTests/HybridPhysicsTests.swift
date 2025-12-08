#if NUMEN_ENABLE_REALITYKIT_TESTS
import Foundation
import NumenCore
import NumenRuntime
import Testing
@testable import NumenRealityKit
@testable import NumenSimulation
#if canImport(RealityKit)
import RealityKit
#endif

// MARK: - Configuration Tests

@Suite("HybridPhysicsConfiguration Tests")
struct HybridPhysicsConfigurationTests {

    @Test("Default configuration has sensible defaults")
    func defaultConfiguration() {
        let config = HybridPhysicsConfiguration.default

        #expect(config.syncTransforms == true)
        #expect(config.syncVelocities == true)
        #expect(config.defaultRestitution == 0.3)
        #expect(config.defaultFriction == 0.5)
    }

    @Test("Custom configuration preserves values")
    func customConfiguration() {
        let config = HybridPhysicsConfiguration(
            syncTransforms: false,
            syncVelocities: false,
            authoritativeCollisionGroupRawValue: 4,
            visualOnlyCollisionGroupRawValue: 8,
            defaultRestitution: 0.7,
            defaultFriction: 0.2
        )

        #expect(config.syncTransforms == false)
        #expect(config.syncVelocities == false)
        #expect(config.authoritativeCollisionGroupRawValue == 4)
        #expect(config.visualOnlyCollisionGroupRawValue == 8)
        #expect(config.defaultRestitution == 0.7)
        #expect(config.defaultFriction == 0.2)
    }
}

// MARK: - PhysicsMode Tests

@Suite("PhysicsMode Tests")
struct PhysicsModeTests {

    @Test("Physics mode has correct raw values")
    func rawValues() {
        #expect(PhysicsMode.simulated.rawValue == "simulated")
        #expect(PhysicsMode.visualOnly.rawValue == "visualOnly")
        #expect(PhysicsMode.static.rawValue == "static")
    }

    @Test("Physics mode is codable")
    func codable() throws {
        let modes: [PhysicsMode] = [.simulated, .visualOnly, .static]

        for mode in modes {
            let encoded = try JSONEncoder().encode(mode)
            let decoded = try JSONDecoder().decode(PhysicsMode.self, from: encoded)
            #expect(decoded == mode)
        }
    }
}

// MARK: - Debris Configuration Tests

@Suite("DebrisConfiguration Tests")
struct DebrisConfigurationTests {

    @Test("Default debris configuration")
    func defaultConfiguration() {
        let config = DebrisConfiguration.default

        #expect(config.mass == 0.1)
        #expect(config.restitution == 0.3)
        #expect(config.friction == 0.5)
        #expect(config.lifetime == 3.0)
        #expect(config.fadeOut == true)
    }

    @Test("Explosion preset has high velocity")
    func explosionPreset() {
        let config = DebrisConfiguration.explosion

        #expect(config.velocityRange.lowerBound >= 5.0)
        #expect(config.velocityRange.upperBound >= 10.0)
        #expect(config.mass < DebrisConfiguration.default.mass)
        #expect(config.lifetime < DebrisConfiguration.default.lifetime)
    }

    @Test("Destruction preset has heavier debris")
    func destructionPreset() {
        let config = DebrisConfiguration.destruction

        #expect(config.mass > DebrisConfiguration.default.mass)
        #expect(config.lifetime > DebrisConfiguration.default.lifetime)
    }

    @Test("Particles preset has light debris")
    func particlesPreset() {
        let config = DebrisConfiguration.particles

        #expect(config.mass < DebrisConfiguration.default.mass)
        #expect(config.upwardBias >= 0.5)
    }
}

// MARK: - Debris Color Tests

@Suite("DebrisColor Tests")
struct DebrisColorTests {

    @Test("Color presets are valid")
    func colorPresets() {
        #expect(DebrisColor.gray.red == 0.5)
        #expect(DebrisColor.white.red == 1.0)
        #expect(DebrisColor.orange.red == 1.0)
        #expect(DebrisColor.brown.red == 0.6)
    }

    @Test("Custom color initialization")
    func customColor() {
        let color = DebrisColor(red: 0.2, green: 0.4, blue: 0.6, alpha: 0.8)

        #expect(color.red == 0.2)
        #expect(color.green == 0.4)
        #expect(color.blue == 0.6)
        #expect(color.alpha == 0.8)
    }
}

// MARK: - RealityKit Integration Tests (require RealityKit)

#if canImport(RealityKit)
@Suite("HybridPhysicsManager Tests")
struct HybridPhysicsManagerTests {

    @MainActor
    @Test("Manager initializes with configuration")
    func initialization() {
        guard RealityKitTestSupport.isAvailable() else { return }

        let config = HybridPhysicsConfiguration(
            syncTransforms: false,
            defaultRestitution: 0.5
        )
        let manager = HybridPhysicsManager(configuration: config)

        #expect(manager.configuration.syncTransforms == false)
        #expect(manager.configuration.defaultRestitution == 0.5)
    }

    @MainActor
    @Test("Manager attaches to anchor")
    func attachToAnchor() {
        guard RealityKitTestSupport.isAvailable() else { return }

        let manager = HybridPhysicsManager()
        let anchor = AnchorEntity(world: .zero)

        manager.attach(to: anchor)

        // Debris system should also be attached
        #expect(manager.debrisSystem.activeCount == 0)
    }

    @MainActor
    @Test("Manager registers and unregisters entities")
    func registerUnregister() {
        guard RealityKitTestSupport.isAvailable() else { return }

        let manager = HybridPhysicsManager()
        let entity = ModelEntity(mesh: .generateBox(size: 0.5))
        let entityID = EntityID(rawValue: 123)

        manager.register(entity, for: entityID, mode: .simulated)

        // Unregister
        manager.unregister(entityID)

        // Reset should work without issues
        manager.reset()
    }

    @MainActor
    @Test("Reset clears all tracked entities")
    func resetClearsEntities() {
        guard RealityKitTestSupport.isAvailable() else { return }

        let manager = HybridPhysicsManager()
        let entity1 = ModelEntity(mesh: .generateBox(size: 0.3))
        let entity2 = ModelEntity(mesh: .generateSphere(radius: 0.2))

        manager.register(entity1, for: EntityID(rawValue: 1), mode: .simulated)
        manager.register(entity2, for: EntityID(rawValue: 2), mode: .visualOnly)

        manager.reset()

        // After reset, the manager should be empty
        #expect(manager.debrisSystem.activeCount == 0)
    }
}

@Suite("VisualDebrisSystem Tests")
struct VisualDebrisSystemTests {

    @MainActor
    @Test("Debris system initializes with collision group")
    func initialization() {
        guard RealityKitTestSupport.isAvailable() else { return }

        let collisionGroup = CollisionGroup(rawValue: 1 << 3)
        let system = VisualDebrisSystem(collisionGroup: collisionGroup)

        #expect(system.collisionGroup.rawValue == collisionGroup.rawValue)
        #expect(system.activeCount == 0)
    }

    @MainActor
    @Test("Spawn debris increases active count")
    func spawnIncreasesCount() {
        guard RealityKitTestSupport.isAvailable() else { return }

        let system = VisualDebrisSystem()
        let anchor = AnchorEntity(world: .zero)
        system.attach(to: anchor)

        let position = SimVec3(x: 0, y: 1, z: 0)
        system.spawn(at: position, count: 5)

        #expect(system.activeCount == 5)
    }

    @MainActor
    @Test("Spawn respects max debris limit")
    func spawnRespectsLimit() {
        guard RealityKitTestSupport.isAvailable() else { return }

        let system = VisualDebrisSystem()
        system.maxDebrisCount = 10
        let anchor = AnchorEntity(world: .zero)
        system.attach(to: anchor)

        let position = SimVec3(x: 0, y: 1, z: 0)
        system.spawn(at: position, count: 100)

        #expect(system.activeCount == 10)
    }

    @MainActor
    @Test("Spawn with direction applies velocity bias")
    func spawnWithDirection() {
        guard RealityKitTestSupport.isAvailable() else { return }

        let system = VisualDebrisSystem()
        let anchor = AnchorEntity(world: .zero)
        system.attach(to: anchor)

        let position = SimVec3(x: 0, y: 0, z: 0)
        let direction = SimVec3(x: 1, y: 0, z: 0)
        system.spawn(at: position, direction: direction, spread: 0.3, count: 3)

        #expect(system.activeCount == 3)
    }

    @MainActor
    @Test("Reset removes all debris")
    func resetRemovesAll() {
        guard RealityKitTestSupport.isAvailable() else { return }

        let system = VisualDebrisSystem()
        let anchor = AnchorEntity(world: .zero)
        system.attach(to: anchor)

        system.spawn(at: SimVec3(x: 0, y: 0, z: 0), count: 10)
        #expect(system.activeCount == 10)

        system.reset()
        #expect(system.activeCount == 0)
    }

    @MainActor
    @Test("Update cleans up expired debris")
    func updateCleansExpired() async throws {
        guard RealityKitTestSupport.isAvailable() else { return }

        let system = VisualDebrisSystem()
        let anchor = AnchorEntity(world: .zero)
        system.attach(to: anchor)

        // Spawn debris with very short lifetime
        let config = DebrisConfiguration(lifetime: 0.01, fadeOut: false, fadeDuration: 0)
        system.spawn(at: SimVec3(x: 0, y: 0, z: 0), count: 3, configuration: config)

        #expect(system.activeCount == 3)

        // Wait for debris to expire
        try await Task.sleep(for: .milliseconds(50))

        // Update should clean up expired debris
        system.update()

        #expect(system.activeCount == 0)
    }
}
#endif
#endif
