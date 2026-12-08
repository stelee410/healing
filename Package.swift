// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Healing",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "Healing", path: "Sources/Healing")
    ]
)
