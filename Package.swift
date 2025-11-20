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
            exact: "0.1.0"
        )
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
                .product(name: "AxisCore", package: "Axis")
            ]
        ),
        .target(
            name: "NumenSimulation",
            dependencies: [
                "NumenCore",
                .product(name: "AxisCore", package: "Axis")
            ]
        ),
        .target(
            name: "NumenNetwork",
            dependencies: [
                "NumenCore"
            ]
        ),
        .target(
            name: "NumenRuntime",
            dependencies: [
                "NumenCore",
                "NumenSimulation",
                "NumenNetwork"
            ]
        ),
        .target(
            name: "NumenRealityKit",
            dependencies: [
                "NumenCore",
                "NumenRuntime"
            ]
        ),
        .testTarget(
            name: "NumenCoreTests",
            dependencies: ["NumenCore"]
        ),
        .testTarget(
            name: "NumenNetworkTests",
            dependencies: ["NumenNetwork", "NumenCore"]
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
            dependencies: ["NumenSimulation"],
            resources: [
                .process("Resources")
            ]
        ),
        .testTarget(
            name: "NumenIntegrationTests",
            dependencies: ["Numen"]
        ),
    ]
)
