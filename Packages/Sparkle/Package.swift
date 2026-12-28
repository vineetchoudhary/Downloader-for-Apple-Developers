// swift-tools-version: 6.2
import PackageDescription

// Sparkle, which finds and installs new versions of the app. Xcode refuses the download if the checksum
// is different. It is the one that GitHub shows for this file.
let package = Package(
    name: "Sparkle",
    products: [
        .library(name: "Sparkle", targets: ["Sparkle"])
    ],
    targets: [
        .binaryTarget(
            name: "Sparkle",
            url: "https://github.com/sparkle-project/Sparkle/releases/download/2.11.1/Sparkle-for-Swift-Package-Manager.zip",
            checksum: "a2117a9371eae8058cee212525e16c0613b553ab068e66e70642e3b0a3ef9628"
        )
    ]
)
