import SelancarCore
import SwiftUI

/// The bookmarks of a profile. A private window uses the ones of the profile it came from.
@Observable
final class BookmarkShelf {
    private(set) var bookmarks = Bookmarks()
    @ObservationIgnored let file: SavedFile<Bookmarks>
    /// What was done before the file was read, to do again on what it holds.
    @ObservationIgnored private var early: [(inout Bookmarks) -> Void] = []
    @ObservationIgnored private(set) var isLoaded = false

    init(file: URL?) {
        self.file = SavedFile(file)
        Task {
            var saved = await self.file.load() ?? Bookmarks()
            for change in early { change(&saved) }
            bookmarks = saved
            isLoaded = true
            if !early.isEmpty { self.file.save(saved) }
            early = []
        }
    }

    func change(_ body: @escaping (inout Bookmarks) -> Void) {
        body(&bookmarks)
        if isLoaded { file.save(bookmarks) } else { early.append(body) }
    }
}

/// History and bookmarks as the interface needs them. Reading and searching happens beside the main thread.
@Observable
final class Library {
    /// What the command bar found for the text that is typed.
    struct Matches: Sendable {
        var query = ""
        var pages: [RecentPage] = []
        var bookmarks: [Bookmarks.Found] = []
    }

    let shelf: BookmarkShelf
    /// Pages opened last, newest first. The command bar has them without waiting.
    private(set) var recent: [RecentPage] = []
    private(set) var frequentSites: [String] = []
    private(set) var matches = Matches()
    /// Goes up when history changed, so an open list reads it again.
    private(set) var version = 0
    @ObservationIgnored let history: History
    @ObservationIgnored private let keeps: Bool
    @ObservationIgnored private var search: Task<Void, Never>?
    /// In this run and only in memory, for private windows and tests.
    @ObservationIgnored private var visits: [String: Int] = [:]

    var bookmarks: Bookmarks { shelf.bookmarks }

    init(folder: URL?, bookmarks: BookmarkShelf?) {
        keeps = folder != nil
        history = History(file: folder?.appending(path: "history.sqlite"))
        shelf = bookmarks ?? BookmarkShelf(file: folder?.appending(path: "bookmarks.json"))
        if keeps { Task { await reload() } }
    }

    private func reload() async {
        let pages = await history.pages(limit: 200)
        let sites = await history.frequentSites()
        recent = pages.map { RecentPage(url: $0.url, title: $0.title, visits: $0.visits) }
        frequentSites = sites
        version += 1
    }

    // MARK: Visits

    /// - Parameter isNew: False when only the title of the page changed.
    func visit(_ url: URL, title: String, isNew: Bool) {
        guard History.remembers(url) else { return }
        let known = recent.firstIndex { $0.url == url }
        if !isNew, let known {
            guard recent[known].title != title else { return }
            recent[known].title = title
            if keeps { Task { await history.setTitle(title, of: url) } }
            return
        }
        let count = known.map { recent.remove(at: $0).visits } ?? 0
        recent.insert(RecentPage(url: url, title: title, visits: count + 1), at: 0)
        if recent.count > 200 { recent.removeLast() }
        if keeps {
            Task {
                await history.visit(url, title: title)
                version += 1
            }
        }
    }

    /// Counts a site once for every time someone comes to it, not for every page there.
    func arrive(at site: String) {
        visits[site, default: 0] += 1
        if visits[site] == 3, !frequentSites.contains(site) { frequentSites.append(site) }
    }

    // MARK: Deleting

    func delete(_ urls: [URL]) async {
        await history.delete(urls)
        await reload()
    }

    func deleteHistory(since start: Date?) async {
        await history.delete(since: start)
        if start == nil { visits = [:] }
        await reload()
    }

    func deleteHistory(of site: String) async {
        await history.deleteSite(site)
        visits[site] = nil
        await reload()
    }

    /// - Returns: How many pages are new.
    func add(_ entries: [HistoryEntry]) async -> Int {
        let count = await history.add(entries)
        await reload()
        return count
    }

    // MARK: Searching

    /// Called for every change of the text. Only the last one counts.
    func look(for query: String) {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        search?.cancel()
        guard query != matches.query else { return }
        guard !query.isEmpty else { return matches = Matches() }
        search = Task { [bookmarks, history] in
            let next = await Self.find(query, in: bookmarks, history)
            if !Task.isCancelled { matches = next }
        }
    }

    @concurrent private static func find(_ query: String, in bookmarks: Bookmarks, _ history: History) async -> Matches {
        let pages = await history.suggestions(for: query, limit: 20)
        return Matches(
            query: query, pages: pages.map { RecentPage(url: $0.url, title: $0.title, visits: $0.visits) },
            bookmarks: CommandBar.bookmarks(for: query, in: bookmarks.found))
    }
}
