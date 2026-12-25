import Foundation

/// Where a Quick Link leads for what was typed.
public struct QuickLinkMatch: Hashable, Sendable {
    public var link: QuickLink.ID
    /// What it opens, such as "PROJ-300 · Jira".
    public var title: String
    public var url: URL
    /// Return opens it. Others are only offered in the list.
    public var isSure: Bool

    public init(link: QuickLink.ID, title: String, url: URL, isSure: Bool) {
        (self.link, self.title, self.url, self.isSure) = (link, title, url, isSure)
    }
}

/// The Quick Links of a profile, and how it learns. Simple rules on this Mac, without AI.
public struct QuickLinkBook: Equatable, Sendable, Codable {
    public private(set) var links: [QuickLink] = []
    /// Addresses somebody typed or changed by hand, to see what they do again and again.
    private var trail: [Step] = []
    /// Learned ones that were removed stay away.
    private var removed: Set<String> = []
    /// Sites where a suggestion was refused.
    private var refused: Set<String> = []
    /// Waits until it is answered.
    private var found: QuickLink?
    private var answered: Date?
    public var suggests = true { didSet { if !suggests { (trail, found) = ([], nil) } } }

    private struct Step: Equatable, Codable {
        var url: URL
        var at: Date
    }

    static let week: TimeInterval = 7 * 86400
    static let changes = 3

    public init() {}

    private enum CodingKeys: CodingKey { case links, trail, removed, refused, found, answered, suggests }

    private struct Checked: Decodable {
        let link: QuickLink?
        init(from decoder: any Decoder) throws { link = try? QuickLink(from: decoder) }
    }

    public init(from decoder: any Decoder) throws {
        let file = try decoder.container(keyedBy: CodingKeys.self)
        // One that is broken takes none of the others with it.
        links = ((try? file.decode([Checked].self, forKey: .links)) ?? []).compactMap(\.link)
        trail = (try? file.decode([Step].self, forKey: .trail)) ?? []
        removed = (try? file.decode(Set<String>.self, forKey: .removed)) ?? []
        refused = (try? file.decode(Set<String>.self, forKey: .refused)) ?? []
        found = try? file.decode(QuickLink.self, forKey: .found)
        answered = try? file.decode(Date.self, forKey: .answered)
        suggests = (try? file.decode(Bool.self, forKey: .suggests)) ?? true
    }

    public subscript(id: QuickLink.ID) -> QuickLink? { links.first { $0.id == id } }

    // MARK: What was typed

    /// The best first. This runs with every letter.
    /// - Parameter page: The page in view. "#380" is about its site.
    public func matches(_ text: String, on page: URL? = nil, at now: Date = .now, in calendar: Calendar = .current)
        -> [QuickLinkMatch]
    {
        guard !links.isEmpty, text.utf8.count <= 200 else { return [] }
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return [] }
        let words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        var sure: [(QuickLinkMatch, Date)] = [], maybe: [(QuickLinkMatch, Date)] = []
        func add(_ link: QuickLink, _ values: [String], isSure: Bool) {
            guard let url = link.url(for: values) else { return }
            let title = values.joined(separator: " ") + " · " + link.name
            let match = QuickLinkMatch(link: link.id, title: title, url: url, isSure: isSure)
            isSure ? sure.append((match, link.used)) : maybe.append((match, link.used))
        }
        let code = words.count == 1 ? QuickLink.code(text) : nil
        let digits = words.count == 1 ? text.hasPrefix("#") ? String(text.dropFirst()) : text : ""
        let isNumber = !digits.isEmpty && digits.allSatisfy { $0.isASCII && $0.isNumber }
        let host = page?.host()?.lowercased()
        for link in links where link.isOn {
            if link.blanks.count == 1 {
                if let code, link.blanks[0].kind == .code {
                    let isKnown = link.codes.contains(code.letters)
                    if isKnown || Self.isCode(code.letters) { add(link, ["\(code.letters)-\(code.number)"], isSure: isKnown) }
                } else if isNumber, link.blanks[0].kind == .number, host != nil, link.host == host {
                    add(link, [digits], isSure: false)
                }
            }
            guard let word = link.word, words.count > 1, words[0].lowercased() == word,
                let values = Self.fill(link, Array(words.dropFirst()), now, calendar)
            else { continue }
            add(link, values, isSure: true)
        }
        // An unknown code is only a guess, so a few are enough.
        func sorted(_ all: [(QuickLinkMatch, Date)]) -> [QuickLinkMatch] { all.sorted { $0.1 > $1.1 }.map(\.0) }
        var seen: Set<URL> = []
        return (sorted(sure) + sorted(maybe).prefix(3)).filter { seen.insert($0.url).inserted }
    }

    /// The words after the short word, one part for each blank.
    private static func fill(_ link: QuickLink, _ words: [String], _ now: Date, _ calendar: Calendar) -> [String]? {
        func value(_ words: ArraySlice<String>, _ blank: QuickLink.Blank) -> String? {
            let text = words.joined(separator: " ")
            switch blank.kind {
            case .date: return QuickLink.date(text, like: blank.example, at: now, in: calendar)
            case .code: return QuickLink.code(text).map { "\($0.letters)-\($0.number)" }
            case .number: return text.hasPrefix("#") ? String(text.dropFirst()) : text
            case .name, .search: return text
            }
        }
        if link.blanks.count == 1 {
            return value(words[...], link.blanks[0]).flatMap { link.url(for: [$0]) == nil ? nil : [$0] }
        }
        guard words.count > 1 else { return nil }
        for cut in 1..<words.count {
            if let first = value(words[..<cut], link.blanks[0]), let second = value(words[cut...], link.blanks[1]),
                link.url(for: [first, second]) != nil
            {
                return [first, second]
            }
        }
        return nil
    }

    /// "PROJ-300 what is still open?" is a question about that page.
    public func question(_ text: String) -> QuickLinkMatch? {
        let words = text.split(maxSplits: 3, whereSeparator: \.isWhitespace)
        guard words.count > 2, let first = words.first else { return nil }
        return matches(String(first)).first { $0.isSure }
    }

    // MARK: Codes

    /// Names of things that only look like the code of a ticket.
    private static let everyday: Set<String> = [
        "AES", "AK", "ANSI", "AR", "ASCII", "BASE", "CD", "CIS", "COP", "COVID", "CVE", "CWE", "DIN", "DVD", "EN", "ES", "FIPS",
        "GPT",
        "HB", "HDMI", "HR", "HTML", "HTTP", "IEC", "IEEE", "ISBN", "ISO", "ISSN", "KB", "LGA", "MD", "MH", "MP", "MPEG", "NIST",
        "PEP",
        "PM", "PS", "PSR", "RFC", "RSA", "RTX", "SARS", "SHA", "SOC", "TLS", "TOP", "USB", "UTC", "UTF", "WWDC", "XP",
    ]

    static func isCode(_ letters: String) -> Bool { !everyday.contains(letters) && letters.contains(where: \.isLetter) }

    /// Remembers the code of a ticket after one visit. The title has to have it too, so a page that says "Not found" or
    /// "Sign in" teaches nothing.
    /// - Returns: True when something changed.
    @discardableResult
    public mutating func learn(_ url: URL, title: String, at now: Date = .now) -> Bool {
        guard let parts = AddressParts(url), !parts.looksSecret, !parts.path.contains(where: { $0.lowercased() == "wiki" }) else {
            return false
        }
        for index in 0..<parts.count {
            guard let code = QuickLink.code(parts.text(index)), Self.isCode(code.letters) else { continue }
            let text = "\(code.letters)-\(code.number)"
            // As a whole word: not "PROJ-12" in "PROJ-120".
            guard Self.contains(title.uppercased(), text) else { continue }
            return keep(
                code.letters, text, parts.template([index], endingAt: index), isPath: index < parts.path.count, title, parts, now)
        }
        return false
    }

    private static func contains(_ title: String, _ code: String) -> Bool {
        var rest = title[...]
        while let place = rest.range(of: code) {
            let before = place.lowerBound == title.startIndex ? nil : title[title.index(before: place.lowerBound)]
            let after = place.upperBound == title.endIndex ? nil : title[place.upperBound]
            if before.map({ !$0.isLetter && !$0.isNumber }) ?? true, after.map({ !$0.isNumber }) ?? true { return true }
            rest = rest[place.upperBound...]
        }
        return false
    }

    private mutating func keep(
        _ letters: String, _ code: String, _ address: String, isPath: Bool, _ title: String, _ parts: AddressParts, _ now: Date
    ) -> Bool {
        if let index = links.firstIndex(where: { $0.address == address }) {
            guard !links[index].codes.contains(letters) else { return false }
            links[index].codes.append(letters)
            return true
        }
        guard !removed.contains(address) else { return false }
        let host = parts.host.split(separator: ":").first.map(String.init) ?? parts.host
        if let index = links.firstIndex(where: { $0.host == host && $0.codes.contains(letters) }) {
            // The same ticket has several addresses. One in the path is its own page, the other a list with it in front.
            guard links[index].origin == .learned, isPath, links[index].address.contains("?") else { return false }
            links.remove(at: index)
        }
        // "[PROJ-120] Tides are late - Jira" ends with the name of the app.
        let last =
            [" - ", " | ", " · ", " — ", " – "].compactMap { title.range(of: $0, options: .backwards)?.upperBound }.max()
            .map { title[$0...].trimmingCharacters(in: .whitespaces) } ?? ""
        let isName = !last.isEmpty && last.count <= 20 && !last.uppercased().contains(letters + "-")
        let name = isName ? last : parts.siteLabel.prefix(1).uppercased() + parts.siteLabel.dropFirst()
        guard
            let new = try? QuickLink(
                id: "learned-" + UUID().uuidString, name: name.isEmpty ? host : name, word: nil, address: address,
                blanks: [.init(.code, code)], origin: .learned, at: now)
        else { return false }
        links.append(new)
        let learned = links.filter { $0.origin == .learned }
        if learned.count > 200, let oldest = learned.min(by: { $0.used < $1.used }) { links.removeAll { $0.id == oldest.id } }
        return true
    }

    // MARK: Changing them

    /// Adds one, or changes the one with the same id.
    public mutating func keep(_ link: QuickLink) {
        if let index = links.firstIndex(where: { $0.id == link.id }) { links[index] = link } else { links.append(link) }
    }

    public mutating func turn(_ id: QuickLink.ID, on isOn: Bool) {
        if let index = links.firstIndex(where: { $0.id == id }) { links[index].isOn = isOn }
    }

    public mutating func remove(_ id: QuickLink.ID) {
        guard let link = self[id] else { return }
        if link.origin == .learned { removed.insert(link.address) }
        links.removeAll { $0.id == id }
    }

    public mutating func use(_ id: QuickLink.ID, at now: Date = .now) {
        if let index = links.firstIndex(where: { $0.id == id }) { links[index].used = now }
    }

    /// - Returns: True when its page was missing twice in a row, once.
    public mutating func arrived(_ id: QuickLink.ID, isMissing: Bool) -> Bool {
        guard let index = links.firstIndex(where: { $0.id == id }) else { return false }
        links[index].failures = isMissing ? links[index].failures + 1 : 0
        return links[index].failures == 2
    }

    /// Short words that are used already.
    public func words(besides id: QuickLink.ID? = nil) -> Set<String> { Set(links.filter { $0.id != id }.compactMap(\.word)) }

    /// What was learned goes with the history it came from.
    public mutating func forget(since start: Date?) {
        links.removeAll { $0.origin == .learned && $0.made >= start ?? .distantPast }
        trail.removeAll { $0.at >= start ?? .distantPast }
        found = nil
    }

    public mutating func forget(pages urls: [URL]) {
        let gone = Set(urls)
        trail.removeAll { gone.contains($0.url) }
        // It names a page the person wanted to be gone.
        links.removeAll { link in
            link.origin == .learned
                && urls.contains { url in
                    url.host()?.lowercased() == link.host
                        && AddressParts(url).map { parts in
                            (0..<parts.count).contains { parts.text($0) == link.blanks[0].example }
                        } ?? false
                }
        }
        if let example = found?.example, gone.contains(example) { found = nil }
    }

    public mutating func forget(site: String) {
        func isThere(_ host: String) -> Bool { host == site || host.hasSuffix("." + site) }
        links.removeAll { $0.origin == .learned && isThere($0.host) }
        trail.removeAll { isThere($0.url.host()?.lowercased() ?? "") }
        if let link = found, isThere(link.host) { found = nil }
    }

    // MARK: The suggestion

    /// Somebody typed, changed or pasted this address, or searched a site for something. Links they clicked do not count.
    /// - Returns: True when something changed.
    @discardableResult
    public mutating func changedByHand(_ url: URL, at now: Date = .now) -> Bool {
        guard suggests, url.searchWords == nil, let parts = AddressParts(url), !parts.looksSecret, parts.count > 0,
            !refused.contains(parts.host)
        else { return false }
        trail.removeAll { now.timeIntervalSince($0.at) > Self.week || $0.url == url }
        trail.append(Step(url: url, at: now))
        if trail.count > 100 { trail.removeFirst(trail.count - 100) }
        if found == nil, let new = Self.pattern(in: trail.map(\.url), taken: words(), at: now),
            !links.contains(where: { link in link.values(in: url) != nil })
        {
            found = new
        }
        return true
    }

    /// At most one a day, and none for a site where one was refused.
    public func suggestion(at now: Date = .now, in calendar: Calendar = .current) -> QuickLink? {
        guard suggests, let found, answered.map({ !calendar.isDate($0, inSameDayAs: now) }) ?? true else { return nil }
        return found
    }

    public mutating func add(_ suggestion: QuickLink, at now: Date = .now) {
        keep(suggestion)
        (found, answered) = (nil, now)
    }

    public mutating func refuse(_ suggestion: QuickLink, at now: Date = .now) {
        if let host = suggestion.example.flatMap(AddressParts.init)?.host {
            refused.insert(host)
            trail.removeAll { AddressParts($0.url)?.host == host }
        }
        (found, answered) = (nil, now)
    }

    /// Compares the newest address with the others of the same shape. When all is equal but one or two parts, those are
    /// the blanks.
    static func pattern(in urls: [URL], taken: Set<String> = [], at now: Date = .now) -> QuickLink? {
        guard let url = urls.last, let newest = AddressParts(url) else { return nil }
        let alike = urls.compactMap(AddressParts.init).filter { $0.shape == newest.shape }
        guard alike.count >= changes else { return nil }
        let places = 0..<newest.count
        func link(_ blanks: [Int]) -> QuickLink? {
            let same = alike.filter { other in places.allSatisfy { blanks.contains($0) || other.text($0) == newest.text($0) } }
            guard Set(same.map { parts in blanks.map(parts.text) }).count >= changes else { return nil }
            for blank in blanks {
                let values = same.map { $0.text(blank) }
                // Both have to change, or it is a pattern with one blank.
                guard Set(values).count > 1, let kind = QuickLink.kind(of: values, key: newest.key(blank)) else { return nil }
                // A name right behind the site can be anything there.
                if kind == .name, blank < newest.path.count,
                    blank == 0 || blanks.count > 1 && !blanks.contains(where: { $0 > blank })
                {
                    return nil
                }
                // Codes are learned by themselves.
                if kind == .code, blanks.count == 1 { return nil }
            }
            let (name, word) = QuickLink.names(for: url, blanks: blanks, taken: taken)
            return try? QuickLink(from: url, blanks: blanks, name: name, word: word, at: now)
        }
        for index in places { if let found = link([index]) { return found } }
        for first in places {
            for second in places where second > first {
                // Two names could be any two pages of a site. A number, a date or a search makes it one.
                let kinds = [first, second].map { QuickLink.kind(of: [newest.text($0)], key: newest.key($0)) }
                if kinds != [.name, .name], let found = link([first, second]) { return found }
            }
        }
        return nil
    }
}

extension QuickLink {
    /// The row that offers it.
    public var offer: String {
        let what = blanks.count > 1 ? say("Open \(name.lowercased()) with two words?") : question(about: blanks[0].kind)
        return say("\(what) Type “\(usage)” next time")
    }

    private func question(about kind: Kind) -> String {
        switch kind {
        case .number: say("Open \(name.lowercased()) by number?")
        case .code: say("Open \(name.lowercased()) by code?")
        case .name: say("Open \(name.lowercased()) by name?")
        case .date: say("Open \(name.lowercased()) by date?")
        case .search: say("Search \(host) from here?")
        }
    }
}
