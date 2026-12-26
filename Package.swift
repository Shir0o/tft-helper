// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "tft-helper",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "TFTHelperCore", targets: ["TFTHelperCore"]),
        .executable(name: "TFTHelperApp", targets: ["TFTHelperApp"])
    ],
    targets: [
        .target(
            name: "TFTHelperCore",
            path: "Sources/TFTHelperCore",
            resources: [
                .process("Resources")
            ]
        ),
        .executableTarget(
            name: "TFTHelperApp",
            dependencies: ["TFTHelperCore"],
            path: "Sources/TFTHelperApp"
        ),
        .testTarget(
            name: "TFTHelperCoreTests",
            dependencies: ["TFTHelperCore"],
            path: "Tests/TFTHelperCoreTests"
        )
    ]
)
