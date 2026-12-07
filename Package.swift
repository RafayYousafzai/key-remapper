// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "KeyRemapper",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "KeyRemapperCore",
            targets: ["KeyRemapperCore"]
        ),
        .executable(
            name: "KeyRemapperApp",
            targets: ["KeyRemapperApp"]
        )
    ],
    targets: [
        .target(
            name: "KeyRemapperCore",
            path: "Sources/KeyRemapperCore"
        ),
        .executableTarget(
            name: "KeyRemapperApp",
            dependencies: ["KeyRemapperCore"],
            path: "Sources/KeyRemapperApp"
        ),
        .testTarget(
            name: "KeyRemapperTests",
            dependencies: ["KeyRemapperCore"],
            path: "Tests/KeyRemapperTests"
        )
    ]
)
