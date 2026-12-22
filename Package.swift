// swift-tools-version: 6.2
import PackageDescription

let mainActorByDefault: [SwiftSetting] = [
    .defaultIsolation(MainActor.self),
    .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
    .enableUpcomingFeature("InferIsolatedConformances"),
]

let package = Package(
    name: "Selancar",
    platforms: [.macOS(.v14)],
    // The AI core in Rust. scripts/core.sh builds it, and every make command runs that first.
    dependencies: [.package(path: "core/SelancarAI")],
    targets: [
        // Tabs, addresses, commands and layout maths. No AppKit, no SwiftUI.
        .target(name: "SelancarCore"),
        // What the shell needs from a web engine. No engine types.
        .target(name: "SelancarEngine", swiftSettings: mainActorByDefault),
        // The temporary engine. The only target allowed to import WebKit.
        .target(name: "SelancarWebKit", dependencies: ["SelancarEngine"], swiftSettings: mainActorByDefault),
        // What the shell needs from an AI, and the pretend one that stands in until Stage 2.
        .target(name: "SelancarAssistant", dependencies: ["SelancarCore"], swiftSettings: mainActorByDefault),
        .executableTarget(
            name: "Selancar",
            dependencies: [
                "SelancarCore", "SelancarEngine", "SelancarWebKit", "SelancarAssistant",
                .product(name: "SelancarAI", package: "SelancarAI"),
            ],
            swiftSettings: mainActorByDefault
        ),
        // Development tool: records a window and the time of every frame. Not part of the app.
        .executableTarget(name: "FrameMeter", path: "Tools/FrameMeter"),
        .testTarget(name: "SelancarCoreTests", dependencies: ["SelancarCore"]),
        // Opens the real window with a fake engine and goes through the interface.
        .testTarget(
            name: "SelancarTests",
            dependencies: ["Selancar", "SelancarCore", "SelancarEngine", "SelancarAssistant", "SelancarWebKit"],
            swiftSettings: mainActorByDefault),
    ]
)
