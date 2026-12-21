// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "TrueSightCore",
    platforms: [.macOS(.v14)],
    products: [.library(name: "TrueSightCore", targets: ["TrueSightCore"])],
    targets: [
        .target(name: "TrueSightCore", resources: [.process("Resources")]),
        .testTarget(name: "TrueSightCoreTests", dependencies: ["TrueSightCore"]),
    ]
)
