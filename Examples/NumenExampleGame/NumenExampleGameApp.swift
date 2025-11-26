#if canImport(SwiftUI) && canImport(RealityKit)
import SwiftUI

@main
struct NumenExampleGameApp: App {
    var body: some Scene {
        WindowGroup {
            GameView()
        }
    }
}
#else
import Foundation

@main
struct NumenExampleGameStub {
    static func main() {
        print("NumenExampleGame requires SwiftUI + RealityKit and is intended for macOS/iPadOS builds.")
    }
}
#endif
