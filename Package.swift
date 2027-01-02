// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Listy",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Listy", targets: ["Listy"]),
        // (For the admin's own app, a separate package in the Admin folder.)
        .library(name: "ListyAccess", targets: ["ListyAccess"])
    ],
    targets: [
        // Who may open Listy: reads invites and the update notice, and checks their signatures. It can't make any.
        .target(
            name: "ListyAccess",
            path: "Sources/ListyAccess"
        ),
        .executableTarget(
            name: "Listy",
            dependencies: ["ListyAccess"],
            path: "Sources/Listy"
        ),
        // Run with `swift test`: checks Quick add, repeats and report windows.
        .testTarget(
            name: "ListyTests",
            dependencies: ["Listy", "ListyAccess"],
            path: "Tests/ListyTests"
        )
    ]
)
