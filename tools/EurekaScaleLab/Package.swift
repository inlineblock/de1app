// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "EurekaScaleLab",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "EurekaScaleLab", targets: ["EurekaScaleLab"])
    ],
    targets: [
        .executableTarget(
            name: "EurekaScaleLab",
            path: "Sources/EurekaScaleLab"
        ),
        .testTarget(
            name: "EurekaScaleLabTests",
            dependencies: ["EurekaScaleLab"],
            path: "Tests/EurekaScaleLabTests"
        )
    ]
)
