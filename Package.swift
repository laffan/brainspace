// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Brainspace",
    platforms: [.macOS(.v13)],
    targets: [
        .target(name: "Storage"),
        .executableTarget(name: "Brainspace", dependencies: ["Storage"]),
        .testTarget(name: "StorageTests", dependencies: ["Storage"])
    ]
)
