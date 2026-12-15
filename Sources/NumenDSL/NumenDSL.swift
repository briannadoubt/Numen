// NumenDSL - Declarative SwiftUI-style API for Numen Engine
//
// This module provides a result builder-based DSL for creating game scenes
// with a syntax inspired by SwiftUI. The scene is the root object, and
// modifiers opt entities into simulation, input, and networking features.
//
// Quick Start:
// ```swift
// import SwiftUI
// import NumenDSL
//
// struct ContentView: View {
//     var body: some View {
//         NumenView(scene: NumenScene {
//             Sphere(radius: 0.2, color: .blue).position(y: 1)
//             Ground(size: 10)
//         }.tickRate(60))
//     }
// }
// ```

@_exported import NumenCore
@_exported import NumenRuntime

// Re-export types for convenience
public typealias EntityID = NumenCore.EntityID
public typealias SimVec3 = NumenCore.SimVec3
public typealias SimAngle = NumenCore.SimAngle
public typealias EngineAuthorityMode = NumenCore.EngineAuthorityMode
