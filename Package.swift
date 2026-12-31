// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "QuickSnip",
    defaultLocalization: "zh-Hans",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "QuickSnip"),
        .testTarget(name: "QuickSnipTests", dependencies: ["QuickSnip"])
    ]
)
