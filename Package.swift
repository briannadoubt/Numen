// swift-tools-version: 6.2

import PackageDescription

let warningsAsErrors: [SwiftSetting] = [
    .treatAllWarnings(as: .error, .when(configuration: .debug))
]

// Platform-specific targets - NumenRealityKit and NumenDSL require Apple platforms
#if os(macOS) || os(iOS) || os(tvOS) || os(visionOS) || os(watchOS)
let appleOnlyTargets: [Target] = [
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
    .testTarget(
        name: "NumenRealityKitTests",
        dependencies: ["NumenRealityKit", "NumenSimulation"],
        swiftSettings: warningsAsErrors
    ),
    .testTarget(
        name: "NumenDSLTests",
        dependencies: ["NumenDSL"],
        swiftSettings: warningsAsErrors
    ),
]

let numenUmbrellaTarget: [Target] = [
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
    .testTarget(
        name: "NumenIntegrationTests",
        dependencies: ["Numen"],
        swiftSettings: warningsAsErrors
    ),
]

let numenLibraryProducts: [Product] = [
    .library(
        name: "Numen",
        targets: ["Numen"]
    ),
    .library(
        name: "NumenDSL",
        targets: ["NumenDSL"]
    ),
]
#else
let appleOnlyTargets: [Target] = []
let numenUmbrellaTarget: [Target] = []
let numenLibraryProducts: [Product] = []
#endif

let package = Package(
    name: "Numen",
    platforms: [
        .iOS(.v26),
        .macOS(.v26),
        .tvOS(.v26),
        .visionOS(.v26),
        .macCatalyst(.v26),
    ],
    products: numenLibraryProducts + [
        .library(
            name: "NumenCore",
            targets: ["NumenCore"]
        ),
        .library(
            name: "NumenSimulation",
            targets: ["NumenSimulation"]
        ),
        .library(
            name: "NumenNetwork",
            targets: ["NumenNetwork"]
        ),
        .library(
            name: "NumenRuntime",
            targets: ["NumenRuntime"]
        ),
        .library(
            name: "NumenNetworkVapor",
            targets: ["NumenNetworkVapor"]
        ),
        .library(
            name: "AxisCore",
            targets: ["AxisCore"]
        ),
        .executable(
            name: "NumenServer",
            targets: ["NumenServer"]
        ),
    ],
    dependencies: [
        .package(
            url: "https://github.com/apple/swift-log.git",
            exact: "1.5.4"
        ),
        .package(
            url: "https://github.com/vapor/vapor.git",
            exact: "4.92.2"
        )
    ],
    targets: [
        // Local AxisCore implementation (cross-platform)
        .target(
            name: "AxisCore",
            dependencies: [],
            swiftSettings: warningsAsErrors
        ),
        .target(
            name: "NumenCore",
            dependencies: [
                "AxisCore"
            ],
            exclude: ["README.md"],
            swiftSettings: warningsAsErrors
        ),
        .target(
            name: "NumenSimulation",
            dependencies: [
                "NumenCore",
                "AxisCore"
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
                "NumenNetwork",
                .product(name: "Logging", package: "swift-log"),
                .product(name: "Vapor", package: "vapor")
            ],
            exclude: ["README.md"],
            swiftSettings: warningsAsErrors
        ),
        .executableTarget(
            name: "NumenServer",
            dependencies: [
                "NumenCore",
                "NumenSimulation",
                "NumenNetwork",
                "NumenRuntime",
                .product(name: "Logging", package: "swift-log")
            ],
            exclude: ["README.md"],
            swiftSettings: warningsAsErrors
        ),
        .testTarget(
            name: "NumenCoreTests",
            dependencies: ["NumenCore", "AxisCore"],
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
    ] + appleOnlyTargets + numenUmbrellaTarget,
    swiftLanguageModes: [.v6]
)
