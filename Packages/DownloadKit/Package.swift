// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "DownloadKit",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "DownloadKit", targets: ["Engine", "Sites", "Downloads"])
    ],
    targets: [
        .target(name: "Engine"),
        .target(name: "Sites"),
        .target(name: "Downloads", dependencies: ["Engine", "Sites"]),
        .target(name: "TestServer", path: "Tests/TestServer"),
        .testTarget(
            name: "DownloadKitTests",
            dependencies: ["Engine", "Sites", "Downloads", "TestServer"]
        ),
    ]
)
