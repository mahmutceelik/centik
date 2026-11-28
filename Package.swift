// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Centik",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "Centik", path: "Sources/Centik")
    ]
)
