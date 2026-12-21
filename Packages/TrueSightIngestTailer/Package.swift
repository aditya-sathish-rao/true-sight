// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "TrueSightIngestTailer",
    platforms: [.macOS(.v14)],
    products: [.library(name: "TrueSightIngestTailer", targets: ["TrueSightIngestTailer"])],
    dependencies: [.package(path: "../TrueSightCore")],
    targets: [
        .target(
            name: "TrueSightIngestTailer", dependencies: [.product(name: "TrueSightCore", package: "TrueSightCore")]),
        .testTarget(
            name: "TrueSightIngestTailerTests",
            dependencies: [
                "TrueSightIngestTailer",
                .product(name: "TrueSightCore", package: "TrueSightCore"),
            ]
        ),
    ]
)
