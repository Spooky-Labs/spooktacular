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
        .package(url: "https://github.com/swiftlang/swift-subprocess.git", from: "1.0.3"),
        .package(url: "https://github.com/apple/swift-configuration.git", from: "1.6.0"),
        .package(url: "https://github.com/apple/swift-log.git", from: "1.7.0"),
        .package(url: "https://github.com/apple/swift-system.git", from: "1.9.1"),
    ],
    targets: [
        .target(
            name: "SpookCore",
            dependencies: [
                .product(name: "ArgumentParser", package: "swift-argument-parser"),
                .product(name: "Noora", package: "Noora"),
                .product(name: "Subprocess", package: "swift-subprocess"),
                .product(name: "Configuration", package: "swift-configuration"),
                .product(name: "Logging", package: "swift-log"),
                .product(name: "SystemPackage", package: "swift-system"),
            ],
            path: "Sources",
            exclude: ["CLI/main.swift", "Daemon/main.swift", "Daemon/Spooktacular.icon"],
            swiftSettings: [.treatAllWarnings(as: .error)]
        ),
        .testTarget(name: "SpookTests", dependencies: ["SpookCore"], path: "Tests",
                    swiftSettings: [.treatAllWarnings(as: .error)])
    ],
    swiftLanguageModes: [.v6]
)
