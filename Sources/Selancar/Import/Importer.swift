import AppKit
import SelancarCore
import SwiftUI

/// Brings bookmarks, history and open tabs from another browser, or from a file it saved. Nothing leaves this Mac.
@Observable
final class Importer {
    enum State: Equatable {
        case ready, working
        /// In words, such as "12 bookmarks and 3 open tabs".
        case done(String)
        case problem(String)
    }

    let space: Space
    let store: BrowserStore
    private(set) var state = State.ready
    /// Names of what came, for the small picture of setup.
    private(set) var names: [String] = []
    /// The file it came from, when it also holds passwords. The person can throw it away.
    private(set) var leftover: URL?

    init(space: Space, store: BrowserStore) {
        self.space = space
        self.store = store
    }

    func reset() { if state != .working { state = .ready } }

    func run(_ browser: OtherBrowser, _ profile: OtherBrowser.Profile, _ kinds: Set<ImportKind>) async {
        guard state != .working else { return }
        state = .working
        let (data, _) = await Self.read(browser, profile, kinds, after: ImportCursor())
        await take(data)
    }

    func run(_ file: URL) async {
        guard state != .working else { return }
        state = .working
        switch await Self.read(file) {
        case .success(let data):
            await take(data)
            if await Self.holdsPasswords(file) { leftover = file }
        case .failure(.passwords):
            state = .problem(say("This file holds passwords. Settings > Passwords can import it."))
        case .failure(.notKnown):
            state = .problem(say("There are no bookmarks or history in this file."))
        }
    }

    /// To the Trash, so a mistake can be taken back.
    func throwAway() {
        guard let file = leftover else { return }
        NSWorkspace.shared.recycle([file]) { _, error in
            Task { @MainActor in if error == nil { self.leftover = nil } }
        }
    }

    private func take(_ data: ImportedData) async {
        guard !data.isEmpty else {
            return state = .problem(data.problems.first ?? say("Nothing was found there."))
        }
        let result = await space.take(data)
        let tabs = data.tabs.isEmpty ? 0 : store.add(data)
        let apps = data.tabs.filter(\.isApp).map(\.title)
        names = Array(
            (!apps.isEmpty ? apps : data.tabs.map(\.title) + data.bookmarks.flatMap(\.pages).map(\.displayTitle)).filter {
                !$0.isEmpty
            }.prefix(4))
        let text = ImportedData.summary(bookmarks: result.bookmarks, history: result.history, tabs: tabs)
        let what = result.bookmarks + result.history + tabs == 0 ? say("You already had everything") : text
        // Arc and Zen have other words for the same things.
        let words =
            apps.isEmpty
            ? [] : [data.groups.isEmpty ? say("Favorites are Apps here") : say("Favorites are Apps here, and spaces are groups")]
        // What could not be read is said too, or the person looks for it later.
        state = .done(([what] + (tabs == 0 ? [] : words) + data.problems.map { String($0.dropLast()) }).joined(separator: ". "))
    }

    @concurrent static func profiles(of browser: OtherBrowser) async -> [OtherBrowser.Profile] {
        await browser.profiles(in: AppFolders.otherBrowsers)
    }

    @concurrent static func isLocked(_ browser: OtherBrowser) async -> Bool {
        await browser.isLocked(in: AppFolders.otherBrowsers)
    }

    @concurrent static func read(
        _ browser: OtherBrowser, _ profile: OtherBrowser.Profile, _ kinds: Set<ImportKind>, after cursor: ImportCursor
    ) async -> (ImportedData, ImportCursor) {
        var cursor = cursor
        let data = await browser.read(profile, kinds, after: &cursor, in: AppFolders.otherBrowsers)
        return (data, cursor)
    }

    @concurrent private static func holdsPasswords(_ file: URL) async -> Bool { ExportedFiles.holdsPasswords(file) }

    @concurrent private static func read(_ file: URL) async -> Result<ImportedData, ExportedFiles.Problem> {
        do { return .success(try ExportedFiles.read(file)) } catch {
            return .failure(error as? ExportedFiles.Problem ?? .notKnown)
        }
    }
}

extension Space {
    /// Only what is new counts.
    func take(_ data: ImportedData) async -> (bookmarks: Int, history: Int) {
        let before = library.bookmarks.pages.count
        if !data.bookmarks.isEmpty { library.shelf.change { _ = $0.merge(data.bookmarks) } }
        let history = data.history.isEmpty ? 0 : await library.add(data.history)
        await icons.add(data.icons)
        return (library.bookmarks.pages.count - before, history)
    }
}

/// A browser to import from. macOS says which ones are installed.
struct InstalledBrowser: Identifiable, Equatable {
    let source: OtherBrowser
    let name: String
    let icon: NSImage
    var id: String { source.id }

    /// How to get a file out of it, for when its data cannot be read.
    var guide: String {
        switch id {
        case "com.apple.Safari":
            say(
                "macOS keeps Safari's files closed to other apps. In Safari, choose File > Export Browsing Data to File. Then choose that file here. Its passwords are not opened."
            )
        case "org.mozilla.firefox", "app.zen-browser.zen":
            say(
                "Nothing was found. In \(name), open Manage Bookmarks, then Import and Backup, then Export Bookmarks to HTML. Then choose that file here."
            )
        default: say("Nothing was found. Export your bookmarks there as an HTML file. Then choose that file here.")
        }
    }

    /// The default browser comes first.
    static func all() -> [InstalledBrowser] {
        let workspace = NSWorkspace.shared
        if LaunchOptions.browsersFolder != nil {
            return OtherBrowser.all.filter { !$0.profiles(in: AppFolders.otherBrowsers).isEmpty }.map { browser in
                let app = workspace.urlForApplication(withBundleIdentifier: browser.id)
                let icon = app.map { workspace.icon(forFile: $0.path) } ?? NSImage(named: NSImage.networkName) ?? NSImage()
                return InstalledBrowser(source: browser, name: browser.name, icon: icon)
            }
        }
        let usual = workspace.urlForApplication(toOpen: URL(string: "https://example.com")!)
        let found = OtherBrowser.all.compactMap { browser in
            workspace.urlForApplication(withBundleIdentifier: browser.id).map { (browser, $0) }
        }
        return (found.filter { $0.1 == usual } + found.filter { $0.1 != usual }).map { browser, url in
            let name = FileManager.default.displayName(atPath: url.path)
            return InstalledBrowser(
                source: browser, name: name.hasSuffix(".app") ? String(name.dropLast(4)) : name,
                icon: workspace.icon(forFile: url.path))
        }
    }
}
