// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Listy",
    platforms: [.macOS(.v14)],
    targets: [
        // Who may open Listy (invites, the admin's pass, the update notice): shared by Listy and Listy Admin.
        .target(
            name: "ListyAccess",
            path: "Sources/ListyAccess"
        ),
        .executableTarget(
            name: "Listy",
            dependencies: ["ListyAccess"],
            path: "Sources/Listy"
        ),
        // Listy Admin: makes invites and signs the admin in. For the admin's own Mac only.
        .executableTarget(
            name: "ListyAdmin",
            dependencies: ["ListyAccess"],
            path: "Sources/ListyAdmin"
        ),
        // Run with `swift test`: checks Quick add, repeats and report windows.
        .testTarget(
            name: "ListyTests",
            dependencies: ["Listy", "ListyAccess"],
            path: "Tests/ListyTests"
        )
    ]
)
