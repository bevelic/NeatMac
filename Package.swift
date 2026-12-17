// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "NeatMac",
    defaultLocalization: "zh-Hans",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "NeatMacCore",
            targets: ["NeatMacCore"]
        ),
        .executable(
            name: "NeatMac",
            targets: ["NeatMac"]
        )
    ],
    targets: [
        .target(
            name: "NeatMacCore",
            path: "Sources/NeatMacCore"
        ),
        .executableTarget(
            name: "NeatMac",
            dependencies: ["NeatMacCore"],
            path: "Sources/NeatMac"
        ),
        .testTarget(
            name: "NeatMacCoreTests",
            dependencies: ["NeatMacCore"],
            path: "Tests/NeatMacCoreTests"
        )
    ]
)
