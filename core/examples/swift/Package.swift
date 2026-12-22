// swift-tools-version: 6.0
// A small program that uses the AI core outside of the app. Run ../../scripts/build-apple.sh first.

import PackageDescription

let package = Package(
    name: "Example",
    platforms: [.macOS(.v14)],
    dependencies: [.package(path: "../../SelancarAI")],
    targets: [
        .executableTarget(name: "Example", dependencies: [.product(name: "SelancarAI", package: "SelancarAI")])
    ]
)
