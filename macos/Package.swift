// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "tCosmos",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(
            name: "tCosmos",
            targets: ["tCosmos"]
        )
    ],
    dependencies: [],
    targets: [
        .target(
            name: "CPtyBridge",
            dependencies: [],
            path: "Sources/CPtyBridge",
            publicHeadersPath: "include"
        ),
        .executableTarget(
            name: "tCosmos",
            dependencies: ["CPtyBridge"],
            path: "Sources/tCosmos"
        ),
        .testTarget(
            name: "tCosmosTests",
            dependencies: ["tCosmos"],
            path: "Tests/tCosmosTests"
        )
    ]
)
