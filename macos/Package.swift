// swift-tools-version: 5.10

import PackageDescription

let package = Package(
    name: "MoleUI",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "MoleUI", targets: ["MoleUI"])
    ],
    targets: [
        .executableTarget(
            name: "MoleUI",
            path: "Sources/MoleUI"
        ),
        .testTarget(
            name: "MoleUITests",
            dependencies: ["MoleUI"],
            path: "Tests/MoleUITests"
        )
    ]
)
