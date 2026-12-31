// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "StarforgeLab",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "StarforgeCore", targets: ["StarforgeCore"]),
        .library(name: "StarforgeMetal", type: .dynamic, targets: ["StarforgeMetal"]),
        .library(name: "StarforgeEngine", targets: ["StarforgeEngine"]),
        .library(name: "StarforgePersistence", targets: ["StarforgePersistence"]),
        .executable(name: "StarforgeLab", targets: ["StarforgeLab"]),
        .executable(name: "StarforgeMovie", targets: ["StarforgeMovie"]),
        .executable(name: "StarforgeLabChecks", targets: ["StarforgeLabChecks"]),
        .executable(name: "StarforgeLabParity", targets: ["StarforgeLabParity"])
    ],
    targets: [
        .target(
            name: "StarforgeCore",
            path: "StarforgeLab/Packages/StarforgeCore/Sources"
        ),
        .target(
            name: "StarforgeMetal",
            dependencies: ["StarforgeCore"],
            path: "StarforgeLab/Packages/StarforgeMetal/Sources"
        ),
        .target(
            name: "StarforgeEngine",
            dependencies: ["StarforgeCore"],
            path: "StarforgeLab/Packages/StarforgeEngine/Sources"
        ),
        .target(
            name: "StarforgePersistence",
            dependencies: ["StarforgeCore"],
            path: "StarforgeLab/Packages/StarforgePersistence/Sources"
        ),
        .executableTarget(
            name: "StarforgeLab",
            dependencies: ["StarforgeCore", "StarforgeEngine", "StarforgePersistence", "StarforgeMetal"],
            path: "StarforgeLab/App/Sources"
        ),
        .executableTarget(name: "StarforgeMovie", path: "StarforgeLab/Movie/Sources"),
        .executableTarget(
            name: "StarforgeLabChecks",
            dependencies: ["StarforgeCore", "StarforgeEngine", "StarforgePersistence", "StarforgeMetal"],
            path: "StarforgeLab/Checks/Sources"
        ),
        .executableTarget(
            name: "StarforgeLabParity",
            dependencies: ["StarforgeCore", "StarforgeEngine"],
            path: "StarforgeLab/Parity/Sources"
        ),
        .testTarget(
            name: "StudioTests",
            dependencies: ["StarforgeLab", "StarforgeCore", "StarforgePersistence"],
            path: "StarforgeLab/Tests"
        )
    ],
    swiftLanguageModes: [.v6]
)
