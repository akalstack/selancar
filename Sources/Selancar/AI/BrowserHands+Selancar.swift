import Foundation
import SelancarAI
import SelancarCore

/// What a chat can do with Selancar itself: find, show, arrange, change settings.
extension BrowserHands {
    func operate(_ chat: String, _ action: BrowserAction, _ expected: Facts) async throws -> Outcome {
        switch action {
        case .findTabs(let query): return Outcome(tabs: findTabs(query))
        case .findHistory(let query):
            return Outcome(
                found: Self.match(
                    query, shell.space.library.recent.map { Found(title: $0.title, key: $0.url.absoluteString, detail: "") }))
        case .findSettings(let query):
            return Outcome(
                found: SettingsCatalog(shell: shell).find(query).map { item in
                    let choices =
                        item.isProtected ? "only the person can change it" : "can be: " + item.values.joined(separator: ", ")
                    return Found(title: item.title, key: item.key, detail: "now \(item.get()), \(choices)")
                })
        case .findBookmarks(let query):
            return Outcome(
                found: Self.match(
                    query,
                    shell.space.library.bookmarks.found.compactMap { found in
                        found.bookmark.url.map {
                            Found(title: found.bookmark.displayTitle, key: $0.absoluteString, detail: found.folder)
                        }
                    }))
        case .saveBookmark(let address, let title):
            guard let url = URL(string: address), History.remembers(url) else {
                throw BrowserError.NotPossible(reason: "This address cannot be a bookmark.")
            }
            let shelf = shell.space.library.shelf
            guard shelf.bookmarks.bookmark(of: url) == nil else { return Outcome(note: "It was a bookmark already.") }
            let new = Bookmark(title, url: url)
            shelf.change { $0.insert([new]) }
            return Outcome(
                undo: keepUndo {
                    guard shelf.bookmarks[new.id] != nil else { return false }
                    shelf.change { $0.remove([new.id]) }
                    return true
                }, note: "Saved.")
        case .findDownloads(let query):
            return Outcome(
                found: Self.match(
                    query,
                    shell.space.downloads.list.all.map {
                        Found(title: $0.name, key: $0.source?.absoluteString ?? $0.name, detail: $0.detail)
                    }))
        case .installExtension: throw BrowserError.NotPossible(reason: "Selancar has no extensions yet.")
        case .remove: throw BrowserError.NotPossible(reason: "Selancar cannot remove this yet.")
        case .show(let target): return try show(target)
        case .showTab(let tab): return try showTab(tab)
        case .closeTabs, .groupTabs, .pinTabs, .moveTabs, .splitTabs: return try arrange(action)
        case .changeSetting(let key, _): return try changeSetting(key, expected)
        case .savePrompt(let title, let text):
            let prompt = shell.prompts.add(title: title, text: text)
            return Outcome(
                undo: keepUndo { [shell] in
                    shell.prompts.remove(prompt.id)
                    return true
                }, note: "Saved.")
        default: throw BrowserError.NotPossible(reason: "Selancar cannot do this yet.")
        }
    }

    // MARK: Finding

    /// Every tab the person has. Which of them AI may read is decided by the gate, so all count as signed in here.
    private func findTabs(_ query: String) -> [TabFacts] {
        let tabs = shell.store.tabs.tabs.filter { $0.url != nil }
        let words = query.lowercased().split(separator: " ")
        let fitting = tabs.filter { tab in
            let text = "\(tab.title) \(tab.url?.absoluteString ?? "")".lowercased()
            return words.isEmpty || words.contains { text.contains($0) }
        }
        return fitting.prefix(300).map {
            TabFacts(id: $0.id.text, url: $0.url?.absoluteString ?? "", title: $0.displayTitle, signedIn: true, private: false)
        }
    }

    private static func match(_ query: String, _ all: [Found]) -> [Found] {
        let words = query.lowercased().split(separator: " ")
        guard !words.isEmpty else { return Array(all.prefix(50)) }
        return all.map { found in (found, words.count { "\(found.title) \(found.key)".lowercased().contains($0) }) }
            .filter { $0.1 > 0 }.sorted { $0.1 > $1.1 }.prefix(50).map(\.0)
    }

    func removals(_ kind: RemoveKind, _ ids: [String]) -> [String] { [] }

    // MARK: Showing

    private func show(_ target: ShowTarget) throws -> Outcome {
        switch target {
        case .settings: shell.pointToSettings(nil)
        case .setting(let key):
            guard let item = SettingsCatalog(shell: shell)[key] else { throw BrowserError.NotFound(what: "that setting") }
            shell.pointToSettings(item.place)
        case .history, .bookmarks, .downloads: throw BrowserError.NotPossible(reason: "Selancar has no such page yet.")
        }
        return Outcome(note: "It is open now.")
    }

    private func showTab(_ tab: String) throws -> Outcome {
        guard let id = TabID(text: tab), shell.store.tabs[id] != nil else { throw BrowserError.TabIsClosed }
        guard shell.allowsSwitch else { return Outcome(note: "The person is busy, so the view stayed. Say which tab it is.") }
        shell.store.select(id, from: .pointer)
        return Outcome(note: "It is in view now.")
    }

    // MARK: Arranging

    private func arrange(_ action: BrowserAction) throws -> Outcome {
        let store = shell.store
        func ids(_ texts: [String]) throws -> [TabID] {
            let ids = texts.compactMap(TabID.init(text:)).filter { store.tabs[$0] != nil }
            guard !ids.isEmpty else { throw BrowserError.TabIsClosed }
            return ids
        }
        let before = store.tabs
        var goBack: () -> Bool = { [store] in
            store.arrange { $0.goBack(to: before) }
            return true
        }
        switch action {
        case .closeTabs(let tabs):
            let gone = try ids(tabs)
            store.close(gone, from: .pointer)
            goBack = { [store] in store.reopen(Set(gone)) }
        case .groupTabs(let tabs, let name):
            let tabs = try ids(tabs)
            store.arrange { $0.group(tabs, name: name) }
        case .pinTabs(let tabs, let pinned): store.setPinned(pinned, try ids(tabs), from: .pointer)
        case .moveTabs(let tabs, let position):
            let tabs = try ids(tabs)
            store.arrange { $0.move(tabs, to: TabSlot(.list, max(0, Int(position) - 1))) }
        case .splitTabs(let left, let right):
            let pair = try ids([left, right])
            guard pair.count == 2 else { throw BrowserError.TabIsClosed }
            store.arrange { _ = $0.openSideBySide(pair) }
        default: break
        }
        return Outcome(undo: keepUndo(goBack))
    }

    private func changeSetting(_ key: String, _ expected: Facts) throws -> Outcome {
        guard let item = SettingsCatalog(shell: shell)[key], !item.isProtected, let wanted = expected.setting else {
            throw BrowserError.NotPossible(reason: "Only the person can change this setting.")
        }
        let before = item.get()
        guard before == wanted.value else { throw BrowserError.PageChanged }
        item.set(wanted.newValue)
        return Outcome(
            before: before, after: item.get(),
            undo: keepUndo {
                item.set(before)
                return true
            })
    }
}
