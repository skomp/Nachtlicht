// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Nachtlicht",
    platforms: [.macOS(.v26)],
    products: [
        .executable(name: "Nachtlicht", targets: ["Nachtlicht"]),
        .executable(name: "NachtlichtExtendedApp", targets: ["NachtlichtExtendedApp"]),
        .executable(name: "NachtlichtLEDHelper", targets: ["NachtlichtLEDHelper"]),
    ],
    targets: [
        .target(name: "NachtlichtCore"),
        .target(name: "NachtlichtPlatform", dependencies: ["NachtlichtCore"]),
        .target(name: "NachtlichtUI", dependencies: ["NachtlichtCore", "NachtlichtPlatform"]),
        .target(name: "NachtlichtExtended", dependencies: ["NachtlichtCore", "NachtlichtLEDShared"]),
        .target(name: "NachtlichtLEDShared"),
        .target(name: "CSMC", linkerSettings: [.linkedFramework("IOKit")]),
        .executableTarget(name: "NachtlichtLEDHelper", dependencies: ["NachtlichtLEDShared", "CSMC"]),
        .executableTarget(name: "Nachtlicht", dependencies: ["NachtlichtUI"]),
        .executableTarget(name: "NachtlichtExtendedApp", dependencies: ["NachtlichtUI", "NachtlichtExtended"]),
        .testTarget(name: "NachtlichtCoreTests", dependencies: ["NachtlichtCore"]),
        .testTarget(name: "NachtlichtExtendedTests", dependencies: ["NachtlichtExtended"]),
        .testTarget(name: "NachtlichtLEDSharedTests", dependencies: ["NachtlichtLEDShared"]),
        .testTarget(
            name: "NachtlichtUITests",
            dependencies: ["NachtlichtUI", "NachtlichtCore", "NachtlichtPlatform"]),
    ],
    swiftLanguageModes: [.v6]
)
