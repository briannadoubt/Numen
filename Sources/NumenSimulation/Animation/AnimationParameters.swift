import Foundation
import NumenCore

/// Type of animation parameter.
@frozen
public enum AnimationParameterType: String, Sendable, Codable, Hashable {
    case float
    case int
    case bool
    case trigger
}

/// Value wrapper for animation parameters.
@frozen
public enum AnimationParameterValue: Sendable, Codable, Hashable {
    case float(Float)
    case int(Int)
    case bool(Bool)
    case trigger(Bool)

    public var type: AnimationParameterType {
        switch self {
        case .float: return .float
        case .int: return .int
        case .bool: return .bool
        case .trigger: return .trigger
        }
    }
}

/// Container for animation state machine parameters.
///
/// Parameters are named values that can be set from gameplay code and used
/// in transition conditions. Trigger parameters automatically reset after
/// being consumed by a transition.
@frozen
public struct AnimationParameters: Sendable, Codable, Hashable {
    /// The parameter values keyed by name.
    public var values: [String: AnimationParameterValue]

    /// Triggers that are pending consumption.
    public var pendingTriggers: Set<String>

    public init(
        values: [String: AnimationParameterValue] = [:],
        pendingTriggers: Set<String> = []
    ) {
        self.values = values
        self.pendingTriggers = pendingTriggers
    }

    // MARK: - Float Parameters

    /// Gets a float parameter value.
    public func float(_ name: String) -> Float? {
        guard case .float(let value) = values[name] else { return nil }
        return value
    }

    /// Sets a float parameter value.
    public mutating func setFloat(_ name: String, _ value: Float) {
        values[name] = .float(value)
    }

    // MARK: - Int Parameters

    /// Gets an integer parameter value.
    public func int(_ name: String) -> Int? {
        guard case .int(let value) = values[name] else { return nil }
        return value
    }

    /// Sets an integer parameter value.
    public mutating func setInt(_ name: String, _ value: Int) {
        values[name] = .int(value)
    }

    // MARK: - Bool Parameters

    /// Gets a boolean parameter value.
    public func bool(_ name: String) -> Bool? {
        guard case .bool(let value) = values[name] else { return nil }
        return value
    }

    /// Sets a boolean parameter value.
    public mutating func setBool(_ name: String, _ value: Bool) {
        values[name] = .bool(value)
    }

    // MARK: - Trigger Parameters

    /// Checks if a trigger is currently set (pending).
    public func isTriggerSet(_ name: String) -> Bool {
        pendingTriggers.contains(name)
    }

    /// Sets (fires) a trigger. The trigger will remain set until consumed.
    public mutating func setTrigger(_ name: String) {
        values[name] = .trigger(true)
        pendingTriggers.insert(name)
    }

    /// Resets a trigger after it has been consumed by a transition.
    public mutating func consumeTrigger(_ name: String) {
        pendingTriggers.remove(name)
        if case .trigger = values[name] {
            values[name] = .trigger(false)
        }
    }

    /// Resets all pending triggers.
    public mutating func consumeAllTriggers() {
        for trigger in pendingTriggers {
            if case .trigger = values[trigger] {
                values[trigger] = .trigger(false)
            }
        }
        pendingTriggers.removeAll()
    }

    // MARK: - Generic Access

    /// Gets the type of a parameter.
    public func type(of name: String) -> AnimationParameterType? {
        values[name]?.type
    }

    /// Gets all parameter names.
    public var parameterNames: [String] {
        Array(values.keys)
    }

    /// Removes a parameter.
    public mutating func remove(_ name: String) {
        values.removeValue(forKey: name)
        pendingTriggers.remove(name)
    }

    /// Clears all parameters.
    public mutating func clear() {
        values.removeAll()
        pendingTriggers.removeAll()
    }
}

// MARK: - Convenience Extensions

extension AnimationParameters {
    /// Sets a parameter value using type inference.
    public mutating func set<T>(_ name: String, _ value: T) {
        switch value {
        case let floatValue as Float:
            setFloat(name, floatValue)
        case let intValue as Int:
            setInt(name, intValue)
        case let boolValue as Bool:
            setBool(name, boolValue)
        default:
            break
        }
    }
}
