// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "FinSvn",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .library(name: "FinSvnCore", targets: ["FinSvnCore"]),
        .executable(name: "FinSvn", targets: ["FinSvnApp"])
    ],
    targets: [
        .target(
            name: "FinSvnCore",
            path: "Sources/FinSvnCore"
        ),
        .executableTarget(
            name: "FinSvnApp",
            dependencies: ["FinSvnCore"],
            path: "Sources/FinSvnApp"
        ),
        .testTarget(
            name: "FinSvnCoreTests",
            dependencies: ["FinSvnCore"],
            path: "Tests/FinSvnCoreTests"
        )
    ]
)
