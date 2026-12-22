// swift-tools-version: 5.9
import PackageDescription

// bhpan-for-mac — native macOS client for BUAA bhpan (AnyShare 7).
//
// BHPanCore:        Foundation-only engine (OAuth, efast API, sync planner/executor, metadata index).
// BHPanCLI:         the `bhpan` command line.
// BHPanApp:         AppKit status item + SwiftUI windows (onboarding, settings).
// BHPanFileProvider: Finder FileProvider extension, assembled into the app bundle as an appex.
// macOS 13 floor; CLT toolchain only, no third-party deps.
let package = Package(
    name: "bhpan-for-mac",
    defaultLocalization: "en",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "BHPanCore", targets: ["BHPanCore"]),
        .executable(name: "bhpan", targets: ["BHPanCLI"]),
        .executable(name: "BHPanApp", targets: ["BHPanApp"]),
        .executable(name: "BHPanFileProvider", targets: ["BHPanFileProvider"]),
    ],
    targets: [
        .target(name: "BHPanCore"),
        .executableTarget(name: "BHPanCLI", dependencies: ["BHPanCore"]),
        .executableTarget(name: "BHPanApp", dependencies: ["BHPanCore"]),
        .executableTarget(
            name: "BHPanFileProvider",
            dependencies: ["BHPanCore"],
            // App extensions enter through NSExtensionMain, not a Swift main.
            linkerSettings: [.unsafeFlags(["-Xlinker", "-e", "-Xlinker", "_NSExtensionMain"])]
        ),
        .testTarget(name: "BHPanCoreTests", dependencies: ["BHPanCore"]),
    ]
)
