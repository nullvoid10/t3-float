// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "T3Float",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "FloatCore"),
        .executableTarget(name: "T3Float", dependencies: ["FloatCore"]),
        .testTarget(name: "FloatCoreTests", dependencies: ["FloatCore"]),
    ]
)
