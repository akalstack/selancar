// swift-tools-version: 6.0
// The AI core for Swift. Run ../scripts/build-apple.sh first: it makes the framework and the Swift file.

import PackageDescription

let package = Package(
    name: "SelancarAI",
    platforms: [.macOS(.v14)],
    products: [.library(name: "SelancarAI", targets: ["SelancarAI"])],
    targets: [
        .binaryTarget(name: "SelancarAIFFI", path: "SelancarAIFFI.xcframework"),
        .target(
            name: "SelancarAI",
            dependencies: ["SelancarAIFFI"],
            linkerSettings: [
                .linkedFramework("Security"),
                .linkedFramework("CoreFoundation"),
                .linkedFramework("SystemConfiguration"),
            ]
        ),
    ]
)
