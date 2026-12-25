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
    products: [.executable(name: "Selancar", targets: ["SelancarMain"])],
    // The AI core in Rust. scripts/core.sh builds it, and every make command runs that first.
    dependencies: [.package(path: "core/SelancarAI")],
    targets: [
        // The language of the app. Every other part speaks through it.
        .target(name: "SelancarLanguage"),
        // Tabs, addresses, commands and layout maths. No AppKit, no SwiftUI.
        .target(name: "SelancarCore", dependencies: ["SelancarLanguage"]),
        // What the shell needs from a web engine. No engine types.
        .target(name: "SelancarEngine", dependencies: ["SelancarLanguage"], swiftSettings: mainActorByDefault),
        // For working on the interface without a Chromium build. The only target allowed to import WebKit.
        .target(name: "SelancarWebKit", dependencies: ["SelancarEngine"], swiftSettings: mainActorByDefault),
        // What the shell needs from an AI, and the pretend one that stands in until Stage 2.
        .target(name: "SelancarAssistant", dependencies: ["SelancarCore"], swiftSettings: mainActorByDefault),
        // The contract with our Chromium build: one C header, no Chromium needed to compile.
        .systemLibrary(name: "CSelancarBridge", path: "chromium/selancar/public"),
        // Our Chromium behind the same protocols. Loads the engine from the app when it is there.
        .target(
            name: "SelancarChromium", dependencies: ["SelancarEngine", "CSelancarBridge"], swiftSettings: mainActorByDefault),
        // The whole app. A library, so that the tests use what was compiled for the app.
        .target(
            name: "Selancar",
            dependencies: [
                "SelancarCore", "SelancarEngine", "SelancarWebKit", "SelancarChromium", "SelancarAssistant",
                .product(name: "SelancarAI", package: "SelancarAI"),
                "Sparkle",
            ],
            swiftSettings: mainActorByDefault
        ),
        // The program: one line that starts it.
        .executableTarget(
            name: "SelancarMain",
            dependencies: ["Selancar"],
            swiftSettings: mainActorByDefault,
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
        ),
        // Automatic updates, under the MIT license. This is the file of its official release, held to its checksum.
        // scripts/build.sh puts the framework into the app.
        .binaryTarget(
            name: "Sparkle",
            url: "https://github.com/sparkle-project/Sparkle/releases/download/2.11.0/Sparkle-for-Swift-Package-Manager.zip",
            checksum: "f5328479d1cc4474e22ee872b4bba05f1db736490aedf9edfa50cf07f98a6c15"),
        // Development tool: records a window and the time of every frame. Not part of the app.
        .executableTarget(name: "FrameMeter", path: "Tools/FrameMeter"),
        .testTarget(name: "SelancarCoreTests", dependencies: ["SelancarCore", "SelancarLanguage"]),
        // Arithmetic over pictures for the tests of the window, optimized in every build.
        .target(
            name: "PictureMaths", path: "Tests/PictureMaths",
            swiftSettings: [.unsafeFlags(["-O"], .when(configuration: .debug))]),
        // Opens the real window with a fake engine and goes through the interface.
        .testTarget(
            name: "SelancarTests",
            dependencies: [
                "Selancar", "SelancarCore", "SelancarEngine", "SelancarAssistant", "SelancarWebKit", "PictureMaths",
            ],
            swiftSettings: mainActorByDefault),
    ]
)
