// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "MNSyncEngine",
    platforms: [
        .iOS(.v16),
        .macOS(.v13)
    ],
    products: [
        .library(
            name: "MNSyncEngine",
            targets: ["MNSyncEngine"]
        )
    ],
    targets: [
        .target(
            name: "MNSyncEngine",
            path: "Sources/MNSyncEngine"
        ),
        .testTarget(
            name: "MNSyncEngineTests",
            dependencies: ["MNSyncEngine"],
            path: "Tests/MNSyncEngineTests"
        )
    ]
)
