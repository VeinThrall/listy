// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Listy",
    platforms: [.macOS(.v14)],
    targets: [
        // Tester codes and the update notice: shared by the app and the developer's code tool.
        .target(
            name: "ListyAccess",
            path: "Sources/ListyAccess"
        ),
        .executableTarget(
            name: "Listy",
            dependencies: ["ListyAccess"],
            path: "Sources/Listy"
        ),
        // Listy Codes: makes tester codes. For the developer's own Mac only.
        .executableTarget(
            name: "ListyCodes",
            dependencies: ["ListyAccess"],
            path: "Sources/ListyCodes"
        ),
        // Run with `swift test`: checks Quick add, repeats and report windows.
        .testTarget(
            name: "ListyTests",
            dependencies: ["Listy", "ListyAccess"],
            path: "Tests/ListyTests"
        )
    ]
)
