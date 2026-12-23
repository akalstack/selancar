import Foundation

/// A skill as lists show it. What it says is only read where somebody looks at it.
public struct SkillItem: Identifiable, Hashable, Sendable {
    public let id: String
    /// What can be typed after "/".
    public var name: String
    public var title: String
    public var about: String
    /// It is offered on these only, and AI cannot leave them while it follows it. Empty means everywhere.
    public var sites: [String]

    public init(id: String, name: String, title: String, about: String = "", sites: [String] = []) {
        (self.id, self.name, self.title, self.about, self.sites) = (id, name, title, about, sites)
    }

    public func fits(_ url: URL?) -> Bool { sites.isEmpty || url.map { SiteName.isInside($0, sites) } == true }

    /// The best match first. Without a word, those made for the site in view come first, then the others by name.
    public static func list(_ all: [SkillItem], on url: URL?, query: String = "") -> [SkillItem] {
        let fitting = all.filter { $0.fits(url) }
        let query = query.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return fitting.filter { !$0.sites.isEmpty } + fitting.filter(\.sites.isEmpty) }
        SearchCount.began("skills")
        return fitting.enumerated()
            .compactMap { index, skill -> (Int, Int, SkillItem)? in
                [skill.title, skill.name].compactMap { CommandBar.score($0, query) }.max().map { (index, $0, skill) }
            }
            .sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0 < $1.0 }
            .map(\.2)
    }
}

/// All that a skill says, for a card in a chat.
public struct SkillWords: Hashable, Sendable {
    public var title: String
    public var about: String
    public var text: String
    public var sites: [String]
    public var maker: String
    public var files: [String]

    public init(title: String, about: String, text: String, sites: [String] = [], maker: String = "", files: [String] = []) {
        (self.title, self.about, self.text) = (title, about, text)
        (self.sites, self.maker, self.files) = (sites, maker, files)
    }
}

/// Two texts beside each other, line by line.
public enum TextCompare {
    public struct Row: Equatable, Sendable {
        /// Nil where the other side has a line more.
        public var old: String?
        public var new: String?
        public var isSame: Bool { old == new }
    }

    public static func rows(_ old: String, _ new: String) -> [Row] {
        let (a, b) = (lines(old), lines(new))
        // Comparing takes long for thousands of lines, and nobody reads that beside each other.
        guard a.count * b.count < 4_000_000 else { return pairs(a[...], b[...]) }
        let change = b.difference(from: a)
        let gone = Set(change.removals.map(\.place)), added = Set(change.insertions.map(\.place))
        var rows: [Row] = []
        var (i, j) = (0, 0)
        while i < a.count || j < b.count {
            let (fromOld, fromNew) = (i, j)
            while i < a.count, gone.contains(i) { i += 1 }
            while j < b.count, added.contains(j) { j += 1 }
            rows += pairs(a[fromOld..<i], b[fromNew..<j])
            guard i < a.count, j < b.count else { continue }
            rows.append(Row(old: a[i], new: b[j]))
            (i, j) = (i + 1, j + 1)
        }
        return rows
    }

    private static func lines(_ text: String) -> [String] {
        text.isEmpty ? [] : text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    }

    private static func pairs(_ old: ArraySlice<String>, _ new: ArraySlice<String>) -> [Row] {
        (0..<max(old.count, new.count)).map {
            Row(old: old.dropFirst($0).first, new: new.dropFirst($0).first)
        }
    }
}

extension CollectionDifference.Change {
    fileprivate var place: Int {
        switch self {
        case .insert(let offset, _, _), .remove(let offset, _, _): offset
        }
    }
}
