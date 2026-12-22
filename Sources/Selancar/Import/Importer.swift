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

    init(space: Space, store: BrowserStore) {
        self.space = space
        self.store = store
    }

    func reset() { if state != .working { state = .ready } }

    func run(_ browser: ChromiumBrowser, _ profile: ChromiumBrowser.Profile, _ kinds: Set<ImportKind>) async {
        guard state != .working else { return }
        state = .working
        let folder = browser.folder(of: profile, in: AppFolders.otherBrowsers)
        let (data, _) = await Self.read(folder, kinds, after: ImportCursor())
        await take(data)
    }

    func run(_ file: URL) async {
        guard state != .working else { return }
        state = .working
        switch await Self.read(file) {
        case .success(let data): await take(data)
        case .failure(.passwords):
            state = .problem("This file holds passwords. They come later, with a safe place to keep them.")
        case .failure(.notKnown):
            state = .problem("There are no bookmarks or history in this file. A zip file has to be opened first.")
        }
    }

    private func take(_ data: ImportedData) async {
        guard !data.isEmpty else {
            return state = .problem(data.problems.first ?? "Nothing was found there.")
        }
        let result = await space.take(data)
        let tabs = data.tabs.isEmpty ? 0 : store.add(data)
        names = Array(
            (data.tabs.map(\.title) + data.bookmarks.flatMap(\.pages).map(\.displayTitle)).filter { !$0.isEmpty }.prefix(4))
        let text = ImportedData.summary(bookmarks: result.bookmarks, history: result.history, tabs: tabs)
        state = .done(result.bookmarks + result.history + tabs == 0 ? "You already had everything" : text)
    }

    @concurrent static func profiles(of browser: ChromiumBrowser) async -> [ChromiumBrowser.Profile] {
        await browser.profiles(in: AppFolders.otherBrowsers)
    }

    @concurrent static func read(_ folder: URL, _ kinds: Set<ImportKind>, after cursor: ImportCursor) async -> (
        ImportedData, ImportCursor
    ) {
        var cursor = cursor
        let data = ChromiumReader(folder: folder).read(kinds, after: &cursor)
        return (data, cursor)
    }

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
    let id: String
    let name: String
    let icon: NSImage
    /// Nil when it keeps its data in a way of its own. Then the person exports a file there.
    var chromium: ChromiumBrowser? { ChromiumBrowser.all.first { $0.id == id } }

    private static let known =
        ChromiumBrowser.all.map(\.id) + [
            "com.apple.Safari", "org.mozilla.firefox", "company.thebrowser.Browser", "company.thebrowser.dia",
            "app.zen-browser.zen",
        ]

    /// How to get a file out of it.
    var guide: String {
        switch id {
        case "com.apple.Safari": "In Safari, choose File, then Export Browsing Data to File. Then choose that file here."
        case "org.mozilla.firefox", "app.zen-browser.zen":
            "In \(name), open Manage Bookmarks, then Import and Backup, then Export Bookmarks to HTML. Then choose that file here."
        default: "Export your bookmarks there as an HTML file. Then choose that file here."
        }
    }

    /// The default browser comes first.
    static func all() -> [InstalledBrowser] {
        let workspace = NSWorkspace.shared
        if LaunchOptions.browsersFolder != nil {
            return ChromiumBrowser.all.filter { !$0.profiles(in: AppFolders.otherBrowsers).isEmpty }.map {
                InstalledBrowser(id: $0.id, name: $0.name, icon: NSImage(named: NSImage.networkName) ?? NSImage())
            } + [InstalledBrowser(id: "com.apple.Safari", name: "Safari", icon: NSImage(named: NSImage.networkName) ?? NSImage())]
        }
        let usual = workspace.urlForApplication(toOpen: URL(string: "https://example.com")!)
        let found = known.compactMap { id in workspace.urlForApplication(withBundleIdentifier: id).map { (id, $0) } }
        return (found.filter { $0.1 == usual } + found.filter { $0.1 != usual }).map { id, url in
            let name = FileManager.default.displayName(atPath: url.path)
            return InstalledBrowser(
                id: id, name: name.hasSuffix(".app") ? String(name.dropLast(4)) : name, icon: workspace.icon(forFile: url.path))
        }
    }
}
