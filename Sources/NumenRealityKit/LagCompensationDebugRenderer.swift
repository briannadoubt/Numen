#if canImport(RealityKit)
import Foundation
import RealityKit
import NumenCore
import NumenRuntime

/// Renders lag compensation debug visuals: ghost entities at rewound positions,
/// raycast lines, and hit markers.
@MainActor
public final class LagCompensationDebugRenderer {
    /// Configuration for what to render.
    public struct Configuration: Sendable {
        /// Show ghost entities at historical positions.
        public var showGhosts: Bool = true

        /// Show ghost at current position for comparison.
        public var showCurrentPosition: Bool = true

        /// Show raycast line from shooter to hit point.
        public var showRaycasts: Bool = true

        /// How long hits remain visible (in seconds).
        public var hitDisplayDuration: Float = 1.0

        /// Ghost entity sphere radius.
        public var ghostRadius: Float = 0.3

        public init(
            showGhosts: Bool = true,
            showCurrentPosition: Bool = true,
            showRaycasts: Bool = true,
            hitDisplayDuration: Float = 1.0,
            ghostRadius: Float = 0.3
        ) {
            self.showGhosts = showGhosts
            self.showCurrentPosition = showCurrentPosition
            self.showRaycasts = showRaycasts
            self.hitDisplayDuration = hitDisplayDuration
            self.ghostRadius = ghostRadius
        }

        public static let `default` = Configuration()
    }

    /// Tracked hit visualization with age for fade-out.
    private struct TrackedHit {
        var historicalGhost: Entity
        var currentGhost: Entity
        var raycastLine: Entity
        var hitMarker: Entity
        var age: Float  // Seconds since created
        var hitInfo: HitDebugInfo
    }

    private var trackedHits: [TrackedHit] = []
    private var configuration: Configuration = .default
    private weak var rootAnchor: Entity?

    // Materials
    private let cyanMaterial: RealityKit.Material      // Historical position (ghost)
    private let redMaterial: RealityKit.Material       // Current position
    private let yellowMaterial: RealityKit.Material    // Raycast line
    private let whiteMaterial: RealityKit.Material     // Hit marker

    /// Last processed hit info to avoid duplicate rendering.
    private var lastProcessedHitTimestamp: Date?

    public init() {
        if #available(iOS 15.0, macOS 12.0, visionOS 1.0, *) {
            cyanMaterial = UnlitMaterial(color: PlatformColor(red: 0.1, green: 0.8, blue: 0.8, alpha: 0.5))
            redMaterial = UnlitMaterial(color: PlatformColor(red: 0.9, green: 0.2, blue: 0.2, alpha: 0.3))
            yellowMaterial = UnlitMaterial(color: PlatformColor(red: 0.9, green: 0.9, blue: 0.1, alpha: 0.8))
            whiteMaterial = UnlitMaterial(color: PlatformColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.9))
        } else {
            cyanMaterial = SimpleMaterial(color: PlatformColor(red: 0.1, green: 0.8, blue: 0.8, alpha: 0.5), isMetallic: false)
            redMaterial = SimpleMaterial(color: PlatformColor(red: 0.9, green: 0.2, blue: 0.2, alpha: 0.3), isMetallic: false)
            yellowMaterial = SimpleMaterial(color: PlatformColor(red: 0.9, green: 0.9, blue: 0.1, alpha: 0.8), isMetallic: false)
            whiteMaterial = SimpleMaterial(color: PlatformColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.9), isMetallic: false)
        }
    }

    /// Attach to a scene root to establish the debug parent entity.
    public func attach(to anchor: Entity) {
        rootAnchor = anchor
    }

    /// Update configuration.
    public func configure(_ configuration: Configuration) {
        self.configuration = configuration
    }

    /// Update the renderer with the current debug state.
    /// - Parameters:
    ///   - debugState: The current lag compensation debug state.
    ///   - deltaTime: Time since last update in seconds.
    public func update(debugState: LagCompensationDebugState, deltaTime: Float) {
        guard let root = rootAnchor else { return }
        guard debugState.enabled else {
            // Clean up all visuals when disabled
            removeAllHits()
            return
        }

        // Age existing hits and remove expired ones
        ageAndRemoveExpiredHits(deltaTime: deltaTime)

        // Check for new hit
        if let hitInfo = debugState.lastHitInfo {
            if lastProcessedHitTimestamp != hitInfo.timestamp {
                lastProcessedHitTimestamp = hitInfo.timestamp
                renderNewHit(hitInfo, under: root)
            }
        }
    }

    /// Removes all debug visuals.
    public func reset() {
        removeAllHits()
        lastProcessedHitTimestamp = nil
    }

    // MARK: - Private

    private func ageAndRemoveExpiredHits(deltaTime: Float) {
        trackedHits = trackedHits.compactMap { tracked in
            var updated = tracked
            updated.age += deltaTime

            if updated.age >= configuration.hitDisplayDuration {
                // Remove from scene
                updated.historicalGhost.removeFromParent()
                updated.currentGhost.removeFromParent()
                updated.raycastLine.removeFromParent()
                updated.hitMarker.removeFromParent()
                return nil
            }

            // Apply fade-out based on age
            let progress = updated.age / configuration.hitDisplayDuration
            let alpha = 1.0 - progress

            // Scale down as fading
            let scale = Float(alpha)
            updated.historicalGhost.scale = SIMD3<Float>(repeating: scale)
            updated.currentGhost.scale = SIMD3<Float>(repeating: scale * 0.8)
            updated.hitMarker.scale = SIMD3<Float>(repeating: scale * 0.5)

            // Fade raycast line by scaling width
            let lineScale = updated.raycastLine.scale
            updated.raycastLine.scale = SIMD3<Float>(0.02 * scale, 0.02 * scale, lineScale.z)

            return updated
        }
    }

    private func renderNewHit(_ hitInfo: HitDebugInfo, under root: Entity) {
        // Create ghost at historical position (cyan)
        let historicalGhost = createGhostSphere(
            position: hitInfo.historicalPosition,
            material: cyanMaterial,
            name: "LagCompDebug.Historical.\(hitInfo.targetID.rawValue)"
        )
        root.addChild(historicalGhost)

        // Create ghost at current position (red, slightly smaller)
        let currentGhost = createGhostSphere(
            position: hitInfo.currentPosition,
            material: redMaterial,
            name: "LagCompDebug.Current.\(hitInfo.targetID.rawValue)"
        )
        currentGhost.scale = SIMD3<Float>(repeating: 0.8)
        root.addChild(currentGhost)

        // Create raycast line from shooter to hit point (yellow)
        let raycastLine = createLine(
            from: hitInfo.rayOrigin,
            to: hitInfo.hitPoint,
            material: yellowMaterial,
            name: "LagCompDebug.Raycast"
        )
        root.addChild(raycastLine)

        // Create hit marker at hit point (white sphere)
        let hitMarker = createHitMarker(
            position: hitInfo.hitPoint,
            material: whiteMaterial,
            name: "LagCompDebug.HitMarker"
        )
        root.addChild(hitMarker)

        // Conditionally show elements based on configuration
        historicalGhost.isEnabled = configuration.showGhosts
        currentGhost.isEnabled = configuration.showGhosts && configuration.showCurrentPosition
        raycastLine.isEnabled = configuration.showRaycasts

        trackedHits.append(TrackedHit(
            historicalGhost: historicalGhost,
            currentGhost: currentGhost,
            raycastLine: raycastLine,
            hitMarker: hitMarker,
            age: 0,
            hitInfo: hitInfo
        ))
    }

    private func createGhostSphere(position: SimVec3, material: RealityKit.Material, name: String) -> Entity {
        let mesh = MeshResource.generateSphere(radius: configuration.ghostRadius)
        let entity = ModelEntity(mesh: mesh, materials: [material])
        entity.name = name
        entity.position = SIMD3<Float>(position.x, position.y, position.z)
        return entity
    }

    private func createLine(from start: SimVec3, to end: SimVec3, material: RealityKit.Material, name: String) -> Entity {
        // Calculate line properties
        let dx = end.x - start.x
        let dy = end.y - start.y
        let dz = end.z - start.z
        let distance = sqrt(dx * dx + dy * dy + dz * dz)

        // Position at midpoint
        let midpoint = SimVec3(
            x: (start.x + end.x) / 2,
            y: (start.y + end.y) / 2,
            z: (start.z + end.z) / 2
        )

        // Create thin box for line
        let mesh = MeshResource.generateBox(size: 1.0)
        let entity = ModelEntity(mesh: mesh, materials: [material])
        entity.name = name
        entity.position = SIMD3<Float>(midpoint.x, midpoint.y, midpoint.z)

        // Scale to match distance (thin in X/Y, long in Z)
        entity.scale = SIMD3<Float>(0.02, 0.02, distance)

        // Rotate to point from start to end
        let direction = SIMD3<Float>(dx, dy, dz)
        let forward = SIMD3<Float>(0, 0, 1)
        if distance > 0.001 {
            let normalizedDir = direction / distance
            entity.orientation = simd_quatf(from: forward, to: normalizedDir)
        }

        return entity
    }

    private func createHitMarker(position: SimVec3, material: RealityKit.Material, name: String) -> Entity {
        let mesh = MeshResource.generateSphere(radius: 0.08)
        let entity = ModelEntity(mesh: mesh, materials: [material])
        entity.name = name
        entity.position = SIMD3<Float>(position.x, position.y, position.z)
        return entity
    }

    private func removeAllHits() {
        for tracked in trackedHits {
            tracked.historicalGhost.removeFromParent()
            tracked.currentGhost.removeFromParent()
            tracked.raycastLine.removeFromParent()
            tracked.hitMarker.removeFromParent()
        }
        trackedHits.removeAll()
    }
}
#endif
