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
        ),
        .package(
            url: "https://github.com/apple/swift-log.git",
            exact: "1.5.4"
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
            ],
            exclude: ["README.md"]
        ),
        .target(
            name: "NumenCore",
            dependencies: [
                .product(name: "AxisCore", package: "Axis")
            ],
            exclude: ["README.md"]
        ),
        .target(
            name: "NumenSimulation",
            dependencies: [
                "NumenCore",
                .product(name: "AxisCore", package: "Axis")
            ],
            exclude: ["README.md"]
        ),
        .target(
            name: "NumenNetwork",
            dependencies: [
                "NumenCore"
            ],
            exclude: ["README.md"]
        ),
        .target(
            name: "NumenRuntime",
            dependencies: [
                "NumenCore",
                "NumenSimulation",
                "NumenNetwork",
                .product(name: "Logging", package: "swift-log")
            ],
            exclude: ["README.md"]
        ),
        .target(
            name: "NumenRealityKit",
            dependencies: [
                "NumenCore",
                "NumenSimulation",
                "NumenRuntime"
            ],
            exclude: ["README.md"]
        ),
        .testTarget(
            name: "NumenCoreTests",
            dependencies: ["NumenCore"]
        ),
        .testTarget(
            name: "NumenNetworkTests",
            dependencies: ["NumenNetwork", "NumenCore", "NumenSimulation"],
            resources: [
                .process("Resources")
            ]
        ),
        .testTarget(
            name: "NumenRealityKitTests",
            dependencies: ["NumenRealityKit", "NumenSimulation"]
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
