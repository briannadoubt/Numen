import Foundation
import NumenCore

// MARK: - Sleep Configuration

/// Configuration for body sleep detection.
@frozen
public struct SleepConfiguration: Sendable, Codable, Hashable {
    /// Linear velocity threshold for sleep detection (m/s).
    /// Bodies with linear speed below this may sleep.
    public let linearThreshold: Float

    /// Angular velocity threshold for sleep detection (rad/s).
    /// Bodies with angular speed below this may sleep.
    public let angularThreshold: Float

    /// Time below thresholds before sleeping (seconds).
    /// Bodies must remain stationary for this duration.
    public let timeThreshold: Float

    /// Whether island-based sleeping is enabled.
    /// When true, connected bodies sleep together.
    public let useIslands: Bool

    public init(
        linearThreshold: Float = 0.1,
        angularThreshold: Float = 0.1,
        timeThreshold: Float = 0.5,
        useIslands: Bool = true
    ) {
        self.linearThreshold = max(0, linearThreshold)
        self.angularThreshold = max(0, angularThreshold)
        self.timeThreshold = max(0, timeThreshold)
        self.useIslands = useIslands
    }

    /// Default configuration with typical values.
    public static let `default` = SleepConfiguration()

    /// Aggressive sleeping for performance-critical scenarios.
    public static let aggressive = SleepConfiguration(
        linearThreshold: 0.2,
        angularThreshold: 0.2,
        timeThreshold: 0.25,
        useIslands: true
    )

    /// Conservative sleeping for high-precision simulations.
    public static let conservative = SleepConfiguration(
        linearThreshold: 0.05,
        angularThreshold: 0.05,
        timeThreshold: 1.0,
        useIslands: true
    )

    /// Disabled sleeping.
    public static let disabled = SleepConfiguration(
        linearThreshold: 0,
        angularThreshold: 0,
        timeThreshold: Float.infinity,
        useIslands: false
    )
}

// MARK: - Sleep Manager

/// Manages sleep detection and wake propagation for physics bodies.
///
/// The sleep manager tracks body velocities and determines when bodies
/// can safely be put to sleep. It handles wake propagation through
/// islands of connected bodies.
public struct SleepManager: Sendable {
    /// Sleep configuration.
    public var configuration: SleepConfiguration

    /// Set of entities that were woken this frame (for event generation).
    public private(set) var wokenThisFrame: Set<EntityID>

    /// Set of entities that went to sleep this frame (for event generation).
    public private(set) var sleptThisFrame: Set<EntityID>

    public init(configuration: SleepConfiguration = .default) {
        self.configuration = configuration
        self.wokenThisFrame = []
        self.sleptThisFrame = []
    }

    // MARK: - Sleep Detection

    /// Updates sleep state for all bodies based on current velocities.
    ///
    /// This should be called after velocity integration but before position integration.
    ///
    /// - Parameters:
    ///   - bodies: Dictionary mapping entity IDs to their rigid bodies.
    ///   - velocities: Dictionary mapping entity IDs to their linear velocities.
    ///   - islands: Optional islands for grouped sleeping.
    ///   - deltaTime: Time step in seconds.
    /// - Returns: Updated rigid bodies with sleep states modified.
    public mutating func updateSleepStates(
        bodies: inout [EntityID: RigidBody],
        velocities: [EntityID: SimVec3],
        islands: [Island]?,
        deltaTime: Float
    ) {
        wokenThisFrame.removeAll()
        sleptThisFrame.removeAll()

        // Skip if sleeping is disabled
        guard configuration.timeThreshold < Float.infinity else { return }

        if configuration.useIslands, let islands = islands {
            // Island-based sleeping: all bodies in an island must be ready to sleep
            updateSleepStatesWithIslands(
                bodies: &bodies,
                velocities: velocities,
                islands: islands,
                deltaTime: deltaTime
            )
        } else {
            // Individual body sleeping
            updateSleepStatesIndividual(
                bodies: &bodies,
                velocities: velocities,
                deltaTime: deltaTime
            )
        }
    }

    /// Updates sleep states for individual bodies without island consideration.
    private mutating func updateSleepStatesIndividual(
        bodies: inout [EntityID: RigidBody],
        velocities: [EntityID: SimVec3],
        deltaTime: Float
    ) {
        for (entityID, body) in bodies {
            guard body.canSleep && !body.isKinematic else { continue }

            var updatedBody = body
            let velocity = velocities[entityID] ?? .zero

            if body.isSleeping {
                // Check if should wake (already handled by force application)
                continue
            }

            // Check if ready to sleep
            if updatedBody.updateSleepState(
                linearVelocity: velocity,
                config: configuration,
                deltaTime: deltaTime
            ) {
                updatedBody.sleep()
                sleptThisFrame.insert(entityID)
            }

            bodies[entityID] = updatedBody
        }
    }

    /// Updates sleep states using island grouping.
    private mutating func updateSleepStatesWithIslands(
        bodies: inout [EntityID: RigidBody],
        velocities: [EntityID: SimVec3],
        islands: [Island],
        deltaTime: Float
    ) {
        for island in islands {
            // Check if any body in the island is awake and cannot sleep yet
            var anyAwake = false
            var allCanSleep = true

            for entityID in island.bodies {
                guard let body = bodies[entityID] else { continue }

                if body.isKinematic {
                    // Kinematic bodies don't affect sleep state
                    continue
                }

                if !body.canSleep {
                    // If any body cannot sleep, the island stays awake
                    allCanSleep = false
                    anyAwake = true
                    break
                }

                if body.isSleeping {
                    continue
                }

                anyAwake = true

                let velocity = velocities[entityID] ?? .zero
                let linearSpeed = velocity.length
                let angularSpeed = body.angularVelocity.length

                // Check if this body is above thresholds
                if linearSpeed >= configuration.linearThreshold ||
                   angularSpeed >= configuration.angularThreshold {
                    allCanSleep = false
                }
            }

            // If all bodies can sleep, update sleep timers
            if anyAwake && allCanSleep {
                var minSleepTimer = Float.infinity

                // Find minimum sleep timer in island
                for entityID in island.bodies {
                    guard var body = bodies[entityID],
                          !body.isKinematic,
                          body.canSleep,
                          !body.isSleeping else { continue }

                    let velocity = velocities[entityID] ?? .zero

                    // Update timer
                    _ = body.updateSleepState(
                        linearVelocity: velocity,
                        config: configuration,
                        deltaTime: deltaTime
                    )

                    minSleepTimer = min(minSleepTimer, body.sleepTimer)
                    bodies[entityID] = body
                }

                // If minimum timer exceeds threshold, sleep the entire island
                if minSleepTimer >= configuration.timeThreshold {
                    for entityID in island.bodies {
                        guard var body = bodies[entityID],
                              !body.isKinematic,
                              body.canSleep,
                              !body.isSleeping else { continue }

                        body.sleep()
                        sleptThisFrame.insert(entityID)
                        bodies[entityID] = body
                    }
                }
            } else if anyAwake && !allCanSleep {
                // Reset sleep timers for bodies that were accumulating
                for entityID in island.bodies {
                    guard var body = bodies[entityID],
                          !body.isKinematic,
                          !body.isSleeping else { continue }

                    body.sleepTimer = 0
                    bodies[entityID] = body
                }
            }
        }
    }

    // MARK: - Wake Propagation

    /// Wakes all bodies in islands connected to awake bodies.
    ///
    /// Call this after collision detection to propagate wakes through islands.
    ///
    /// - Parameters:
    ///   - bodies: Dictionary of rigid bodies.
    ///   - islands: Islands from the island builder.
    ///   - awakenedBodies: Set of bodies that were woken by external events.
    public mutating func propagateWakes(
        bodies: inout [EntityID: RigidBody],
        islands: [Island],
        awakenedBodies: Set<EntityID>
    ) {
        for island in islands {
            // Check if any body in island was awakened
            var shouldWakeIsland = false
            for entityID in island.bodies {
                if awakenedBodies.contains(entityID) {
                    shouldWakeIsland = true
                    break
                }
            }

            // Wake all sleeping bodies in the island
            if shouldWakeIsland {
                for entityID in island.bodies {
                    guard var body = bodies[entityID],
                          body.isSleeping else { continue }

                    body.wake()
                    wokenThisFrame.insert(entityID)
                    bodies[entityID] = body
                }
            }
        }
    }

    /// Wakes a single body and returns whether it was sleeping.
    ///
    /// - Parameters:
    ///   - entityID: The entity to wake.
    ///   - bodies: Dictionary of rigid bodies.
    /// - Returns: True if the body was sleeping and is now awake.
    @discardableResult
    public mutating func wakeBody(
        _ entityID: EntityID,
        bodies: inout [EntityID: RigidBody]
    ) -> Bool {
        guard var body = bodies[entityID], body.isSleeping else {
            return false
        }

        body.wake()
        wokenThisFrame.insert(entityID)
        bodies[entityID] = body
        return true
    }

    /// Wakes bodies involved in a collision.
    ///
    /// Both bodies are woken if either was sleeping.
    ///
    /// - Parameters:
    ///   - bodyA: First body in collision.
    ///   - bodyB: Second body in collision.
    ///   - bodies: Dictionary of rigid bodies.
    public mutating func wakeOnCollision(
        bodyA: EntityID,
        bodyB: EntityID,
        bodies: inout [EntityID: RigidBody]
    ) {
        // Wake both bodies if either is sleeping
        let aWasSleeping = bodies[bodyA]?.isSleeping ?? false
        let bWasSleeping = bodies[bodyB]?.isSleeping ?? false

        if aWasSleeping || bWasSleeping {
            wakeBody(bodyA, bodies: &bodies)
            wakeBody(bodyB, bodies: &bodies)
        }
    }

    // MARK: - Statistics

    /// Returns the count of sleeping bodies.
    public func countSleeping(in bodies: [EntityID: RigidBody]) -> Int {
        bodies.values.filter { $0.isSleeping }.count
    }

    /// Returns the count of awake (non-sleeping, non-kinematic) bodies.
    public func countAwake(in bodies: [EntityID: RigidBody]) -> Int {
        bodies.values.filter { !$0.isSleeping && !$0.isKinematic }.count
    }
}

// MARK: - Wake Reason

/// Reason why a body was woken from sleep.
public enum WakeReason: String, Sendable, Codable {
    /// Woken due to force or torque application.
    case forceApplied

    /// Woken due to impulse application.
    case impulseApplied

    /// Woken due to collision with awake body.
    case collision

    /// Woken due to constraint with awake body.
    case constraint

    /// Woken manually via wake() call.
    case manual

    /// Woken due to island propagation.
    case islandPropagation
}
