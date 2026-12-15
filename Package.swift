// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Listy",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "Listy",
            path: "Sources/Listy"
        ),
        // Run with `swift test`: checks Quick add, repeats and report windows.
        .testTarget(
            name: "ListyTests",
            dependencies: ["Listy"],
            path: "Tests/ListyTests"
        )
    ]
)
