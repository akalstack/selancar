import Foundation
import SelancarAI
import SelancarCore

/// What a chat can do with Selancar itself: find, show, arrange, change settings.
extension BrowserHands {
    func operate(_ chat: String, _ action: BrowserAction, _ expected: Facts) async throws -> Outcome {
        let shell = try place(of: chat)
        switch action {
        case .findTabs(let query): return Outcome(tabs: findTabs(query))
        case .findHistory(let query):
            return Outcome(
                found: Self.match(
                    query,
                    shell.space.library.recent.map {
                        hidden(Found(title: $0.title, key: $0.url.absoluteString, detail: ""))
                    }))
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
        case .findQuickLinks(let query):
            let links = shell.space.quickLinks.book
            let fits = links.matches(query, on: shell.store.activePage?.url)
                .map { Found(title: $0.title, key: $0.url.absoluteString, detail: $0.isSure ? "" : "only a guess") }
            let known = links.links.filter(\.isOn).compactMap { link in
                link.example.map { Found(title: link.name, key: $0.absoluteString, detail: "typed as \(link.usage)") }
            }
            return Outcome(found: fits + (fits.isEmpty ? Self.match(query, known) : []))
        case .saveQuickLink(let wish):
            guard let link = try? QuickLinks.made(of: wish), !shell.space.isPrivate else {
                throw BrowserError.NotPossible(reason: "This is no Quick Link.")
            }
            let links = shell.space.quickLinks
            links.change { $0.keep(link) }
            return Outcome(
                undo: keepUndo {
                    guard links.book[link.id] != nil else { return false }
                    links.change { $0.remove(link.id) }
                    return true
                }, note: "Saved. “\(link.usage)” opens it.")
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
                        hidden(Found(title: $0.name, key: $0.source?.absoluteString ?? $0.name, detail: $0.detail))
                    }))
        case .installExtension: throw BrowserError.NotPossible(reason: "Only the person can add extensions.")
        case .remove: throw BrowserError.NotPossible(reason: "Selancar cannot remove this yet.")
        case .show(let target): return try show(target, in: shell)
        case .showTab(let tab): return try showTab(tab)
        case .closeTabs, .groupTabs, .pinTabs, .moveTabs, .splitTabs: return try arrange(action)
        case .changeSetting(let key, _): return try changeSetting(key, expected, in: shell)
        case .makeTheme(let wish): return try makeTheme(ThemeWish(wish), for: chat, in: shell)
        default: throw BrowserError.NotPossible(reason: "Selancar cannot do this yet.")
        }
    }

    /// At once, as every setting an AI may change, with one Undo for all of it.
    private func makeTheme(_ wish: ThemeWish, for chat: String, in shell: ShellModel) throws -> Outcome {
        let look = shell.space.look, maker = shell.space.maker
        guard !look.isFixed else {
            throw BrowserError.NotPossible(reason: "A private window has one fixed look. Themes work in a normal window.")
        }
        guard !wish.isEmpty else {
            throw BrowserError.NotPossible(reason: "Nothing in it could be used. A color is written like #3366aa.")
        }
        let before = look.look
        // Shapes are drawn by the AI of the chat, so nobody else sees the words without having been chosen.
        let speaker = host.chats?.chat(ofTask: chat).flatMap { host.chats?.models[$0]?.ai }
        let pictures = maker.take(wish, by: speaker, with: shell.center)
        if !maker.parts.isEmpty, shell.allowsSwitch { shell.customize(from: .pointer) }
        return Outcome(
            undo: keepUndo { [weak look] in
                guard let look else { return false }
                look.goBack(to: before)
                return true
            }, note: "Now: \(look.look.inWords)\(pictures) The person can change it in Customize and keep it there.")
    }

    // MARK: Finding

    /// Every tab in the windows of this profile. Which of them AI may read is decided by the gate, so all count as signed in here.
    private func findTabs(_ query: String) -> [TabFacts] {
        let tabs = host.visible.flatMap { $0.store.tabs.all }.filter { $0.url != nil && Self.isForAI($0.url) }
        let words = query.lowercased().split(separator: " ")
        // What is hidden is not found either. It could be guessed letter by letter.
        let shown = tabs.map {
            let isBusy = turns[$0.id]?.isOpen == true
            return hidden(
                TabFacts(
                    id: $0.id.text, url: isBusy ? Self.site(of: $0.url) : self.shown($0.url, in: $0.id),
                    title: isBusy ? "" : self.shown($0.displayTitle, in: $0.id), signedIn: true, private: false))
        }
        let fitting = shown.filter { tab in
            let text = "\(tab.title) \(tab.url)".lowercased()
            return words.isEmpty || words.contains { text.contains($0) }
        }
        return Array(fitting.prefix(300))
    }

    private static func match(_ query: String, _ all: [Found]) -> [Found] {
        let words = query.lowercased().split(separator: " ")
        guard !words.isEmpty else { return Array(all.prefix(50)) }
        return all.map { found in (found, words.count { "\(found.title) \(found.key)".lowercased().contains($0) }) }
            .filter { $0.1 > 0 }.sorted { $0.1 > $1.1 }.prefix(50).map(\.0)
    }

    func removals(_ kind: RemoveKind, _ ids: [String]) -> [String] { [] }

    // MARK: Showing

    private func show(_ target: ShowTarget, in shell: ShellModel) throws -> Outcome {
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
        guard let id = TabID(text: tab), let shell = host.shell(of: id) else { throw BrowserError.TabIsClosed }
        guard shell.allowsSwitch else { return Outcome(note: "The person is busy, so the view stayed. Say which tab it is.") }
        shell.store.select(id, from: .pointer)
        return Outcome(note: "It is in view now.")
    }

    // MARK: Arranging

    /// Each window has a list of its own. Closing and pinning work in all of them at once, the rest in one.
    private func arrange(_ action: BrowserAction) throws -> Outcome {
        func stores(_ texts: [String]) throws -> [(store: BrowserStore, ids: [TabID])] {
            let ids = texts.compactMap(TabID.init(text:))
            let found = host.shells.map { shell in (shell.store, ids.filter { shell.store.tabs[$0] != nil }) }.filter {
                !$0.1.isEmpty
            }
            guard !found.isEmpty else { throw BrowserError.TabIsClosed }
            return found
        }
        func together(_ texts: [String]) throws -> (store: BrowserStore, ids: [TabID]) {
            let found = try stores(texts)
            guard found.count == 1 else { throw BrowserError.NotPossible(reason: "These tabs are in different windows.") }
            return found[0]
        }
        /// The window may be gone by then.
        func goesBack(_ changed: [BrowserStore]) -> () -> Bool {
            let before = changed.map { ($0, $0.tabs) }.map { (Weak($0.0), $0.1) }
            return {
                let still = before.compactMap { weak, tabs in weak.object.map { ($0, tabs) } }
                for (store, tabs) in still { store.arrange { $0.goBack(to: tabs) } }
                return !still.isEmpty
            }
        }
        let undo: () -> Bool
        switch action {
        case .closeTabs(let tabs):
            let gone = try stores(tabs)
            for (store, ids) in gone { store.close(ids, from: .pointer) }
            let closed = gone.map { (Weak($0.store), Set($0.ids)) }
            undo = {
                var isBack = false
                for (weak, ids) in closed { if weak.object?.reopen(ids) == true { isBack = true } }
                return isBack
            }
        case .groupTabs(let tabs, let name):
            let (store, ids) = try together(tabs)
            undo = goesBack([store])
            store.arrange { $0.group(ids, name: name) }
        case .pinTabs(let tabs, let pinned):
            let found = try stores(tabs)
            undo = goesBack(found.map(\.store))
            for (store, ids) in found { store.setPinned(pinned, ids, from: .pointer) }
        case .moveTabs(let tabs, let position):
            let (store, ids) = try together(tabs)
            undo = goesBack([store])
            store.arrange { $0.move(ids, to: TabSlot(.list, max(0, Int(position) - 1))) }
        case .splitTabs(let left, let right):
            let (store, pair) = try together([left, right])
            guard pair.count == 2 else { throw BrowserError.TabIsClosed }
            undo = goesBack([store])
            store.arrange { _ = $0.openSideBySide(pair) }
        default: throw BrowserError.NotPossible(reason: "Selancar cannot do this yet.")
        }
        return Outcome(undo: keepUndo(undo))
    }

    /// An undo must not keep a closed window.
    private struct Weak {
        weak var object: BrowserStore?
        init(_ object: BrowserStore) { self.object = object }
    }

    private func changeSetting(_ key: String, _ expected: Facts, in shell: ShellModel) throws -> Outcome {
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
