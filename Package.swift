// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "PageFineCover",
    platforms: [
        .iOS(.v15),
        .macOS(.v13)
    ],
    products: [
        .library(
            name: "CoverCore",
            targets: ["CoverCore"]
        )
    ],
    targets: [
        .target(
            name: "CoverCore",
            path: "Sources/CoverCore"
        ),
        .testTarget(
            name: "CoverCoreTests",
            dependencies: ["CoverCore"],
            path: "Tests/CoverCoreTests"
        )
    ]
)
