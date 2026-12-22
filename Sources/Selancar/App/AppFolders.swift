import Foundation
import SelancarCore

/// Where Selancar keeps its files.
enum AppFolders {
    /// Tests and measurements have one of their own, and it is gone when they end.
    private static let scratch = FileManager.default.temporaryDirectory.appending(
        path: "selancar-scratch-\(ProcessInfo.processInfo.processIdentifier)", directoryHint: .isDirectory)

    static var usesScratch = LaunchOptions.usesScratch

    static var root: URL {
        if let folder = LaunchOptions.dataFolder { return folder }
        return usesScratch ? scratch : .applicationSupportDirectory.appending(path: "Selancar", directoryHint: .isDirectory)
    }

    static func profile(_ id: Profile.ID) -> URL {
        root.appending(path: "Profiles", directoryHint: .isDirectory).appending(
            path: id.value.uuidString, directoryHint: .isDirectory)
    }

    /// The folder "Library", where other browsers keep their data. Only looked at when the person imports. Tests never see the real one.
    static var otherBrowsers: URL {
        if let folder = LaunchOptions.browsersFolder { return folder }
        return usesScratch || LaunchOptions.dataFolder != nil
            ? scratch.appending(path: "Browsers", directoryHint: .isDirectory) : .libraryDirectory
    }

    static var downloads: URL {
        if usesScratch || LaunchOptions.dataFolder != nil {
            return root.appending(path: "Downloads", directoryHint: .isDirectory)
        }
        return .downloadsDirectory
    }

    static func removeScratch() { try? FileManager.default.removeItem(at: scratch) }
}
