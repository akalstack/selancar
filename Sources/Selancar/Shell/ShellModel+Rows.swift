import SelancarCore
import SwiftUI

/// The rows of the bar and below the input of a new tab. They are found beside the main thread, see `LiveSearch`.
extension ShellModel {
    struct RowQuestion: Equatable {
        var query: String
        var mode: CommandBarMode
        /// The new tab it was typed in. Nil for the bar.
        var tab: TabID?
    }
    typealias RowSearch = LiveSearch<RowQuestion, [CommandBarItem]>

    /// Everything the rows are made of, as it is right now. Only plain values, and nothing is sorted or filtered here that
    /// can be done later on another thread.
    private func collectRows() -> CommandBar.Sources {
        var sources = CommandBar.Sources()
        sources.tabs = store.tabs.tabs
        sources.active = store.tabs.activeID
        sources.recentTabs = store.recentIDs
        sources.pages = space.library.recent
        sources.page = store.activePage?.url
        sources.profiles = windows?.otherProfiles(than: space) ?? []
        sources.commands = BrowserCommand.allCases.filter { $0 != .openCommands && $0.profileNumber == nil && isAvailable($0) }
        sources.groups = store.tabs.groups.filter { $0.id != store.tabs.active?.groupID }
        sources.settings = SettingsPlace.allCases.filter {
            switch $0 {
            case .ai: !ai.features.isAllOff
            case .otherApps, .replay: ai.isOn(.chat)
            default: true
            }
        }
        sources.engine = space.search.engine
        if !space.isPrivate { sources.engines = space.search.choice.all.filter { $0 != space.search.engine } }
        let own = chat?.id
        sources.chats = chats?.recentChats.filter { $0.id != own }.map { ($0.id, $0.title) } ?? []
        sources.skills = usableSkills
        sources.macros = macrosHere.filter { macros.choices.isOn($0.id) }.map { ($0.id, $0.name) }
        sources.extensions = extensions.buttons.filter(\.isEnabled).map { ($0.id, $0.name) }
        sources.offersRoutines = hasRoutines && ai.isOn(.routines)
        sources.shortcuts = look.shortcuts
        sources.usage = usage
        sources.leavesRoom = leavesRoomForSuggestions
        return sources
    }

    /// The same for every letter, until something in it changes.
    private func rowSources() -> CommandBar.Sources {
        if let known = rowsKnown { return known }
        let made = withObservationTracking {
            collectRows()
        } onChange: { [weak self] in
            // A page that loads changes several times a second. The list follows four times a second at most.
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(250))
                self?.rowsKnown = nil
                self?.lookAgain()
            }
        }
        rowsKnown = made
        return made
    }

    /// - Parameter destinations: Only where rows say it. In the bar for an address, the input says where Return goes.
    private func search(_ query: String, _ mode: CommandBarMode) -> RowSearch.Work {
        var sources = rowSources()
        let destinations = destinations(for: query), library = space.library
        if !query.isEmpty {
            sources.links = links(for: query)
            sources.questionLink = ai.isOn(.chat) ? space.quickLinks.book.question(query) : nil
        } else if bar.isOpen || view != .start, !space.isPrivate {
            // Never on a new tab.
            sources.suggestedLink = space.quickLinks.book.suggestion()
        }
        let (bookmarks, history) = (library.bookmarks, library.history)
        return { [sources] in await Self.find(query, mode, destinations, in: sources, bookmarks, history) }
    }

    @concurrent private nonisolated static func find(
        _ query: String, _ mode: CommandBarMode, _ destinations: [Destination], in sources: CommandBar.Sources,
        _ bookmarks: Bookmarks, _ history: History
    ) async -> [CommandBarItem]? {
        var sources = sources
        let words = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !words.isEmpty {
            sources.found = await history.suggestions(for: words, limit: 20).map {
                RecentPage(url: $0.url, title: $0.title, visits: $0.visits)
            }
            guard !Task.isCancelled else { return nil }
            sources.bookmarks = CommandBar.bookmarks(for: words, in: bookmarks.found)
        }
        guard !Task.isCancelled else { return nil }
        let rows = CommandBar.items(query: query, mode: mode, destinations: destinations, from: sources)
        return Task.isCancelled ? nil : rows
    }

    /// What the bar would list for this, without opening it.
    func items(for query: String, mode: CommandBarMode) async -> [CommandBarItem] { await search(query, mode)() ?? [] }

    // MARK: The bar

    var barItems: [CommandBarItem] { bar.search.found + suggestions.rows(in: .bar) }

    func lookForBar(again: Bool = false) {
        let query = bar.query, mode = bar.mode
        bar.search.ask(RowQuestion(query: query, mode: mode), again: again) { [weak self] in
            // The window can close before the letter is on the screen.
            self?.search(query, mode) ?? { nil }
        }
        suggestForBar()
    }

    /// The first rows of the bar, made while nothing else happens.
    func readyBar() {
        bar.becameReady = { [weak self] in self?.readyBar() }
        if suggestions.place == .bar { suggestions.clear() }
        guard bar.isAtRest, view == .page else { return }
        Task {
            let address = await items(for: "", mode: .address), commands = await items(for: "", mode: .commands)
            bar.rowsAtRest = [.address: address, .commands: commands]
            if bar.isAtRest { bar.search.show(address) }
        }
    }

    // MARK: The input of a new tab

    /// Longer than any name, or several lines: that is a message, and nothing is called like it.
    static let longestQuery = 200

    /// Open tabs and commands that match, below the input of a new tab.
    var inputRows: [CommandBarItem] {
        guard listsRows, let tab, startSearch.asked?.tab == tab.id else { return [] }
        return Array((startSearch.found + suggestions.rows(in: .start(tab.id))).prefix(startRoom))
    }

    /// Up to three that say where the text goes, and four that were found. Suggestions take the place of two.
    nonisolated static let mostStartRows = 7

    /// What the button at the end of an input shows and says: about the chosen row, or else about the text.
    func returnButton(_ row: CommandBarItem?, _ kind: Destination.Kind?, _ title: String) -> (face: ReturnFace, title: String) {
        let engine = space.search.engine
        let isSearch = if case .go(.search)? = row?.action { true } else { row == nil && kind == .search }
        return (
            row?.face(engine: engine) ?? ReturnFace(kind, engine: engine),
            isSearch ? say("Search with \(engine.name)") : row?.title ?? title
        )
    }

    var listsRows: Bool {
        guard view == .start, !picker.isOpen, let input = tab?.input else { return false }
        return !input.isEmpty && input.sharedTabs.isEmpty && input.drafts.isEmpty
    }

    /// Follows what is typed in a new tab.
    func lookForStart(again: Bool = false) {
        guard view == .start, let tab, !tab.input.isEmpty, tab.input.text.utf8.count <= Self.longestQuery,
            !tab.input.text.contains(where: \.isNewline)
        else {
            if suggestions.place != .bar { suggestions.clear() }
            return startSearch.clear()
        }
        defer { suggestForStart() }
        if let asked = startSearch.asked, asked.tab != tab.id { startSearch.clear() }
        if startSearch.asked == nil { rowsKnown = nil }
        let query = tab.input.text, most = leavesRoomForSuggestions ? Self.mostStartRows - 2 : Self.mostStartRows
        startSearch.ask(RowQuestion(query: query, mode: .address, tab: tab.id), again: again) { [weak self] in
            guard let search = self?.search(query, .address) else { return { nil } }
            return { await search().map { Array($0.prefix(most)) } }
        }
    }

    /// - Returns: False when only the rows moved below a pointer that lies still, or the keys were used meanwhile.
    func pointerMoved() -> Bool {
        let pointer = pointerPlace()
        guard pointer != pointerAtRest, pointer != bar.pointerAtOpening else { return false }
        pointerAtRest = pointer
        return true
    }

    func lookAgain() {
        if bar.isOpen { lookForBar(again: true) }
        if view == .start, startSearch.asked != nil { lookForStart(again: true) }
    }
}
