// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "TrueSightWallets",
    platforms: [.macOS(.v14)],
    products: [.library(name: "TrueSightWallets", targets: ["TrueSightWallets"])],
    dependencies: [.package(path: "../TrueSightCore")],
    targets: [
        .target(name: "TrueSightWallets", dependencies: [.product(name: "TrueSightCore", package: "TrueSightCore")]),
        .testTarget(name: "TrueSightWalletsTests", dependencies: ["TrueSightWallets"]),
    ]
)
