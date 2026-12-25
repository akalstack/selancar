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
    /// The name on its key in the Keychain, before "Safe Storage". Firefox has none.
    var keyName: String?

    public static let chrome = OtherBrowser(
        id: "com.google.Chrome", name: "Chrome", folder: support + "Google/Chrome", keyName: "Chrome")
    public static let safari = OtherBrowser(
        id: "com.apple.Safari", name: "Safari", folder: "Safari", format: .safari, hasProfiles: false)

    public static let all = [
        chrome, safari,
        OtherBrowser(id: "org.mozilla.firefox", name: "Firefox", folder: support + "Firefox", format: .firefox),
        OtherBrowser(
            id: "company.thebrowser.Browser", name: "Arc", folder: support + "Arc/User Data", format: .arc, keyName: "Arc"),
        OtherBrowser(id: "company.thebrowser.dia", name: "Dia", folder: support + "Dia/User Data", keyName: "Dia"),
        OtherBrowser(id: "com.microsoft.edgemac", name: "Edge", folder: support + "Microsoft Edge", keyName: "Microsoft Edge"),
        OtherBrowser(id: "com.brave.Browser", name: "Brave", folder: support + "BraveSoftware/Brave-Browser", keyName: "Brave"),
        OtherBrowser(id: "com.vivaldi.Vivaldi", name: "Vivaldi", folder: support + "Vivaldi", keyName: "Vivaldi"),
        OtherBrowser(
            id: "com.operasoftware.Opera", name: "Opera", folder: support + "com.operasoftware.Opera", hasProfiles: false,
            keyName: "Opera"),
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

    /// macOS keeps the folders of other browsers closed until the person allows one. Without looking at why, such a folder
    /// would seem empty.
    public enum Access: Sendable { case open, refused, missing }

    /// The folder to ask for. Nothing outside of it is read.
    /// - Parameter kind: Safari keeps its open tabs in another place than the rest.
    public func door(in library: URL, for kind: ImportKind? = nil) -> URL {
        switch format {
        case .safari where kind == .tabs: SafariReader.tabs(in: library).deletingLastPathComponent()
        // Its sidebar lies beside the folder with the profiles.
        case .arc: root(in: library).deletingLastPathComponent()
        default: root(in: library)
        }
    }

    /// Opens the folder without reading what is in it.
    public func access(in library: URL, for kind: ImportKind? = nil) -> Access {
        let door = door(in: library, for: kind)
        // Older versions of macOS open Safari's folder and refuse the files.
        let file = format == .safari && kind != .tabs ? door.appending(path: "Bookmarks.plist") : nil
        for place in [door, file].compactMap(\.self) {
            let opened = Darwin.open(place.path, O_RDONLY)
            if opened >= 0 {
                close(opened)
            } else if [EPERM, EACCES].contains(errno) {
                return .refused
            } else if place == door {
                return .missing
            }
        }
        return .open
    }

    /// Whether the person chose the right folder, and not one with the same name.
    public static func isSame(_ chosen: URL, _ door: URL) -> Bool {
        chosen.resolvingSymlinksInPath().standardizedFileURL.path == door.resolvingSymlinksInPath().standardizedFileURL.path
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

// MARK: - Passwords and sign-ins

extension OtherBrowser {
    /// Where the Keychain has what its passwords and cookies are locked with. Nil when nothing there is needed.
    public var keyService: String? { keyName.map { "\($0) Safe Storage" } }
    /// Safari gives neither to other apps.
    public var bringsSecrets: Bool { format != .safari }

    /// Slow. Never call it on the main thread.
    /// - Parameters:
    ///   - key: Nil for Firefox and Zen.
    ///   - primary: The primary password of Firefox or Zen. Empty when there is none.
    /// - Returns: Also how many could not be opened.
    public func passwords(
        of profile: Profile, key: ChromiumKey?, primary: String = "", in library: URL
    ) throws -> (logins: [FoundLogin], failed: Int) {
        let folder = folder(of: profile, in: library)
        switch format {
        case .firefox: return try FirefoxPasswords.read(folder, primary: primary)
        case .safari: return ([], 0)
        case .chromium, .arc: return try key.map { try ChromePasswords(key: $0).read(folder) } ?? ([], 0)
        }
    }

    /// Slow. Never call it on the main thread.
    public func signIns(of profile: Profile, key: ChromiumKey?, in library: URL) throws -> FoundSignIns {
        let folder = folder(of: profile, in: library)
        switch format {
        case .firefox: return try FirefoxSignIns(folder: folder).read()
        case .safari: return FoundSignIns()
        case .chromium, .arc: return try key.map { try ChromiumSignIns(folder: folder, key: $0).read() } ?? FoundSignIns()
        }
    }
}

extension ImportedData {
    /// The pages that need a picture: not every one of thousands of bookmarks.
    var pagesInView: [URL] { tabs.map(\.url) + bookmarks.flatMap(\.pages).prefix(600).compactMap(\.url) }
}
