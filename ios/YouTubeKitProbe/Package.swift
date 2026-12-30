// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "YouTubeKitProbe",
    platforms: [.macOS(.v13)],
    dependencies: [
        .package(url: "https://github.com/alexeichhorn/YouTubeKit.git", exact: "0.4.12"),
    ],
    targets: [
        .executableTarget(name: "YouTubeKitProbe", dependencies: ["YouTubeKit"]),
    ]
)
