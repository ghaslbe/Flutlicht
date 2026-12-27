// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Flutlicht",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "MatchCore"),
        .executableTarget(name: "Flutlicht", dependencies: ["MatchCore"]),
        .executableTarget(name: "SimCheck", dependencies: ["MatchCore"]),
    ]
)
