// swift-tools-version:5.9
import PackageDescription

// Listy Admin, for the person who makes Listy. It's a package of its own, so nothing here is ever built into Listy.
// It shares one thing with Listy: ListyAccess, which reads invites and checks their signature.
let package = Package(
    name: "ListyAdmin",
    platforms: [.macOS(.v14)],
    dependencies: [
        .package(name: "Listy", path: "..")
    ],
    targets: [
        // Makes and signs invites and the update notice. Only useful with the private key.
        .target(
            name: "ListySigning",
            dependencies: [.product(name: "ListyAccess", package: "Listy")]
        ),
        .executableTarget(
            name: "ListyAdmin",
            dependencies: ["ListySigning", .product(name: "ListyAccess", package: "Listy")]
        ),
        .testTarget(
            name: "ListySigningTests",
            dependencies: ["ListySigning", .product(name: "ListyAccess", package: "Listy")]
        )
    ]
)
