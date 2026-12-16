// swift-tools-version: 6.2
import PackageDescription

// Xcode builds and signs the products. This target compiles the same sources
// without running either process's main.swift or registering a launchd job.
let package = Package(
    name: "Spooktacular",
    platforms: [.macOS("27.0")],
    targets: [
        .target(
            name: "SpookCore",
            path: "Sources",
            exclude: ["CLI/main.swift", "Daemon/main.swift"]
        ),
        .testTarget(name: "SpookTests", dependencies: ["SpookCore"], path: "Tests")
    ],
    swiftLanguageModes: [.v5]
)
