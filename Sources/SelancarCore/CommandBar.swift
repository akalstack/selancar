import Foundation
import os

/// The two ways to open the bar. Cmd+T opens a new tab instead, with the input in its center.
public enum CommandBarMode: Equatable, Sendable {
    /// Cmd+L: change the current address.
    case address
    /// Cmd+Shift+P: commands come first, in a window of their own.
    case commands
}

public struct CommandBarItem: Identifiable, Equatable, Sendable {
    public enum Action: Hashable, Sendable {
        case go(Destination)
        case switchTo(TabID)
        case openPage(URL)
        case run(BrowserCommand)
        case moveToGroup(TabGroup.ID)
        case openSettings(SettingsPlace)
        case searchWith(SearchEngine)
        /// One that Selancar suggests. The row also has a way to refuse it.
        case addQuickLink(QuickLink)
        /// A question about the page of a code.
        case askAbout(QuickLinkMatch, String)
        case openChat(ChatID)
        case useSkill(SkillItem)
        case runMacro(Macro.ID)
        /// As if its button was pressed.
        case pressExtension(String)
        /// What was typed sounds like something to do again and again.
        case makeRoutine(String)
        case switchProfile(Profile.ID)
    }

    public var action: Action
    public var title: String
    public var detail: String
    /// Stands above the first row of a group.
    public var heading: String? = nil
    /// The address that was typed is open in this tab already, so the row that says where the text goes leads there.
    public var typed: Destination? = nil
    /// What Return does with the text when it takes this row.
    public var way: Destination? { if case .go(let way) = action { way } else { typed } }
    /// For a suggestion of the search engine: the part that the person typed. The rest stands out.
    public var typedPart: String? = nil
    public var id: Action { action }

    public init(
        action: Action, title: String, detail: String, heading: String? = nil, typed: Destination? = nil, typedPart: String? = nil
    ) {
        (self.action, self.title, self.detail, self.heading) = (action, title, detail, heading)
        (self.typed, self.typedPart) = (typed, typedPart)
    }
}

/// A page that was opened before.
public struct RecentPage: Equatable, Sendable {
    public var url: URL
    public var title: String
    public var visits: Int

    public init(url: URL, title: String, visits: Int = 1) {
        self.url = url
        self.title = title
        self.visits = visits
    }
}

/// How often commands were chosen. What was used long ago counts less and less. Stays on this Mac.
public struct CommandUsage: Equatable, Sendable, Codable {
    private var scores: [String: Double] = [:]

    public init() {}

    public mutating func use(_ command: BrowserCommand) {
        for name in scores.keys { scores[name]! *= 0.97 }
        scores[command.rawValue, default: 0] += 1
        scores = scores.filter { $0.value > 0.05 }
    }

    public subscript(command: BrowserCommand) -> Double { scores[command.rawValue] ?? 0 }
}

public enum CommandBar {
    /// Rows that show at once. A longer list scrolls.
    public static let visible = 8
    public static let limit = 40

    /// Everything the bar can find.
    public struct Sources: Sendable {
        /// Open tabs. The active one is not listed.
        public var tabs: [BrowserTab] = []
        public var active: TabID?
        /// Tabs used last come first, then the others in their order.
        public var recentTabs: [TabID] = []
        /// Pages opened before, newest first.
        public var pages: [RecentPage] = []
        /// Pages found in history for what is typed, the best first.
        public var found: [RecentPage] = []
        /// The page in view, which is not listed.
        public var page: URL?
        /// Only the ones that fit what is typed, see `bookmarks(for:in:)`.
        public var bookmarks: [Bookmarks.Found] = []
        /// The other profiles.
        public var profiles: [Profile] = []
        /// Commands that can run right now.
        public var commands: [BrowserCommand] = []
        /// Groups the active tab can move to.
        public var groups: [TabGroup] = []
        public var settings: [SettingsPlace] = []
        /// The one that searches go to.
        public var engine = SearchEngine.duckDuckGo
        /// Those that could be used instead of the one there is.
        public var engines: [SearchEngine] = []
        /// Quick Links that fit what is typed, the best first.
        public var links: [QuickLinkMatch] = []
        public var suggestedLink: QuickLink?
        /// The page that a question begins with.
        public var questionLink: QuickLinkMatch?
        /// Recent chats, newest first. Empty while AI chat is off.
        public var chats: [(id: ChatID, title: String)] = []
        /// Every skill that is on. Empty while AI chat is off.
        public var skills: [SkillItem] = []
        /// Those that are on.
        public var extensions: [(id: String, name: String)] = []
        /// Macros that can run on the page in view.
        public var macros: [(id: Macro.ID, name: String)] = []
        public var offersRoutines = false
        /// The search engine may add rows of its own below, so there are fewer of these.
        public var leavesRoom = false
        public var shortcuts = ShortcutMap()
        public var usage = CommandUsage()
        public init() {}
    }

    /// What the bar and the new tab list below the input.
    ///
    /// The first rows below an address or a new tab say where the text can go: open, search, ask. They keep that order
    /// whichever of them Return takes, so none changes its place. What is found joins below them.
    /// - Parameters:
    ///   - query: What the person typed. Pass an empty string while the current address is still untouched.
    ///   - destinations: Where the typed text can go, from `EnterRouting`.
    public static func items(query: String, mode: CommandBarMode, destinations: [Destination], from sources: Sources)
        -> [CommandBarItem]
    {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        // Of an address, "https://www." and a slash at the end are in no name. They would keep everything else from fitting.
        let address = typedAddress(query), asked = address?.shortAddress ?? query

        let places = Dictionary(sources.recentTabs.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        var others = stableSorted(sources.tabs.filter { $0.id != sources.active && $0.url != nil }) {
            places[$0.id, default: .max] < places[$1.id, default: .max]
        }
        // The list says where to go, and nowhere twice. Before anything is typed also not here.
        var shown = Shown()
        if query.isEmpty, let page = sources.page {
            let title = sources.tabs.first { $0.id == sources.active }?.displayTitle
            _ = shown.isNew(page, title ?? page.shortAddress)
        }
        // The address that was typed has a row already, which is its tab when it is open in one.
        for case .open(let url) in destinations {
            _ = shown.isNew(url, tab(showing: url, in: sources)?.displayTitle ?? name(of: url, in: sources) ?? query)
        }
        others = others.filter { shown.isNew($0.url!, $0.displayTitle) }
        let tabs = ranked(others, query: asked) { [$0.title, $0.url?.siteName ?? ""] }.map { tab in
            CommandBarItem(action: .switchTo(tab.value.id), title: tab.value.displayTitle, detail: say("Switch to tab"))
        }

        // Commands, groups to move to and settings are one list, so the best match is on top.
        let commands = ranked(sources.commands, query: query, used: { sources.usage[$0] }) { $0.names + [$0.words] }.map {
            (
                score: $0.score,
                item: CommandBarItem(
                    action: .run($0.value), title: $0.value.title, detail: sources.shortcuts[$0.value]?.label ?? "")
            )
        }
        let groups = ranked(sources.groups, query: query) { [say("Move Tab to “\($0.displayName)”"), $0.displayName] }.map {
            (
                score: $0.score,
                item: CommandBarItem(
                    action: .moveToGroup($0.value.id), title: say("Move Tab to “\($0.value.displayName)”"), detail: say("Group"))
            )
        }
        let settings = ranked(sources.settings, query: query) { $0.names + [$0.words] }.map {
            (
                score: $0.score,
                item: CommandBarItem(action: .openSettings($0.value), title: $0.value.title, detail: say("Settings"))
            )
        }
        let engines =
            asksForEngine(query)
            ? ranked(sources.engines, query: query) { [say("Search engine: \($0.name)")] }.map {
                (
                    score: $0.score,
                    item: CommandBarItem(
                        action: .searchWith($0.value), title: say("Search with \($0.value.name)"), detail: say("Search engine"))
                )
            } : []
        let profiles = ranked(sources.profiles, query: query) {
            [say("Switch to \($0.displayName)"), $0.displayName + " profile"]
        }.map {
            (
                score: $0.score,
                item: CommandBarItem(
                    action: .switchProfile($0.value.id), title: say("Switch to \($0.value.displayName)"), detail: say("Profile"))
            )
        }
        // "/" and a name finds skills alone, as in the input.
        let slashed = query.hasPrefix("/") ? String(query.dropFirst()) : nil
        // Without a word only those that fit are offered. Whoever types finds all, and of equal ones first those that fit.
        let fitting = SkillItem.offered(sources.skills, on: sources.page)
        let elsewhere = query.isEmpty ? [] : sources.skills.filter { !$0.fits(sources.page) }
        let skills = ranked(fitting + elsewhere, query: slashed ?? asked) {
            [$0.title, "\($0.name) \($0.sites.joined(separator: " ")) ai skill"]
        }.map {
            let site = $0.value.fits(sources.page) ? nil : $0.value.sites.first
            return (
                score: $0.score, isNamed: fitsByName($0.value, asked),
                item: CommandBarItem(
                    action: .useSkill($0.value), title: $0.value.title,
                    detail: site.map { say("Skill for \($0)") } ?? say("Skill"))
            )
        }
        if slashed != nil { return Array(skills.map(\.item).prefix(limit)) }
        let macros = ranked(sources.macros, query: query) { [$0.name, say(search: "macro run")] }.map {
            (
                score: $0.score,
                item: CommandBarItem(action: .runMacro($0.value.id), title: $0.value.name, detail: say("Macro"))
            )
        }
        let programs =
            query.isEmpty
            ? []
            : ranked(sources.extensions, query: query) { [$0.name, say(search: "extension")] }.map {
                (
                    score: $0.score,
                    item: CommandBarItem(action: .pressExtension($0.value.id), title: $0.value.name, detail: say("Extension"))
                )
            }
        // A skill that is only found by its site comes after the places to go.
        let ofSite = query.isEmpty ? [] : skills.filter { !$0.isNamed }.map(\.item)
        var scored: [(score: Int, item: CommandBarItem)] = macros
        for skill in skills where query.isEmpty || skill.isNamed { scored.append((skill.score, skill.item)) }
        scored += commands + groups + programs
        if !query.isEmpty { scored += settings + engines + profiles }
        let actions = stableSorted(scored) { $0.score > $1.score }.map(\.item)

        if mode == .commands, query.isEmpty { return beginning(macros.map(\.item) + skills.map(\.item), sources) }

        let chats = ranked(sources.chats, query: query) { [$0.title] }.map {
            CommandBarItem(action: .openChat($0.value.id), title: $0.value.title, detail: say("Chat"))
        }

        // What an open tab shows is listed there, and where Return goes has a row of its own.
        let listed = Set(
            (others.compactMap(\.url) + [sources.page].compactMap { $0 }
                + destinations.compactMap { if case .open(let url) = $0 { url } else { nil } }).map(\.samePage))
        var marked = listed
        // A bookmark says more than the same page in history.
        let bookmarks =
            query.isEmpty
            ? []
            : ranked(sources.bookmarks.filter { marked.insert($0.bookmark.url!.samePage).inserted }, query: asked) {
                [$0.bookmark.title, $0.folder, $0.bookmark.url!.shortAddress]
            }
            .map {
                CommandBarItem(
                    action: .openPage($0.value.bookmark.url!), title: $0.value.bookmark.displayTitle,
                    detail: $0.value.folder.isEmpty ? say("Bookmark") : say("Bookmark in \($0.value.folder)"))
            }
        var seen = listed.union(sources.bookmarks.compactMap(\.bookmark.url?.samePage))
        let known = (sources.found + sources.pages).filter {
            guard seen.insert($0.url.samePage).inserted else { return false }
            // Only passed on the way to another site.
            return $0.visits > 0 && !$0.url.isSignIn && shown.isNew($0.url, $0.title.isEmpty ? $0.url.shortAddress : $0.title)
        }
        let often = known.filter { $0.visits >= 3 }.sorted { $0.visits > $1.visits } + known.filter { $0.visits < 3 }
        let pages = ranked(often, query: asked) { [$0.title, $0.url.shortAddress] }.map {
            CommandBarItem(
                action: .openPage($0.value.url), title: $0.value.title.isEmpty ? $0.value.url.shortAddress : $0.value.title,
                detail: $0.value.url.siteName)
        }

        let routine =
            sources.offersRoutines && soundsLikeRoutine(query)
            ? [CommandBarItem(action: .makeRoutine(query), title: say("Make a routine of this"), detail: say("Routine"))] : []

        // Where Return goes already is not listed again.
        let entered = destinations.compactMap { if case .link(let match) = $0 { match } else { nil } }
        let links = sources.links.filter { !entered.contains($0) }.prefix(3).map {
            CommandBarItem(action: .go(.link($0)), title: $0.title, detail: say("Quick Link"))
        }
        let about = sources.questionLink.map {
            [CommandBarItem(action: .askAbout($0, query), title: say("Ask AI about \($0.title)"), detail: say("Adds the page"))]
        }
        let suggested =
            query.isEmpty
            ? sources.suggestedLink.map { [CommandBarItem(action: .addQuickLink($0), title: $0.offer, detail: say("Add"))] } ?? []
            : []

        switch mode {
        case .commands:
            guard !query.isEmpty else { return Array((links + (about ?? []) + routine + actions).prefix(limit)) }
            var typed = destinations.map { row(to: $0, query, in: sources) }
            // An address was typed to go there, so Return does that. A site that is only known by its name waits behind what
            // is called so.
            var first: [CommandBarItem] = [], place: [CommandBarItem] = []
            switch destinations.first {
            case .open:
                let row = typed.removeFirst()
                if address == nil, isName(query, in: sources) { place = [row] } else { first = [row] }
            case .link: first = [typed.removeFirst()]
            default: break
            }
            let going: [CommandBarItem] = place + tabs.prefix(5) + bookmarks.prefix(3) + pages.prefix(3)
            let asking: [CommandBarItem] = (about ?? []) + routine
            var rows: [CommandBarItem] = first + links
            if address != nil { rows += going + ofSite.prefix(2) + asking + actions } else { rows += asking + actions + going }
            rows += chats.prefix(3)
            if address == nil { rows += ofSite }
            return Array((rows + typed).prefix(limit))
        case .address:
            // Places to go. A command is there once its name is typed.
            let order: [Destination.Kind] = [.open, .search, .ask]
            let ways = query.isEmpty ? [] : order.compactMap { kind in destinations.first { $0.kind == kind } }
            let items =
                ways.map { row(to: $0, query, in: sources) } + links + (about ?? []) + routine + Array(tabs.prefix(4))
                + bookmarks.prefix(2) + pages.prefix(3) + chats.prefix(2)
                + (actions + ofSite).prefix(query.isEmpty ? 0 : 2)
            return Array(items.prefix((sources.leavesRoom ? 5 : visible) - suggested.count)) + suggested
        }
    }

    /// The pages in a list. Two rows with one address, or that nobody could tell apart, are one.
    private struct Shown {
        private var rows: Set<String> = []

        mutating func isNew(_ url: URL, _ title: String) -> Bool {
            let isNewPage = rows.insert(url.samePage).inserted
            // Some sites add a number to their address with every visit.
            let looksNew = rows.insert("\(title)\n\(url.siteName)").inserted
            return isNewPage && looksNew
        }
    }

    /// The tab that has this page open, the one used last if there are several. Nil for the page in view, which Return
    /// loads again.
    private static func tab(showing url: URL, in sources: Sources) -> BrowserTab? {
        tab(showing: url, in: sources.tabs, active: sources.active, recent: sources.recentTabs)
    }

    /// Return and the row it takes are about the same tab, so both ask here.
    public static func tab(showing url: URL, in tabs: [BrowserTab], active: TabID?, recent: [TabID]) -> BrowserTab? {
        let page = url.samePage
        guard tabs.first(where: { $0.id == active })?.url?.samePage != page else { return nil }
        let open = tabs.filter { $0.id != active && $0.url?.samePage == page }
        return recent.lazy.compactMap { id in open.first { $0.id == id } }.first ?? open.first
    }

    /// "selancar, Google" and "selancar, Ask AI".
    private static func row(to destination: Destination, _ query: String, in sources: Sources) -> CommandBarItem {
        if case .open(let url) = destination, let tab = tab(showing: url, in: sources) {
            return CommandBarItem(
                action: .switchTo(tab.id), title: tab.displayTitle, detail: say("Switch to tab"), typed: destination)
        }
        let words =
            switch destination {
            case .open(let url): (name(of: url, in: sources) ?? query, destination.kind.title)
            case .link(let match): (match.title, destination.kind.title)
            case .search: (query, sources.engine.name)
            case .ask: (query, destination.kind.title)
            }
        return CommandBarItem(action: .go(destination), title: words.0, detail: words.1)
    }

    /// The address that was typed, also after a verb as in "open example.com". Nil for any other word.
    private static func typedAddress(_ query: String) -> URL? {
        guard case .open(let url) = EnterRouting.destinations(for: query, allowsAI: false).first else { return nil }
        return url
    }

    /// A command, macro or skill has a name that begins with what was typed.
    private static func isName(_ query: String, in sources: Sources) -> Bool {
        let names = sources.commands.flatMap(\.names) + sources.macros.map(\.name) + sources.skills.map(\.title)
        return names.contains { score($0, query) == 7 }
    }

    /// What a page is called, from where it was seen before.
    private static func name(of url: URL, in sources: Sources) -> String? {
        let page = url.samePage
        let names =
            sources.bookmarks.lazy.filter { $0.bookmark.url?.samePage == page }.map(\.bookmark.title)
            + sources.tabs.lazy.filter { $0.url?.samePage == page }.map(\.title)
            + (sources.found + sources.pages).lazy.filter { $0.url.samePage == page }.map(\.title)
        return names.first { !$0.isEmpty }
    }

    private static func fitsByName(_ skill: SkillItem, _ query: String) -> Bool {
        [skill.title, "\(skill.name) ai skill"].contains { score($0, query) != nil }
    }

    /// A few commands that fit now, before anything is typed. Every other one is found by typing.
    private static func beginning(_ skills: [CommandBarItem], _ sources: Sources) -> [CommandBarItem] {
        func rows(_ commands: some Sequence<BrowserCommand>) -> [CommandBarItem] {
            commands.map { CommandBarItem(action: .run($0), title: $0.title, detail: sources.shortcuts[$0]?.label ?? "") }
        }
        func group(_ heading: String, _ items: [CommandBarItem]) -> [CommandBarItem] {
            var items = items
            if !items.isEmpty { items[0].heading = heading }
            return items
        }
        let known = Set(sources.commands)
        let often = stableSorted(sources.commands.filter { sources.usage[$0] > 0 }) { sources.usage[$0] > sources.usage[$1] }
            .prefix(4)
        var here: [CommandBarItem] = []
        if sources.page != nil {
            let commands = forPages.filter { known.contains($0) && !often.contains($0) }
            here = Array((skills.prefix(2) + rows(commands)).prefix(4))
        }
        guard often.isEmpty else { return group(say("Often used"), rows(often)) + group(say("This page"), here) }
        // Nobody used one yet.
        let shown = Set(here.map(\.action))
        let first = forEverybody.filter(known.contains) + sources.commands.filter { !forEverybody.contains($0) }
        return group(say("Commands"), rows(first.filter { !shown.contains(.run($0)) }.prefix(4))) + group(say("This page"), here)
    }

    private static let forEverybody: [BrowserCommand] = [.newTab, .reopenTab, .showHistory, .settings]
    private static let forPages: [BrowserCommand] = [.toggleBookmark, .find, .togglePin, .copyAddress, .splitView, .reload]

    /// "Every weekday at 9 …", "Tell me when … changes". Only a hint, so a few plain words are enough.
    static func soundsLikeRoutine(_ text: String) -> Bool {
        let words = MatchText.of(text).words.map { word in String(String.UnicodeScalarView(word)) }
        guard words.count > 3 else { return false }
        let times: Set = [
            "minute", "minutes", "hour", "hours", "day", "days", "week", "weeks", "weekday", "weekdays", "morning", "evening",
            "night", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday", "month",
            "menit", "jam", "hari", "minggu", "pagi", "siang", "sore", "malam", "senin", "selasa", "rabu", "kamis", "jumat",
            "sabtu", "bulan",
        ]
        if !Set(words).isDisjoint(with: ["daily", "hourly", "weekly"]) { return true }
        if let every = words.firstIndex(where: { ["every", "each", "setiap", "tiap"].contains($0) }) {
            return words[every...].dropFirst().prefix(3).contains(where: times.contains)
        }
        return !Set(words).isDisjoint(with: ["when", "whenever", "once", "kalau", "jika", "saat", "ketika", "begitu", "bila"])
            && !Set(words).isDisjoint(with: ["changes", "changed", "appears", "berubah", "muncul", "turun", "naik"])
            && !Set(words).isDisjoint(with: [
                "tell", "check", "watch", "notify", "alert", "me", "beritahu", "beri", "kabari", "pantau", "cek", "ingatkan",
            ])
    }

    /// The bookmarks that fit, the best first. There can be thousands, so this runs beside the main thread.
    public static func bookmarks(for query: String, in all: [Bookmarks.Found], limit: Int = 10) -> [Bookmarks.Found] {
        var seen: Set<URL> = [], found: [Bookmarks.Found] = []
        // The same page can be in two folders. The bar lists it once.
        let fits = ranked(all, query: query) { [$0.bookmark.title, $0.folder, $0.bookmark.url?.shortAddress ?? ""] }
        for (value, _) in fits {
            if found.count == limit { break }
            if let url = value.bookmark.url, seen.insert(url).inserted { found.append(value) }
        }
        return found
    }

    /// "search engine", also while it is typed. Not for every search that has one of these words.
    private static func asksForEngine(_ query: String) -> Bool {
        let query = query.lowercased()
        return query.count > 3
            && (query.contains("engine") || ["search engine", "mesin pencari"].contains { $0.hasPrefix(query) }
                || query.contains("mesin pencari"))
    }

    private static func ranked<T>(
        _ values: [T], query: String, used: (T) -> Double = { _ in 0 }, text: (T) -> [String]
    ) -> [(value: T, score: Int)] {
        // Everything fits, so no text has to be looked at.
        guard !query.isEmpty else { return stableSorted(values.map { ($0, used($0)) }) { $0.1 > $1.1 }.map { ($0.0, 2) } }
        SearchCount.began("ranking")
        let asked = MatchText.of(query)
        let found = values.compactMap { value -> (value: T, score: Int, used: Double)? in
            // Nobody waits for it any more.
            if Task.isCancelled { return nil }
            // The first text is the title. A match in it counts more than one in the words beside it.
            let scores = text(value).enumerated().compactMap { index, text in
                score(MatchText.of(text), asked).map { $0 * 2 - min(index, 1) }
            }
            return scores.max().map { (value, $0, used(value)) }
        }
        return stableSorted(found) { $0.score != $1.score ? $0.score > $1.score : $0.used > $1.used }.map { ($0.value, $0.score) }
    }

    private static func stableSorted<T>(_ values: [T], _ isBefore: (T, T) -> Bool) -> [T] {
        values.enumerated().sorted { a, b in
            isBefore(a.element, b.element) || (!isBefore(b.element, a.element) && a.offset < b.offset)
        }.map(\.element)
    }

    // MARK: Matching

    /// How well a text fits: 7 starts with the query, 6 has a word that does, 5 has words for every word of it, 4 has
    /// its first letters, 3 contains it, 2 fits with a typo. Nil does not fit. Everything fits an empty query.
    static func score(_ text: String, _ query: String) -> Int? { score(MatchText.of(text), MatchText.of(query)) }

    fileprivate static func score(_ text: MatchText, _ query: MatchText) -> Int? {
        if query.all.isEmpty { return 1 }
        if text.all.starts(with: query.all) { return 7 }
        let words = text.words, asked = query.words
        if words.contains(where: { $0.starts(with: query.all) }) { return 6 }
        if asked.count > 1, asked.allSatisfy({ part in words.contains { $0.starts(with: part) } }) { return 5 }
        if query.all.count > 1, !query.all.contains(MatchText.space), words.lazy.map({ $0.first! }).starts(with: query.all) {
            return 4
        }
        if text.contains(query.all) { return 3 }
        guard asked.contains(where: { $0.count >= 4 }) else { return nil }
        let fits = asked.allSatisfy { part in
            words.contains { word in
                if word.starts(with: part) { return true }
                let allowed = part.count >= 8 ? 2 : part.count >= 4 ? 1 : 0
                // The word may still be unfinished, so only as much of it is compared as was typed.
                return allowed > 0 && part.count - word.count <= allowed
                    && (-1...1).contains { typos(part, word.prefix(part.count + $0)) <= allowed }
            }
        }
        return fits ? 2 : nil
    }

    static func typos(_ a: String, _ b: String) -> Int { typos(Array(a), Array(b)[...]) }

    /// Letters that are missing, extra, wrong or swapped with their neighbour.
    private static func typos<Letter: Equatable>(_ a: [Letter], _ b: ArraySlice<Letter>) -> Int {
        guard !a.isEmpty, !b.isEmpty else { return max(a.count, b.count) }
        // Three rows are enough: a swap looks back two.
        var before = [Int](), last = Array(0...b.count), row = last
        for i in 1...a.count {
            row[0] = i
            for j in 1...b.count {
                let at = b.startIndex + j - 1
                row[j] = min(last[j] + 1, row[j - 1] + 1, last[j - 1] + (a[i - 1] == b[at] ? 0 : 1))
                if i > 1, j > 1, a[i - 1] == b[at - 1], a[i - 2] == b[at] { row[j] = min(row[j], before[j - 2] + 1) }
            }
            before = last
            last = row
        }
        return last[b.count]
    }
}

/// A text as it is compared: without capitals and accents, and cut into words. The same titles are compared again with
/// every letter that is typed, so the last few thousand are kept.
private struct MatchText: Sendable {
    typealias Letters = [Unicode.Scalar]
    static let space: Unicode.Scalar = " "
    let all: Letters
    let words: [Letters]

    private init(_ text: String) {
        let plain = text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        all = Letters(plain.unicodeScalars)
        words = plain.split { !$0.isLetter && !$0.isNumber }.map { Letters($0.unicodeScalars) }
    }

    func contains(_ part: Letters) -> Bool {
        guard let first = part.first, part.count <= all.count else { return part.isEmpty }
        return (0...(all.count - part.count)).contains { all[$0] == first && all[$0...].starts(with: part) }
    }

    private static let known = OSAllocatedUnfairLock(initialState: [String: MatchText]())

    static func of(_ text: String) -> MatchText {
        if let found = known.withLock({ $0[text] }) { return found }
        let made = MatchText(text)
        known.withLock {
            if $0.count >= 12_000 { $0.removeAll(keepingCapacity: true) }
            $0[text] = made
        }
        return made
    }
}
