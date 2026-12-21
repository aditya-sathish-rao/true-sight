// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "TrueSightUI",
    platforms: [.macOS(.v14)],
    products: [.library(name: "TrueSightUI", targets: ["TrueSightUI"])],
    dependencies: [.package(path: "../TrueSightCore")],
    targets: [
        .target(name: "TrueSightUI", dependencies: [.product(name: "TrueSightCore", package: "TrueSightCore")]),
        .testTarget(name: "TrueSightUITests", dependencies: ["TrueSightUI"]),
    ]
)
