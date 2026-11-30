// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MDReader",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "MDReader", targets: ["MDReader"]),
        .executable(name: "md-snapshot", targets: ["md-snapshot"]),
        .library(name: "MDReaderCore", targets: ["MDReaderCore"]),
    ],
    dependencies: [],
    targets: [
        .target(name: "MDReaderCore"),
        .executableTarget(name: "MDReader", dependencies: ["MDReaderCore"]),
        .executableTarget(name: "md-snapshot", dependencies: ["MDReaderCore"]),
        .testTarget(name: "MDReaderCoreTests", dependencies: ["MDReaderCore"]),
    ]
)
