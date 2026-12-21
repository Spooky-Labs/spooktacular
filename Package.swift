// swift-tools-version: 6.2
import PackageDescription

// Xcode builds and signs the products. This target compiles the same sources
// without running either process's main.swift or registering a launchd job.
let package = Package(
    name: "Spooktacular",
    platforms: [.macOS("27.0")],
    dependencies: [
        .package(url: "https://github.com/apple/swift-argument-parser.git", from: "1.8.2"),
        .package(url: "https://github.com/tuist/Noora.git", from: "0.57.9"),
        .package(url: "https://github.com/apple/swift-configuration.git", from: "1.6.0"),
        .package(url: "https://github.com/apple/swift-log.git", from: "1.7.0"),
    ],
    targets: [
        .target(
            name: "SpookCore",
            dependencies: [
                .product(name: "ArgumentParser", package: "swift-argument-parser"),
                .product(name: "Noora", package: "Noora"),
                .product(name: "Configuration", package: "swift-configuration"),
                .product(name: "Logging", package: "swift-log"),
            ],
            path: "Sources",
            exclude: ["CLI/main.swift", "Daemon/main.swift", "Daemon/Spooktacular.icon", "Daemon/Spook.entitlements"],
            swiftSettings: [.treatAllWarnings(as: .error)]
        ),
        .testTarget(name: "SpookTests", dependencies: ["SpookCore"], path: "Tests",
                    swiftSettings: [.treatAllWarnings(as: .error)])
    ],
    swiftLanguageModes: [.v6]
)
