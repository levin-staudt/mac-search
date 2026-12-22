// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "mac-search",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "mac-search", dependencies: ["LauncherCore"]),
        .target(name: "LauncherCore"),
        .testTarget(name: "LauncherCoreTests", dependencies: ["LauncherCore"]),
        .testTarget(name: "ServiceTests", dependencies: ["mac-search"])
    ]
)
