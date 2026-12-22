import Foundation

/// The ways to open the bar at the top. Cmd+T opens a new tab instead, with the input in its center.
public enum CommandBarMode: Equatable, Sendable {
    /// Cmd+L: change the current address.
    case address
    /// Cmd+Shift+P: commands come first.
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
        case openChat(ChatID)
        case runPrompt(SavedPrompt)
        /// What was typed sounds like something to do again and again.
        case makeRoutine(String)
        case switchProfile(Profile.ID)
    }

    public var action: Action
    public var title: String
    public var detail: String
    public var id: Action { action }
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
        /// Open tabs, without the active one, used last first.
        public var tabs: [BrowserTab] = []
        /// Pages opened before, newest first.
        public var pages: [RecentPage] = []
        /// Only the ones that fit what is typed, see `bookmarks(for:in:)`.
        public var bookmarks: [Bookmarks.Found] = []
        /// The other profiles.
        public var profiles: [Profile] = []
        /// Commands that can run right now.
        public var commands: [BrowserCommand] = []
        /// Groups the active tab can move to.
        public var groups: [TabGroup] = []
        public var settings: [SettingsPlace] = []
        /// Recent chats, newest first. Empty while AI chat is off.
        public var chats: [(id: ChatID, title: String)] = []
        /// Saved prompts for the page in view. Empty while AI chat is off.
        public var prompts: [SavedPrompt] = []
        public var offersRoutines = false
        public var shortcuts = ShortcutMap()
        public var usage = CommandUsage()
        public init() {}
    }

    /// What the bar and the new tab list below the input.
    ///
    /// Where Enter goes is shown inside the input, so it is not listed again. Only when commands come
    /// first do the destinations need rows of their own.
    /// - Parameters:
    ///   - query: What the person typed. Pass an empty string while the current address is still untouched.
    ///   - destinations: Where the typed text can go, from `EnterRouting`.
    public static func items(query: String, mode: CommandBarMode, destinations: [Destination], from sources: Sources)
        -> [CommandBarItem]
    {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)

        let tabs = ranked(sources.tabs, query: query) { [$0.title, $0.url?.siteName ?? ""] }.map { tab in
            CommandBarItem(action: .switchTo(tab.value.id), title: tab.value.displayTitle, detail: "Switch to tab")
        }

        // Commands, groups to move to and settings are one list, so the best match is on top.
        let commands = ranked(sources.commands, query: query, used: { sources.usage[$0] }) { [$0.title, $0.words] }.map {
            (
                score: $0.score,
                item: CommandBarItem(
                    action: .run($0.value), title: $0.value.title, detail: sources.shortcuts[$0.value]?.label ?? "")
            )
        }
        let groups = ranked(sources.groups, query: query) { ["Move Tab to “\($0.displayName)”", $0.displayName] }.map {
            (
                score: $0.score,
                item: CommandBarItem(
                    action: .moveToGroup($0.value.id), title: "Move Tab to “\($0.value.displayName)”", detail: "Group")
            )
        }
        let settings = ranked(sources.settings, query: query) { [$0.title, $0.words] }.map {
            (score: $0.score, item: CommandBarItem(action: .openSettings($0.value), title: $0.value.title, detail: "Settings"))
        }
        let profiles = ranked(sources.profiles, query: query) { ["Switch to \($0.displayName)", $0.displayName + " profile"] }.map
        {
            (
                score: $0.score,
                item: CommandBarItem(
                    action: .switchProfile($0.value.id), title: "Switch to \($0.value.displayName)", detail: "Profile")
            )
        }
        let prompts = ranked(sources.prompts, query: query) { [$0.title, "\($0.app ?? "") ai prompt"] }.map {
            (
                score: $0.score,
                item: CommandBarItem(action: .runPrompt($0.value), title: $0.value.title, detail: $0.value.app ?? "Prompt")
            )
        }
        let actions = stableSorted(prompts + commands + groups + (query.isEmpty ? [] : settings + profiles)) {
            $0.score > $1.score
        }.map(
            \.item)

        let chats = ranked(sources.chats, query: query) { [$0.title] }.map {
            CommandBarItem(action: .openChat($0.value.id), title: $0.value.title, detail: "Chat")
        }

        // What an open tab shows is listed there, and where Return goes is shown in the input.
        let listed = Set(
            sources.tabs.compactMap(\.url) + destinations.compactMap { if case .open(let url) = $0 { url } else { nil } })
        // A bookmark says more than the same page in history.
        let bookmarks =
            query.isEmpty
            ? []
            : ranked(sources.bookmarks.filter { !listed.contains($0.bookmark.url!) }, query: query) {
                [$0.bookmark.title, $0.folder, $0.bookmark.url!.shortAddress]
            }
            .map {
                CommandBarItem(
                    action: .openPage($0.value.bookmark.url!), title: $0.value.bookmark.displayTitle,
                    detail: $0.value.folder.isEmpty ? "Bookmark" : "Bookmark in \($0.value.folder)")
            }
        var seen = listed.union(sources.bookmarks.compactMap(\.bookmark.url))
        let known = sources.pages.filter { seen.insert($0.url).inserted }
        let often = known.filter { $0.visits >= 3 }.sorted { $0.visits > $1.visits } + known.filter { $0.visits < 3 }
        let pages = ranked(often, query: query) { [$0.title, $0.url.shortAddress] }.map {
            CommandBarItem(
                action: .openPage($0.value.url), title: $0.value.title.isEmpty ? $0.value.url.shortAddress : $0.value.title,
                detail: $0.value.url.siteName)
        }

        let routine =
            sources.offersRoutines && soundsLikeRoutine(query)
            ? [CommandBarItem(action: .makeRoutine(query), title: "Make a routine of this", detail: "Routine")] : []

        switch mode {
        case .commands:
            let typed = destinations.map { CommandBarItem(action: .go($0), title: query, detail: $0.kind.title) }
            let rest =
                query.isEmpty ? [] : Array(tabs.prefix(5)) + bookmarks.prefix(3) + pages.prefix(3) + chats.prefix(3) + typed
            return Array((routine + actions + rest).prefix(limit))
        case .address:
            // Places to go. A command is there once its name is typed.
            let items =
                routine + Array(tabs.prefix(4)) + bookmarks.prefix(2) + pages.prefix(3) + chats.prefix(2)
                + actions.prefix(query.isEmpty ? 0 : 2)
            return Array(items.prefix(visible))
        }
    }

    /// "Every weekday at 9 …", "Tell me when … changes". Only a hint, so a few plain words are enough.
    static func soundsLikeRoutine(_ text: String) -> Bool {
        let words = split(plain(text))
        guard words.count > 3 else { return false }
        let times: Set = [
            "minute", "minutes", "hour", "hours", "day", "days", "week", "weeks", "weekday", "weekdays", "morning", "evening",
            "night", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday", "month",
        ]
        if !Set(words).isDisjoint(with: ["daily", "hourly", "weekly"]) { return true }
        if let every = words.firstIndex(where: { $0 == "every" || $0 == "each" }) {
            return words[every...].dropFirst().prefix(3).contains(where: times.contains)
        }
        return !Set(words).isDisjoint(with: ["when", "whenever", "once"])
            && !Set(words).isDisjoint(with: ["changes", "changed", "appears"])
            && !Set(words).isDisjoint(with: ["tell", "check", "watch", "notify", "alert", "me"])
    }

    /// The bookmarks that fit, the best first. There can be thousands, so this runs beside the main thread.
    public static func bookmarks(for query: String, in all: [Bookmarks.Found], limit: Int = 10) -> [Bookmarks.Found] {
        var seen: Set<URL> = []
        // The same page can be in two folders. The bar lists it once.
        return ranked(all, query: query) { [$0.bookmark.title, $0.folder, $0.bookmark.url?.shortAddress ?? ""] }.lazy.map(\.value)
            .filter { $0.bookmark.url.map { seen.insert($0).inserted } ?? false }.prefix(limit).map { $0 }
    }

    private static func ranked<T>(
        _ values: [T], query: String, used: (T) -> Double = { _ in 0 }, text: (T) -> [String]
    ) -> [(value: T, score: Int)] {
        let found = values.compactMap { value -> (value: T, score: Int, used: Double)? in
            // The first text is the title. A match in it counts more than one in the words beside it.
            let scores = text(value).enumerated().compactMap { index, text in score(text, query).map { $0 * 2 - min(index, 1) } }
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
    static func score(_ text: String, _ query: String) -> Int? {
        let text = plain(text), query = plain(query)
        if query.isEmpty { return 1 }
        if text.hasPrefix(query) { return 7 }
        let words = split(text), asked = split(query)
        if words.contains(where: { $0.hasPrefix(query) }) { return 6 }
        if asked.count > 1, asked.allSatisfy({ part in words.contains { $0.hasPrefix(part) } }) { return 5 }
        if query.count > 1, !query.contains(" "), String(words.compactMap(\.first)).hasPrefix(query) { return 4 }
        if text.contains(query) { return 3 }
        guard !asked.isEmpty, asked.contains(where: { $0.count >= 4 }) else { return nil }
        let fits = asked.allSatisfy { part in
            words.contains { word in
                if word.hasPrefix(part) { return true }
                let allowed = part.count >= 8 ? 2 : part.count >= 4 ? 1 : 0
                // The word may still be unfinished, so only as much of it is compared as was typed.
                return allowed > 0
                    && (-1...1).contains { typos(part, String(word.prefix(max(0, part.count + $0)))) <= allowed }
            }
        }
        return fits ? 2 : nil
    }

    private static func plain(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func split(_ text: String) -> [String] {
        text.split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    /// Letters that are missing, extra, wrong or swapped with their neighbour.
    static func typos(_ a: String, _ b: String) -> Int {
        let a = Array(a), b = Array(b)
        guard !a.isEmpty, !b.isEmpty else { return max(a.count, b.count) }
        var rows = [[Int]](repeating: [Int](repeating: 0, count: b.count + 1), count: a.count + 1)
        for i in 0...a.count { rows[i][0] = i }
        for j in 0...b.count { rows[0][j] = j }
        for i in 1...a.count {
            for j in 1...b.count {
                let cost = a[i - 1] == b[j - 1] ? 0 : 1
                rows[i][j] = min(rows[i - 1][j] + 1, rows[i][j - 1] + 1, rows[i - 1][j - 1] + cost)
                if i > 1, j > 1, a[i - 1] == b[j - 2], a[i - 2] == b[j - 1] {
                    rows[i][j] = min(rows[i][j], rows[i - 2][j - 2] + 1)
                }
            }
        }
        return rows[a.count][b.count]
    }
}
