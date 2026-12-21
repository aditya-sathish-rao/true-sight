// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "TrueSightStateStore",
    platforms: [.macOS(.v14)],
    products: [.library(name: "TrueSightStateStore", targets: ["TrueSightStateStore"])],
    dependencies: [.package(path: "../TrueSightCore")],
    targets: [
        .target(name: "TrueSightStateStore", dependencies: [.product(name: "TrueSightCore", package: "TrueSightCore")]),
        .testTarget(
            name: "TrueSightStateStoreTests",
            dependencies: ["TrueSightStateStore", .product(name: "TrueSightCore", package: "TrueSightCore")]
        ),
    ]
)
