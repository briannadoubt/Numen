import Foundation
import NumenCore

// MARK: - Solver Configuration

/// Configuration for the physics constraint solver.
///
/// The solver uses sequential impulse to resolve constraints iteratively.
/// More iterations = more stable but slower.
@frozen
public struct SolverConfiguration: Sendable, Codable, Hashable {
    /// Number of velocity constraint iterations.
    /// Higher values produce more accurate velocity resolution.
    public let velocityIterations: Int

    /// Number of position correction iterations.
    /// Higher values reduce penetration but can be expensive.
    public let positionIterations: Int

    /// Allowed penetration before position correction kicks in.
    /// Small positive value reduces jitter at contacts.
    public let contactSlop: Float

    /// Baumgarte stabilization factor for position correction.
    /// Range [0, 1]: 0 = no correction, 1 = full correction per step.
    /// Typical value: 0.1-0.3
    public let baumgarte: Float

    /// Whether to use warm starting from previous frame.
    /// Significantly improves convergence for stable contacts.
    public let warmStarting: Bool

    /// Warm starting scale factor.
    /// Range [0, 1]: 0 = no warm start, 1 = full previous impulse.
    /// Typical value: 0.8-0.95
    public let warmStartScale: Float

    /// Whether to process constraints in contact order (shock propagation).
    /// Helps prevent stacked objects from sinking.
    public let shockPropagation: Bool

    /// Maximum impulse magnitude to prevent explosions.
    public let maxImpulse: Float

    /// Velocity threshold below which restitution is not applied.
    /// Prevents bouncing at very low velocities.
    public let restitutionVelocityThreshold: Float

    /// Sleep velocity threshold - objects below this speed may sleep.
    public let sleepVelocityThreshold: Float

    /// Sleep angular velocity threshold.
    public let sleepAngularVelocityThreshold: Float

    /// Whether to collect timing statistics during solve.
    /// When false (default), avoids non-deterministic CFAbsoluteTimeGetCurrent calls.
    /// Enable only for profiling/debugging.
    public let collectTimingStats: Bool

    public init(
        velocityIterations: Int = 8,
        positionIterations: Int = 3,
        contactSlop: Float = 0.005,
        baumgarte: Float = 0.2,
        warmStarting: Bool = true,
        warmStartScale: Float = 0.9,
        shockPropagation: Bool = true,
        maxImpulse: Float = 1000.0,
        restitutionVelocityThreshold: Float = 1.0,
        sleepVelocityThreshold: Float = 0.1,
        sleepAngularVelocityThreshold: Float = 0.1,
        collectTimingStats: Bool = false
    ) {
        self.velocityIterations = max(1, velocityIterations)
        self.positionIterations = max(0, positionIterations)
        self.contactSlop = max(0, contactSlop)
        self.baumgarte = SimMath.clamp01(baumgarte)
        self.warmStarting = warmStarting
        self.warmStartScale = SimMath.clamp01(warmStartScale)
        self.shockPropagation = shockPropagation
        self.maxImpulse = max(0, maxImpulse)
        self.restitutionVelocityThreshold = max(0, restitutionVelocityThreshold)
        self.sleepVelocityThreshold = max(0, sleepVelocityThreshold)
        self.sleepAngularVelocityThreshold = max(0, sleepAngularVelocityThreshold)
        self.collectTimingStats = collectTimingStats
    }

    /// Default configuration suitable for most games.
    public static let `default` = SolverConfiguration()

    /// High quality configuration for precise simulations.
    public static let highQuality = SolverConfiguration(
        velocityIterations: 16,
        positionIterations: 6,
        contactSlop: 0.001,
        baumgarte: 0.3,
        warmStarting: true,
        warmStartScale: 0.95,
        shockPropagation: true,
        maxImpulse: 2000.0,
        restitutionVelocityThreshold: 0.5,
        sleepVelocityThreshold: 0.05,
        sleepAngularVelocityThreshold: 0.05
    )

    /// Fast configuration for mobile/performance-constrained scenarios.
    public static let fast = SolverConfiguration(
        velocityIterations: 4,
        positionIterations: 2,
        contactSlop: 0.01,
        baumgarte: 0.15,
        warmStarting: true,
        warmStartScale: 0.85,
        shockPropagation: false,
        maxImpulse: 500.0,
        restitutionVelocityThreshold: 2.0,
        sleepVelocityThreshold: 0.2,
        sleepAngularVelocityThreshold: 0.2
    )
}

// MARK: - Solver Configuration Builder

public extension SolverConfiguration {
    /// Returns a copy with different velocity iterations.
    func withVelocityIterations(_ iterations: Int) -> SolverConfiguration {
        SolverConfiguration(
            velocityIterations: iterations,
            positionIterations: positionIterations,
            contactSlop: contactSlop,
            baumgarte: baumgarte,
            warmStarting: warmStarting,
            warmStartScale: warmStartScale,
            shockPropagation: shockPropagation,
            maxImpulse: maxImpulse,
            restitutionVelocityThreshold: restitutionVelocityThreshold,
            sleepVelocityThreshold: sleepVelocityThreshold,
            sleepAngularVelocityThreshold: sleepAngularVelocityThreshold,
            collectTimingStats: collectTimingStats
        )
    }

    /// Returns a copy with different position iterations.
    func withPositionIterations(_ iterations: Int) -> SolverConfiguration {
        SolverConfiguration(
            velocityIterations: velocityIterations,
            positionIterations: iterations,
            contactSlop: contactSlop,
            baumgarte: baumgarte,
            warmStarting: warmStarting,
            warmStartScale: warmStartScale,
            shockPropagation: shockPropagation,
            maxImpulse: maxImpulse,
            restitutionVelocityThreshold: restitutionVelocityThreshold,
            sleepVelocityThreshold: sleepVelocityThreshold,
            sleepAngularVelocityThreshold: sleepAngularVelocityThreshold,
            collectTimingStats: collectTimingStats
        )
    }

    /// Returns a copy with warm starting enabled or disabled.
    func withWarmStarting(_ enabled: Bool) -> SolverConfiguration {
        SolverConfiguration(
            velocityIterations: velocityIterations,
            positionIterations: positionIterations,
            contactSlop: contactSlop,
            baumgarte: baumgarte,
            warmStarting: enabled,
            warmStartScale: warmStartScale,
            shockPropagation: shockPropagation,
            maxImpulse: maxImpulse,
            restitutionVelocityThreshold: restitutionVelocityThreshold,
            sleepVelocityThreshold: sleepVelocityThreshold,
            sleepAngularVelocityThreshold: sleepAngularVelocityThreshold,
            collectTimingStats: collectTimingStats
        )
    }

    /// Returns a copy with shock propagation enabled or disabled.
    func withShockPropagation(_ enabled: Bool) -> SolverConfiguration {
        SolverConfiguration(
            velocityIterations: velocityIterations,
            positionIterations: positionIterations,
            contactSlop: contactSlop,
            baumgarte: baumgarte,
            warmStarting: warmStarting,
            warmStartScale: warmStartScale,
            shockPropagation: enabled,
            maxImpulse: maxImpulse,
            restitutionVelocityThreshold: restitutionVelocityThreshold,
            sleepVelocityThreshold: sleepVelocityThreshold,
            sleepAngularVelocityThreshold: sleepAngularVelocityThreshold,
            collectTimingStats: collectTimingStats
        )
    }

    /// Returns a copy with timing stats collection enabled or disabled.
    func withTimingStats(_ enabled: Bool) -> SolverConfiguration {
        SolverConfiguration(
            velocityIterations: velocityIterations,
            positionIterations: positionIterations,
            contactSlop: contactSlop,
            baumgarte: baumgarte,
            warmStarting: warmStarting,
            warmStartScale: warmStartScale,
            shockPropagation: shockPropagation,
            maxImpulse: maxImpulse,
            restitutionVelocityThreshold: restitutionVelocityThreshold,
            sleepVelocityThreshold: sleepVelocityThreshold,
            sleepAngularVelocityThreshold: sleepAngularVelocityThreshold,
            collectTimingStats: enabled
        )
    }
}
