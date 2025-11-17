// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "Numen",
    platforms: [
        .iOS(.v26),
        .macOS(.v26),
        .tvOS(.v26),
        .visionOS(.v26),
        .macCatalyst(.v26),
    ],
    products: [
        .library(
            name: "Numen",
            targets: ["Numen"]
        ),
    ],
    dependencies: [
        .package(
            url: "https://github.com/briannadoubt/Axis.git",
            branch: "main"
        ),
    ],
    targets: [
        .target(
            name: "Numen",
            dependencies: [
                "NumenCore",
                "NumenNetwork",
                "NumenRealityKit",
                "NumenRuntime",
                "NumenSimulation",
            ]
        ),
        .target(
            name: "NumenCore",
            dependencies: [
                .product(name: "Axis", package: "Axis"),
            ]
        ),
        .target(name: "NumenNetwork"),
        .target(name: "NumenRealityKit"),
        .target(name: "NumenRuntime"),
        .target(name: "NumenSimulation"),
        .testTarget(
            name: "NumenCoreTests",
            dependencies: ["NumenCore"]
        ),
        .testTarget(
            name: "NumenNetworkTests",
            dependencies: ["NumenNetwork"]
        ),
        .testTarget(
            name: "NumenRealityKitTests",
            dependencies: ["NumenRealityKit"]
        ),
        .testTarget(
            name: "NumenRuntimeTests",
            dependencies: ["NumenRuntime"]
        ),
        .testTarget(
            name: "NumenSimulationTests",
            dependencies: ["NumenSimulation"]
        ),
        .testTarget(
            name: "NumenIntegrationTests",
            dependencies: ["Numen"]
        ),
    ]
)
