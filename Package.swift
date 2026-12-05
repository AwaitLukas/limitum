// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Limitum",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "LimitumCore"),
        .executableTarget(name: "Limitum", dependencies: ["LimitumCore"]),
        .testTarget(name: "LimitumCoreTests", dependencies: ["LimitumCore"]),
        .testTarget(name: "LimitumTests", dependencies: ["Limitum", "LimitumCore"])
    ]
)
