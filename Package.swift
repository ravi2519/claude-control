// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "ClaudeControl",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "ClaudeControl",
            path: "Sources/ClaudeControl",
            swiftSettings: [
                .unsafeFlags(["-strict-concurrency=minimal"])
            ]
        )
    ]
)
