// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "TrueSightIngestProxy",
    platforms: [.macOS(.v14)],
    products: [.library(name: "TrueSightIngestProxy", targets: ["TrueSightIngestProxy"])],
    dependencies: [.package(path: "../TrueSightCore")],
    targets: [
        .target(
            name: "TrueSightIngestProxy", dependencies: [.product(name: "TrueSightCore", package: "TrueSightCore")]),
        .testTarget(
            name: "TrueSightIngestProxyTests",
            dependencies: ["TrueSightIngestProxy", .product(name: "TrueSightCore", package: "TrueSightCore")]
        ),
    ]
)
