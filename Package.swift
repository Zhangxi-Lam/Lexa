// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Lexa",
    defaultLocalization: "en",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "LexaCore", targets: ["LexaCore"]),
        .executable(name: "Lexa", targets: ["LexaApp"])
    ],
    targets: [
        .target(
            name: "LexaCore",
            resources: [
                .process("Resources")
            ]
        ),
        .executableTarget(
            name: "LexaApp",
            dependencies: ["LexaCore"]
        ),
        .testTarget(
            name: "LexaCoreTests",
            dependencies: ["LexaCore"]
        )
    ]
)
