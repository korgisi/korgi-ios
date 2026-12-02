// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "KorgiCore",
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
    ],
    products: [
        .library(
            name: "KorgiCore",
            targets: ["KorgiCore"]
        ),
    ],
    targets: [
        .target(
            name: "KorgiCore",
            swiftSettings: [
                .enableUpcomingFeature("ExistentialAny"),
            ]
        ),
        .testTarget(
            name: "KorgiCoreTests",
            dependencies: ["KorgiCore"],
            resources: [
                .copy("Fixtures"),
            ]
        ),
    ]
)
