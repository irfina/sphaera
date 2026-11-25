// swift-tools-version: 6.0
// Pure core: Foundation and simd only (ARCHITECTURE.md §2). Add no dependencies here.

import PackageDescription

let package = Package(
    name: "ViewerCore",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "ViewerCore", targets: ["ViewerCore"]),
    ],
    targets: [
        .target(name: "ViewerCore"),
        .testTarget(name: "ViewerCoreTests", dependencies: ["ViewerCore"]),
    ]
)
