import Foundation

/// One service a skill can work on. Several addresses of the same service are one, such as those of Outlook.
///
/// Everything here chooses between services and not between sites, so a service can be reached in another way than by its
/// page later on, such as by a connector.
public struct SkillService: Identifiable, Hashable, Sendable {
    public let id: String
    public var name: String
    public var sites: [String]
    /// Where the skill begins there.
    public var start: URL

    /// Asked once, before anything is sent.
    public static func question(_ services: [SkillService]) -> String {
        Set(services.map(\.id)).isSubset(of: ["gmail", "outlook"]) ? "Where is your mail?" : "Where should it work?"
    }

    public func has(_ url: URL?) -> Bool { url.map { SiteName.isInside($0, sites) } == true }
}

extension SkillItem {
    /// In the order the skill names them.
    public var services: [SkillService] {
        var all: [SkillService] = []
        for site in sites {
            let known = ServiceMark.service(ofSite: site), id = known ?? site
            if let place = all.firstIndex(where: { $0.id == id }) {
                all[place].sites.append(site)
            } else if let start = Self.frontPage(site) {
                all.append(SkillService(id: id, name: known.map(ServiceMark.name) ?? site, sites: [site], start: start))
            }
        }
        for place in all.indices {
            if let start = starts.first(where: all[place].has) { all[place].start = start }
        }
        return all
    }

    /// A test server on this Mac has no certificate.
    private static func frontPage(_ site: String) -> URL? {
        let isHere = site == "localhost" || site.hasPrefix("localhost:") || site.hasPrefix("127.0.0.1")
        return URL(string: "\(isHere ? "http" : "https")://\(site)/")
    }
}

/// Where a skill that is made for certain sites does its work. It is known before anything is sent.
public enum SkillPlace: Hashable, Sendable {
    case tab(TabID)
    /// Opened when the message is sent, and not before.
    case opens(URL)
    /// The skill needs each of its sites. The first is opened when none of them is, and AI opens the others.
    case all(tabs: [TabID], opens: URL?)
    /// Nothing says which one is meant.
    case unclear([SkillService])
    /// AI may not open pages, so the person has to.
    case closed([SkillService])

    /// What is known when a skill is chosen.
    public struct Known: Sendable {
        /// By hand, for this message.
        public var chosen: SkillPlace?
        /// The page in view, when AI may see it.
        public var inView: TabID?
        /// Tabs AI may see, the one used last first.
        public var tabs: [(id: TabID, url: URL)]
        /// Those the person added to the message.
        public var added: [TabID]
        /// Services by their ids, the one chosen last first.
        public var chosenBefore: [String]
        /// The one visited last first.
        public var visited: [String]
        public var mayOpen: Bool

        public init(
            chosen: SkillPlace? = nil, inView: TabID? = nil, tabs: [(id: TabID, url: URL)] = [], added: [TabID] = [],
            chosenBefore: [String] = [], visited: [String] = [], mayOpen: Bool = true
        ) {
            (self.chosen, self.inView, self.tabs, self.added) = (chosen, inView, tabs, added)
            (self.chosenBefore, self.visited, self.mayOpen) = (chosenBefore, visited, mayOpen)
        }
    }

    /// The page chosen by hand, the page in view, a tab that was added, the tab used last, the site chosen last time, the
    /// site visited last. When nothing says it, the person is asked. Nil for a skill that works everywhere.
    public static func of(_ skill: SkillItem, _ known: Known) -> SkillPlace? {
        let services = skill.services
        guard let first = services.first else { return nil }
        let fitting = known.tabs.filter { skill.isMade(for: $0.url) }
        if skill.opensAll {
            // One tab for each site, and the page in view before another one of the same site.
            let own = fitting.filter { $0.id == known.inView } + fitting.filter { known.added.contains($0.id) } + fitting
            let tabs = services.compactMap { service in own.first { service.has($0.url) }?.id }
            if tabs.isEmpty, !known.mayOpen { return .closed(services) }
            return .all(tabs: tabs, opens: tabs.isEmpty ? first.start : nil)
        }
        switch known.chosen {
        case .tab(let id) where fitting.contains { $0.id == id }: return .tab(id)
        case .opens(let url) where known.mayOpen && services.contains { $0.start == url }: return .opens(url)
        default: break
        }
        if let id = known.inView, fitting.contains(where: { $0.id == id }) { return .tab(id) }
        if let tab = fitting.first(where: { known.added.contains($0.id) }) ?? fitting.first { return .tab(tab.id) }
        guard known.mayOpen else { return .closed(services) }
        if services.count == 1 { return .opens(first.start) }
        let before = (known.chosenBefore + known.visited).lazy.compactMap { id in services.first { $0.id == id } }.first
        return before.map { .opens($0.start) } ?? .unclear(services)
    }
}

/// Which services the person chose for their skills in one profile. Gmail chosen once counts for every skill for mail.
public struct SkillChoices: Codable, Equatable, Sendable {
    private struct Choice: Codable, Equatable, Sendable {
        var service: String
        var at: Date
    }
    private var choices: [Choice] = []

    public init() {}

    /// The one chosen last first.
    public var services: [String] { choices.map(\.service) }

    public mutating func choose(_ service: String, at now: Date = .now) {
        choices.removeAll { $0.service == service }
        choices.insert(Choice(service: service, at: now), at: 0)
        choices = Array(choices.prefix(100))
    }

    /// With the history of that time. Nil for all of it.
    public mutating func forget(since start: Date?) { choices.removeAll { start == nil || $0.at >= start! } }

    /// With the history of one site.
    public mutating func forget(sites urls: [URL]) {
        choices.removeAll { choice in
            urls.contains { url in choice.service == url.siteName || ServiceMark.service(ofSite: url.siteName) == choice.service }
        }
    }
}

/// Web addresses in the text of a skill that names no sites. They are only suggested, and nothing is set by itself.
public enum SkillHosts {
    public static func suggested(for text: String, sites: [String], most: Int = 6) -> [String] {
        guard sites.isEmpty else { return [] }
        var found: [String] = []
        for match in text.matches(of: /https?:\/\/[^\s<>()\[\]"'`,]+/.ignoresCase()) {
            guard let url = URL(string: String(match.output)), let site = SiteName.of(url.siteName), !found.contains(site) else {
                continue
            }
            found.append(site)
        }
        return Array(found.prefix(most))
    }
}
