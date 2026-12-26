// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "FastPad",
    platforms: [
        .macOS(.v13)
    ],
    targets: [
        .executableTarget(
            name: "FastPad",
            path: "Sources/FastPad"
        )
    ]
)
