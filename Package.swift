// swift-tools-version: 6.2
import PackageDescription

// Xcode builds and signs the products. This target compiles the same sources
// without running either process's main.swift or registering a launchd job.
let package = Package(
    name: "Spooktacular",
    platforms: [.macOS("27.0")],
    targets: [
        .target(name: "SpookCore", path: ".",
                exclude: ["Daemon/main.swift", "MyTool/main.swift", "Tests", "Service",
                          "vendor", "build", "fastlane", "README.md", "ROADMAP.md", "Gemfile", "Gemfile.lock",
                          "ACCESSIBILITY.md", "AGENTS.md", "CITATION.cff", "CODE_OF_CONDUCT.md", "CONTRIBUTING.md",
                          "LICENSE", "SECURITY.md", "docs",
                          "spooktacular.xcodeproj"],
                sources: ["Shared", "MyTool", "Daemon"]),
        .testTarget(name: "SpookTests", dependencies: ["SpookCore"], path: "Tests")
    ],
    swiftLanguageModes: [.v5]
)
