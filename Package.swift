// swift-tools-version: 6.2

import PackageDescription

let warningsAsErrors: [SwiftSetting] = [
    .treatAllWarnings(as: .error, .when(configuration: .debug))
]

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
        .library(
            name: "NumenDSL",
            targets: ["NumenDSL"]
        ),
        .library(
            name: "NumenNetworkVapor",
            targets: ["NumenNetworkVapor"]
        ),
        .executable(
            name: "NumenServer",
            targets: ["NumenServer"]
        ),
    ],
    dependencies: [
        .package(
            url: "https://github.com/briannadoubt/Axis.git",
            exact: "0.1.0"
        ),
        .package(
            url: "https://github.com/apple/swift-log.git",
            exact: "1.17.2"
        ),
        .package(
            url: "https://github.com/vapor/vapor.git",
            exact: "4.122.4"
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
            exclude: ["README.md"],
            swiftSettings: warningsAsErrors
        ),
        .target(
            name: "NumenCore",
            dependencies: [
                .product(name: "AxisCore", package: "Axis")
            ],
            exclude: ["README.md"],
            swiftSettings: warningsAsErrors
        ),
        .target(
            name: "NumenSimulation",
            dependencies: [
                "NumenCore",
                .product(name: "AxisCore", package: "Axis")
            ],
            exclude: ["README.md"],
            swiftSettings: warningsAsErrors
        ),
        .target(
            name: "NumenNetwork",
            dependencies: [
                "NumenCore"
            ],
            exclude: ["README.md"],
            swiftSettings: warningsAsErrors
        ),
        .target(
            name: "NumenRuntime",
            dependencies: [
                "NumenCore",
                "NumenSimulation",
                "NumenNetwork",
                .product(name: "Logging", package: "swift-log")
            ],
            exclude: ["README.md"],
            swiftSettings: warningsAsErrors
        ),
        .target(
            name: "NumenNetworkVapor",
            dependencies: [
                "NumenCore",
                "NumenNetwork",
                "NumenRuntime",
                .product(name: "Logging", package: "swift-log"),
                .product(name: "Vapor", package: "vapor")
            ],
            exclude: ["README.md"],
            swiftSettings: warningsAsErrors
        ),
        .target(
            name: "NumenRealityKit",
            dependencies: [
                "NumenCore",
                "NumenSimulation",
                "NumenRuntime"
            ],
            exclude: ["README.md"],
            swiftSettings: warningsAsErrors
        ),
        .target(
            name: "NumenDSL",
            dependencies: [
                "NumenCore",
                "NumenSimulation",
                "NumenRuntime",
                "NumenRealityKit"
            ],
            swiftSettings: warningsAsErrors
        ),
        .executableTarget(
            name: "NumenServer",
            dependencies: [
                "NumenCore",
                "NumenSimulation",
                "NumenNetwork",
                "NumenNetworkVapor",
                "NumenRuntime",
                .product(name: "Logging", package: "swift-log")
            ],
            exclude: ["README.md"],
            swiftSettings: warningsAsErrors
        ),
        .testTarget(
            name: "NumenCoreTests",
            dependencies: ["NumenCore"],
            swiftSettings: warningsAsErrors
        ),
        .testTarget(
            name: "NumenNetworkTests",
            dependencies: ["NumenNetwork", "NumenCore", "NumenSimulation"],
            resources: [
                .process("Resources")
            ],
            swiftSettings: warningsAsErrors
        ),
        .testTarget(
            name: "NumenRealityKitTests",
            dependencies: ["NumenRealityKit", "NumenSimulation"],
            swiftSettings: warningsAsErrors
        ),
        .testTarget(
            name: "NumenRuntimeTests",
            dependencies: ["NumenRuntime"],
            swiftSettings: warningsAsErrors
        ),
        .testTarget(
            name: "NumenNetworkVaporTests",
            dependencies: ["NumenNetworkVapor", "NumenNetwork", "NumenCore", .product(name: "Vapor", package: "vapor")],
            swiftSettings: warningsAsErrors
        ),
        .testTarget(
            name: "NumenSimulationTests",
            dependencies: ["NumenSimulation"],
            resources: [
                .process("Resources")
            ],
            swiftSettings: warningsAsErrors
        ),
        .testTarget(
            name: "NumenServerTests",
            dependencies: ["NumenServer"],
            swiftSettings: warningsAsErrors
        ),
        .testTarget(
            name: "NumenServerHarness",
            dependencies: ["NumenServer", "NumenRuntime", "NumenSimulation"],
            swiftSettings: warningsAsErrors
        ),
        .testTarget(
            name: "NumenIntegrationTests",
            dependencies: ["Numen"],
            swiftSettings: warningsAsErrors
        ),
        .testTarget(
            name: "NumenDSLTests",
            dependencies: ["NumenDSL"],
            swiftSettings: warningsAsErrors
        ),
    ],
    swiftLanguageModes: [.v6]
)
