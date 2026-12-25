import Foundation
import SelancarCore

/// Where Selancar keeps its files.
enum AppFolders {
    /// Tests and measurements have one of their own, and it is gone when they end.
    private static let scratch = FileManager.default.temporaryDirectory.appending(
        path: "selancar-scratch-\(ProcessInfo.processInfo.processIdentifier)", directoryHint: .isDirectory)

    /// Only `main.swift` says so. Everything else that has this code in it, such as a test, never gets near what the person
    /// has, no matter what it does first.
    static var isTheApp = false
    /// Not the bare program, as it lies in the folder where it was built. That one has no signature that opens anything.
    static let isAnApp = Bundle.main.bundleURL.pathExtension == "app"

    /// Not the browser somebody uses every day. Nothing real is read or written then.
    static var isApart: Bool { usesScratch || LaunchOptions.dataFolder != nil || isTestBuild }
    static var usesScratch: Bool { !isTheApp || LaunchOptions.usesScratch }

    /// A test build with a name of its own, as scripts/try-update.sh makes, never sees the person's data.
    static let isTestBuild =
        Bundle.main.bundleIdentifier.map { $0 != "com.akalstack.selancar" && $0.hasPrefix("com.akalstack.") } ?? false
    private static let name = isTestBuild ? Bundle.main.bundleIdentifier! : "Selancar"

    static var root: URL {
        if let folder = LaunchOptions.dataFolder { return folder }
        return usesScratch ? scratch : .applicationSupportDirectory.appending(path: name, directoryHint: .isDirectory)
    }

    static func profile(_ id: Profile.ID) -> URL {
        root.appending(path: "Profiles", directoryHint: .isDirectory).appending(
            path: id.value.uuidString, directoryHint: .isDirectory)
    }

    /// The folder "Library", where other browsers keep their data. Only looked at when the person imports. Tests never see the real one.
    static var otherBrowsers: URL {
        if let folder = LaunchOptions.browsersFolder { return folder }
        return isApart
            ? scratch.appending(path: "Browsers", directoryHint: .isDirectory) : .libraryDirectory
    }

    static var downloads: URL {
        if usesScratch || LaunchOptions.dataFolder != nil {
            let folder = root.appending(path: "Downloads", directoryHint: .isDirectory)
            // Chromium asks where a file should go when its folder is missing. The real one always exists.
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            return folder
        }
        return .downloadsDirectory
    }

    /// The next test begins like a first start. The choices stay: macOS keeps them in mind and has to empty them itself.
    static func forgetWindows() {
        for name in ["profiles.json", "session.json", "chrome.json"] {
            try? FileManager.default.removeItem(at: scratch.appending(path: name))
        }
    }

    static func removeScratch() { try? FileManager.default.removeItem(at: scratch) }
}
