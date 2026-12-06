// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Nachtlicht",
    platforms: [.macOS(.v26)],
    products: [
        .executable(name: "Nachtlicht", targets: ["Nachtlicht"]),
        .executable(name: "NachtlichtExtendedApp", targets: ["NachtlichtExtendedApp"]),
    ],
    targets: [
        .target(name: "NachtlichtCore"),
        .target(name: "NachtlichtPlatform", dependencies: ["NachtlichtCore"]),
        .target(name: "NachtlichtUI", dependencies: ["NachtlichtCore", "NachtlichtPlatform"]),
        .target(name: "NachtlichtExtended", dependencies: ["NachtlichtCore"]),
        .executableTarget(name: "Nachtlicht", dependencies: ["NachtlichtUI"]),
        .executableTarget(name: "NachtlichtExtendedApp", dependencies: ["NachtlichtUI", "NachtlichtExtended"]),
        .testTarget(name: "NachtlichtCoreTests", dependencies: ["NachtlichtCore"]),
        .testTarget(name: "NachtlichtExtendedTests", dependencies: ["NachtlichtExtended"]),
        .testTarget(
            name: "NachtlichtUITests",
            dependencies: ["NachtlichtUI", "NachtlichtCore", "NachtlichtPlatform"]),
    ],
    swiftLanguageModes: [.v6]
)
