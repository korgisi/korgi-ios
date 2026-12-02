// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "KorgiPersistence",
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
    ],
    products: [
        .library(
            name: "KorgiPersistence",
            targets: ["KorgiPersistence"]
        ),
    ],
    dependencies: [
        .package(path: "../KorgiCore"),
    ],
    targets: [
        .target(
            name: "KorgiPersistence",
            dependencies: [
                .product(name: "KorgiCore", package: "KorgiCore"),
            ],
            swiftSettings: [
                .enableUpcomingFeature("ExistentialAny"),
            ]
        ),
        .testTarget(
            name: "KorgiPersistenceTests",
            dependencies: [
                "KorgiPersistence",
                .product(name: "KorgiCore", package: "KorgiCore"),
            ]
        ),
    ]
)
