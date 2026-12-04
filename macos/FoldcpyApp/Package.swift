// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Foldcpy",
    platforms: [.macOS(.v13)],
    targets: [
        // Atomics for the frame file shared with the engine
        .target(
            name: "FoldcpyShim",
            path: "Sources/FoldcpyShim"
        ),
        .executableTarget(
            name: "Foldcpy",
            dependencies: ["FoldcpyShim"],
            path: "Sources/Foldcpy"
        )
    ]
)
