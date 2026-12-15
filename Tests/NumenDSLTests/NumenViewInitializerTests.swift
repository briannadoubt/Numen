#if canImport(SwiftUI) && canImport(RealityKit)
import NumenDSL
import SwiftUI
import Testing

@MainActor
@Test func numenViewAcceptsInlineSceneBuilderContent() {
    _ = NumenView {
        Sphere(radius: 0.2, color: .blue).position(y: 1)
        Ground(size: 10)
    }
    _ = NumenView {}
}
#endif
