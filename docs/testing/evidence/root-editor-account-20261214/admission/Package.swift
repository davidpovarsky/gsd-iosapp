// swift-tools-version: 6.2
import PackageDescription

// Original product files only. SyncCoordinator is the existing compile-only fixture.
let package = Package(
    name: "GSDWorkspaceMutationAdmission",
    defaultLocalization: "zh-Hans",
    platforms: [.macOS(.v26)],
    dependencies: [
        .package(path: "../source/GSDKit"),
        .package(url: "https://github.com/groue/GRDB.swift", exact: "7.12.0"),
        .package(url: "https://github.com/davidpovarsky/task-visualization-kit.git",
                 revision: "5d2a8eb8d5fafb0797036e8dee0f9b2fcb71b381")
    ],
    targets: [
        .target(name: "HanlinPlatformContracts", resources: [.process("Resources")]),
        .target(name: "HanlinHostContracts", dependencies: ["HanlinPlatformContracts"]),
        .target(name: "GSDHanlinAgent", dependencies: [
            .product(name: "GSDModel", package: "GSDKit"),
            .product(name: "GSDStore", package: "GSDKit"), "HanlinHostContracts"]),
        .target(name: "GSDWorkspaceMutationConsumer", dependencies: [
            "HanlinHostContracts",
            .product(name: "GSDModel", package: "GSDKit"),
            .product(name: "GSDStore", package: "GSDKit"),
            .product(name: "GSDWire", package: "GSDKit"),
            .product(name: "GSDSync", package: "GSDKit"),
            .product(name: "TaskVisualizationKit", package: "task-visualization-kit")
        ], swiftSettings: [.define("GSD_HANLIN_ADMISSION_FIXTURE")]),
        .testTarget(name: "GSDWorkspaceMutationAdmissionTests", dependencies: [
            "GSDWorkspaceMutationConsumer", "GSDHanlinAgent", "HanlinHostContracts",
            .product(name: "GSDModel", package: "GSDKit"),
            .product(name: "GSDStore", package: "GSDKit"),
            .product(name: "GSDWire", package: "GSDKit"),
            .product(name: "GSDSync", package: "GSDKit"),
            .product(name: "GRDB", package: "GRDB.swift")
        ])
    ],
    swiftLanguageModes: [.v6]
)
