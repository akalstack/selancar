import Foundation

/// A skill as lists show it. What it says is only read where somebody looks at it.
public struct SkillItem: Identifiable, Hashable, Sendable {
    public let id: String
    /// What can be typed after "/".
    public var name: String
    public var title: String
    public var about: String
    /// Selancar offers it by itself on these only, and AI cannot leave them while it follows it. Empty means everywhere.
    public var sites: [String]
    /// Where it begins, instead of the front pages of its sites.
    public var starts: [URL]
    /// It needs each of its sites, and not one of them.
    public var opensAll: Bool
    /// It needs no word of the person, so it starts when it is chosen.
    public var startsAtOnce: Bool
    /// By their ids in the Gallery. The skill uses one instead of the page of the same service, when it is ready.
    public var connectors: [String] = []
    /// What it needs a service for, such as "tickets".
    public var roles: [String] = []
    /// Those it cannot do without.
    public var necessary: [String] = []
    /// What the connectors and roles mean on this Mac, see `filled`.
    public internal(set) var needs: [SkillNeed] = []

    public init(
        id: String, name: String, title: String, about: String = "", sites: [String] = [], starts: [URL] = [],
        opensAll: Bool = false, startsAtOnce: Bool = false
    ) {
        (self.id, self.name, self.title, self.about, self.sites) = (id, name, title, about, sites)
        (self.starts, self.opensAll, self.startsAtOnce) = (starts, opensAll, startsAtOnce)
    }

    /// Every site it may work on.
    public var allSites: [String] {
        needs.isEmpty
            ? sites : needs.flatMap(\.services).flatMap(\.sites).reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
    }

    /// It has a place of its own, and is not about whatever page is in view.
    public var hasPlace: Bool { !sites.isEmpty || !needs.isEmpty }

    public func fits(_ url: URL?) -> Bool { !hasPlace || url.map { SiteName.isInside($0, allSites) } == true }

    /// It is made for the site in view, and not for every page.
    public func isMade(for url: URL?) -> Bool { hasPlace && fits(url) }

    /// What Selancar offers by itself: those that fit the page in view, and first those made for it.
    public static func offered(_ all: [SkillItem], on url: URL?) -> [SkillItem] {
        all.filter { $0.isMade(for: url) } + all.filter { !$0.hasPlace }
    }

    /// A row of the list behind "/".
    public struct Row: Identifiable, Equatable, Sendable {
        public let skill: SkillItem
        /// Above the first row of its part. Not while searching: then the best match comes first.
        public var heading: String?
        public var id: String { skill.id }
    }

    static let recentLimit = 3

    /// Every skill, whatever page is in view, because whoever looks for one must find it.
    /// - Parameter recent: The ids of those used last, newest first.
    public static func rows(_ all: [SkillItem], on url: URL?, recent: [String] = [], query: String = "") -> [Row] {
        guard query.trimmingCharacters(in: .whitespaces).isEmpty else {
            return search(all, on: url, query: query).map { Row(skill: $0) }
        }
        let here = all.filter { $0.isMade(for: url) }
        let used = recent.compactMap { id in all.first { $0.id == id && !$0.isMade(for: url) } }.prefix(recentLimit)
        let first = Set((here + used).map(\.id))
        let rest = all.filter { !first.contains($0.id) }.sorted {
            $0.title.localizedStandardCompare($1.title) == .orderedAscending
        }
        return [(say("For this page"), here), (say("Used recently"), Array(used)), (say("All skills"), rest)].flatMap {
            heading, skills in
            skills.enumerated().map { Row(skill: $1, heading: $0 == 0 ? heading : nil) }
        }
    }

    /// The best match first, and of equal ones the one for the page in view.
    public static func search(_ all: [SkillItem], on url: URL? = nil, query: String) -> [SkillItem] {
        let query = query.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return all }
        SearchCount.began("skills")
        return all.enumerated()
            .compactMap { index, skill -> (place: Int, score: Int, skill: SkillItem)? in
                skill.score(query).map { ($0, skill.isMade(for: url)) }.map { (index, $0.0 * 2 + ($0.1 ? 1 : 0), skill) }
            }
            .sorted { $0.score != $1.score ? $0.score > $1.score : $0.place < $1.place }
            .map(\.skill)
    }

    /// What it is called counts most. In what it does and in its sites the letters must be there as they were typed, or
    /// nearly every word would find something in so much text.
    private func score(_ query: String) -> Int? {
        if let name = [title, name].compactMap({ CommandBar.score($0, query) }).max() { return name + 10 }
        return ([about] + sites).compactMap { CommandBar.score($0, query) }.filter { $0 >= 5 }.max()
    }
}

/// All that a skill says, for a card in a chat.
public struct SkillWords: Hashable, Sendable {
    public var title: String
    public var about: String
    public var text: String
    public var sites: [String]
    /// Where it begins and what it does by itself, one thing on each line.
    public var begins: [String]
    public var maker: String
    public var files: [String]

    public init(
        title: String, about: String, text: String, sites: [String] = [], begins: [String] = [], maker: String = "",
        files: [String] = []
    ) {
        (self.title, self.about, self.text) = (title, about, text)
        (self.sites, self.begins, self.maker, self.files) = (sites, begins, maker, files)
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
