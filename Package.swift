// swift-tools-version: 5.9
import PackageDescription

// bhpan-for-mac — native macOS client for BUAA bhpan (AnyShare 7).
//
// BHPanCore: Foundation-only engine (OAuth, efast API, sync planner/executor).
// BHPanCLI:  the `bhpan` command line.
// BHPanApp:  AppKit status item + SwiftUI windows.
// macOS 13 floor: matches Keepers; CLT toolchain only, no third-party deps.
let package = Package(
    name: "bhpan-for-mac",
    defaultLocalization: "en",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "BHPanCore", targets: ["BHPanCore"]),
        .executable(name: "bhpan", targets: ["BHPanCLI"]),
        .executable(name: "BHPanApp", targets: ["BHPanApp"]),
    ],
    targets: [
        .target(name: "BHPanCore"),
        .executableTarget(name: "BHPanCLI", dependencies: ["BHPanCore"]),
        .executableTarget(name: "BHPanApp", dependencies: ["BHPanCore"]),
        .testTarget(name: "BHPanCoreTests", dependencies: ["BHPanCore"]),
    ]
)
