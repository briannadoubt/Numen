import NumenCore

/// Protocol for entities that can have modifiers applied.
/// All primitives conform to this to enable the modifier chain pattern.
public protocol EntityModifiable: NumenContent {
    var descriptor: EntityDescriptor { get set }

    /// Apply a transformation to the descriptor and return a new instance.
    func withDescriptor(_ transform: (inout EntityDescriptor) -> Void) -> Self
}

// MARK: - Transform Modifiers

extension EntityModifiable {
    /// Set the position of the entity.
    public func position(_ position: SimVec3) -> Self {
        withDescriptor { $0.transform.position = position }
    }

    /// Set the position using individual components.
    public func position(x: Float = 0, y: Float = 0, z: Float = 0) -> Self {
        position(SimVec3(x: x, y: y, z: z))
    }

    /// Set only the Y position (convenient for vertical placement).
    public func position(y: Float) -> Self {
        withDescriptor { $0.transform.position.y = y }
    }

    /// Set the rotation of the entity.
    public func rotation(_ rotation: SimAngle) -> Self {
        withDescriptor { $0.transform.rotation = rotation }
    }

    /// Set rotation around the Y axis by angle in radians.
    /// Note: SimAngle represents yaw (Y-axis rotation) only.
    public func rotation(radians: Float) -> Self {
        rotation(SimAngle(radians: radians))
    }

    /// Set rotation around the Y axis by angle in degrees.
    public func rotation(degrees: Float) -> Self {
        rotation(SimAngle(degrees: degrees))
    }

    /// Set uniform scale.
    public func scale(_ scale: Float) -> Self {
        self.scale(SimVec3(x: scale, y: scale, z: scale))
    }

    /// Set non-uniform scale.
    public func scale(_ scale: SimVec3) -> Self {
        withDescriptor { $0.transform.scale = scale }
    }

    /// Set scale using individual components.
    public func scale(x: Float = 1, y: Float = 1, z: Float = 1) -> Self {
        scale(SimVec3(x: x, y: y, z: z))
    }
}


// MARK: - Visual Modifiers

extension EntityModifiable {
    /// Set the material for the entity.
    public func material(_ material: MaterialDescriptor) -> Self {
        withDescriptor { $0.modifiers.material = material }
    }

    /// Set a simple color material.
    public func color(_ color: PrimitiveColor) -> Self {
        material(.color(color))
    }

    /// Set the opacity of the entity.
    public func opacity(_ opacity: Float) -> Self {
        withDescriptor { $0.modifiers.opacity = opacity }
    }
}
