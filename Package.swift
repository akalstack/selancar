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
    targets: [
        // Tabs, addresses, commands and layout maths. No AppKit, no SwiftUI.
        .target(name: "SelancarCore"),
        // What the shell needs from a web engine. No engine types.
        .target(name: "SelancarEngine", swiftSettings: mainActorByDefault),
        // The temporary engine. The only target allowed to import WebKit.
        .target(name: "SelancarWebKit", dependencies: ["SelancarEngine"], swiftSettings: mainActorByDefault),
        .executableTarget(
            name: "Selancar",
            dependencies: ["SelancarCore", "SelancarEngine", "SelancarWebKit"],
            swiftSettings: mainActorByDefault
        ),
        // Development tool: records a window and the time of every frame. Not part of the app.
        .executableTarget(name: "FrameMeter", path: "Tools/FrameMeter"),
        .testTarget(name: "SelancarCoreTests", dependencies: ["SelancarCore"]),
    ]
)
