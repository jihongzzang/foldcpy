// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Foldcpy",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "Foldcpy",
            path: "Sources/Foldcpy"
        )
    ]
)
