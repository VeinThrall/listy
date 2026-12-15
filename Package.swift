// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "AnimoDeadlines",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "AnimoDeadlines",
            path: "Sources/AnimoDeadlines"
        ),
        // Run with `swift test`: checks Quick add, repeats and report windows.
        .testTarget(
            name: "AnimoDeadlinesTests",
            dependencies: ["AnimoDeadlines"],
            path: "Tests/AnimoDeadlinesTests"
        )
    ]
)
