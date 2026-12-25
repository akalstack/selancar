import Foundation

/// A browser whose data Selancar can read by itself.
public struct OtherBrowser: Equatable, Sendable, Identifiable {
    /// How it keeps its data. Many share one way.
    enum Format: Sendable { case chromium, arc, firefox, safari }

    public var id: String
    public var name: String
    /// Below the folder "Library".
    var folder: String
    var format = Format.chromium
    /// Opera keeps its one profile right there.
    var hasProfiles = true

    public static let chrome = OtherBrowser(id: "com.google.Chrome", name: "Chrome", folder: support + "Google/Chrome")
    public static let safari = OtherBrowser(
        id: "com.apple.Safari", name: "Safari", folder: "Safari", format: .safari, hasProfiles: false)

    public static let all = [
        chrome, safari,
        OtherBrowser(id: "org.mozilla.firefox", name: "Firefox", folder: support + "Firefox", format: .firefox),
        OtherBrowser(id: "company.thebrowser.Browser", name: "Arc", folder: support + "Arc/User Data", format: .arc),
        OtherBrowser(id: "company.thebrowser.dia", name: "Dia", folder: support + "Dia/User Data"),
        OtherBrowser(id: "com.microsoft.edgemac", name: "Edge", folder: support + "Microsoft Edge"),
        OtherBrowser(id: "com.brave.Browser", name: "Brave", folder: support + "BraveSoftware/Brave-Browser"),
        OtherBrowser(id: "com.vivaldi.Vivaldi", name: "Vivaldi", folder: support + "Vivaldi"),
        OtherBrowser(
            id: "com.operasoftware.Opera", name: "Opera", folder: support + "com.operasoftware.Opera", hasProfiles: false),
        OtherBrowser(id: "app.zen-browser.zen", name: "Zen", folder: support + "zen", format: .firefox),
    ]

    private static let support = "Application Support/"

    /// Someone's part of that browser.
    public struct Profile: Hashable, Sendable, Identifiable, Codable {
        /// The name of its folder.
        public var id: String
        public var name: String
    }

    func root(in library: URL) -> URL { library.appending(path: folder, directoryHint: .isDirectory) }

    public func folder(of profile: Profile, in library: URL) -> URL {
        profile.id.isEmpty ? root(in: library) : root(in: library).appending(path: profile.id, directoryHint: .isDirectory)
    }

    /// macOS lets no app look at Safari's files, until the person allows it in System Settings.
    /// - Parameter library: The folder "Library". Tests use one with made-up data.
    public func isLocked(in library: URL) -> Bool {
        guard format == .safari else { return false }
        let bookmarks = root(in: library).appending(path: "Bookmarks.plist").path
        guard let file = FileHandle(forReadingAtPath: bookmarks) else { return true }
        try? file.close()
        return false
    }

    /// The people of that browser, the one used last first. Only their names are read.
    public func profiles(in library: URL) -> [Profile] {
        let root = root(in: library)
        guard hasProfiles else {
            return FileManager.default.fileExists(atPath: root.path) ? [Profile(id: "", name: name)] : []
        }
        return format == .firefox ? FirefoxReader.profiles(in: root) : ChromiumReader.profiles(in: root)
    }

    /// Slow. Never call it on the main thread.
    /// - Parameter cursor: What was brought before. Moves on to the newest. Only Chrome and browsers like it use it.
    public func read(
        _ profile: Profile, _ kinds: Set<ImportKind>, after cursor: inout ImportCursor, in library: URL
    ) -> ImportedData {
        let folder = folder(of: profile, in: library)
        switch format {
        case .chromium: return ChromiumReader(folder: folder).read(kinds, after: &cursor)
        case .firefox: return FirefoxReader(folder: folder).read(kinds)
        case .safari: return SafariReader(library: library).read(kinds)
        case .arc:
            // Arc has its own sidebar in place of Chrome's bookmarks and tabs.
            var data = ChromiumReader(folder: folder).read(kinds.subtracting([.tabs]), after: &cursor)
            let sidebar = root(in: library).deletingLastPathComponent().appending(path: "StorableSidebar.json")
            guard !kinds.isDisjoint(with: [.bookmarks, .tabs]) else { return data }
            guard let content = try? Data(contentsOf: sidebar), let arc = ArcSidebar(content, profile: profile.id) else {
                data.problems.append(say("The sidebar of Arc could not be read."))
                return data
            }
            if kinds.contains(.bookmarks) { data.bookmarks += arc.bookmarks }
            if kinds.contains(.tabs) { (data.tabs, data.groups) = (arc.tabs, arc.groups) }
            data.icons.merge(ChromiumReader(folder: folder).icons(of: data)) { old, _ in old }
            return data
        }
    }
}

extension ImportedData {
    /// The pages that need a picture: not every one of thousands of bookmarks.
    var pagesInView: [URL] { tabs.map(\.url) + bookmarks.flatMap(\.pages).prefix(600).compactMap(\.url) }
}
