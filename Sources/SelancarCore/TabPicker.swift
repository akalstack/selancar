import Foundation

/// The list of tabs that can go with a question. It has to work for 3 tabs and for 300.
public enum TabPicker {
    public struct Row: Identifiable, Equatable, Sendable {
        public let id: TabID
        public var title: String
        public var address: String
        /// Above the first row of its part. Not while searching: then the best match comes first.
        public var heading: String?
    }

    static let recentLimit = 5

    /// The tab in view, then those used last, then the others in the order of the tab list.
    /// - Parameter recent: Newest first.
    public static func rows(tabs: [BrowserTab], active: TabID?, recent: [TabID], query: String) -> [Row] {
        let pages = tabs.filter { $0.url != nil }
        let byID = Dictionary(uniqueKeysWithValues: pages.map { ($0.id, $0) })
        let current = active.flatMap { byID[$0] }.map { [$0] } ?? []
        // A short list needs no part of its own for what was used last.
        let used =
            pages.count > recentLimit + 2
            ? recent.lazy.filter { $0 != active }.compactMap { byID[$0] }.prefix(recentLimit).map { $0 } : []
        let first = Set((current + used).map(\.id))
        let rest = pages.filter { !first.contains($0.id) }
        let parts = [
            (say("Current tab"), current), (say("Used last"), used), (say("Pinned"), rest.filter(\.isPinned)),
            (current.isEmpty && used.isEmpty ? say("Tabs") : say("Other tabs"), rest.filter { !$0.isPinned }),
        ]
        let query = query.trimmingCharacters(in: .whitespaces)
        guard query.isEmpty else {
            SearchCount.began("tabs")
            return parts.flatMap(\.1).enumerated()
                .compactMap { index, tab -> (Int, Int, Row)? in
                    let row = row(tab)
                    return [row.title, row.address].compactMap { CommandBar.score($0, query) }.max().map { (index, $0, row) }
                }
                .sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0 < $1.0 }
                .map(\.2)
        }
        return parts.flatMap { heading, tabs in
            tabs.enumerated().map { index, tab in row(tab, heading: index == 0 ? heading : nil) }
        }
    }

    private static func row(_ tab: BrowserTab, heading: String? = nil) -> Row {
        Row(id: tab.id, title: tab.displayTitle, address: tab.url?.shortAddress ?? "", heading: heading)
    }
}

/// "@" for a tab or "/" for a skill, and what follows it, while it is typed.
public struct Mention: Equatable, Sendable {
    public enum Kind: Equatable, Sendable { case tab, skill }
    public var kind: Kind
    /// Counted as text views count, in UTF-16.
    public var range: Range<Int>
    public var query: String

    /// - Parameter cursor: Where the text cursor is.
    public init?(in text: String, cursor: Int) {
        let units = Array(text.utf16)
        guard cursor <= units.count, let at = units[..<cursor].lastIndex(where: { $0 == 0x40 || $0 == 0x2F })
        else { return nil }
        // Inside a word an "@" belongs to a mail address, and a "/" to an address or a date.
        guard at == 0 || Self.isSpace(units[at - 1]), !units[at..<cursor].contains(where: Self.isSpace) else { return nil }
        kind = units[at] == 0x40 ? .tab : .skill
        range = at..<cursor
        query = String(decoding: units[(at + 1)..<cursor], as: UTF16.self)
    }

    private static func isSpace(_ unit: UInt16) -> Bool { [0x20, 0x09, 0x0A, 0x0D, 0xA0].contains(unit) }
}

extension URL {
    /// The site and what follows, without the parts nobody reads: "en.wikipedia.org/wiki/Wind_wave".
    public var shortAddress: String {
        guard host() != nil else { return siteName }
        let rest = path(percentEncoded: false)
        return siteName + (rest == "/" ? "" : rest)
    }

    /// The same for two addresses of one page: with or without "www", "http" and a slash at the end.
    public var samePage: String {
        guard let scheme, ["http", "https"].contains(scheme.lowercased()), host() != nil else { return absoluteString }
        var rest = path()
        while rest.hasSuffix("/") { rest.removeLast() }
        return siteName.lowercased() + rest + (query().map { "?" + $0 } ?? "") + (fragment().map { "#" + $0 } ?? "")
    }
}

/// Who can answer. The demo is only for development and tests.
public enum AIProvider: String, CaseIterable, Identifiable, Codable, Sendable {
    case demo, claude, codex, openCode, grokBuild, antigravity, muse, other
    public var id: Self { self }

    public var title: String {
        switch self {
        case .demo: say("Demo")
        case .claude: "Claude"
        case .codex: "Codex"
        case .openCode: "OpenCode"
        case .grokBuild: "Grok Build"
        case .antigravity: "Antigravity"
        case .muse: "Muse"
        case .other: say("Added models")
        }
    }

    /// Where its makers tell how to install it. Nil for one that Selancar gets itself.
    public var installPage: URL? {
        switch self {
        case .claude: URL(string: "https://code.claude.com/docs/en/setup")
        case .codex: URL(string: "https://learn.chatgpt.com/docs/codex/cli")
        case .muse: URL(string: "https://dev.meta.ai/docs/muse-code")
        case .demo, .openCode, .grokBuild, .antigravity, .other: nil
        }
    }

    /// What its makers may do with the chats of a plan, where that is on until the person turns it off.
    public var planNote: String? {
        switch self {
        case .antigravity:
            say("With a personal account, Google may use your chats to improve its products unless you opt out there.")
        case .muse:
            say("With a plan, Meta may train its models with your chats until you turn off Contributor mode in Muse Code.")
        case .demo, .claude, .codex, .openCode, .grokBuild, .other: nil
        }
    }

    /// Whether a second account of it can live in a settings folder of its own.
    public var hasLoginFolders: Bool { ![.grokBuild, .antigravity, .muse].contains(self) }
}
