import Foundation

/// An address with one or two blanks. What is typed fills them, so "PROJ-300" opens that ticket.
public struct QuickLink: Hashable, Sendable, Identifiable, Codable {
    public enum Kind: String, Sendable, Codable, CaseIterable { case code, number, name, search, date }
    public enum Origin: String, Sendable, Codable { case learned, own, ai }

    public struct Blank: Hashable, Sendable, Codable {
        public var kind: Kind
        /// What stood there, as it would be typed.
        public var example: String

        public init(_ kind: Kind, _ example: String) { (self.kind, self.example) = (kind, example) }
    }

    public let id: String
    public private(set) var name: String
    /// Typed first, such as "order" in "order 5734". A learned one has none.
    public private(set) var word: String?
    /// With `{1}` and `{2}` where the blanks are.
    public private(set) var address: String
    public private(set) var blanks: [Blank]
    public let origin: Origin
    /// The letters before the minus that were seen there. No others count.
    public internal(set) var codes: [String]
    public var isOn = true
    public internal(set) var made: Date
    public internal(set) var used: Date
    /// How often in a row its page was not there any more.
    public internal(set) var failures = 0

    public enum Problem: Error, Equatable {
        case name, word, taken, address, blanks, example

        public var words: String {
            switch self {
            case .name: say("Give it a name.")
            case .word: say("The short word is one word of letters, such as order.")
            case .taken: say("Another Quick Link has this short word.")
            case .address: say("Quick Links work with https addresses only.")
            case .blanks: say("Choose one or two parts that change.")
            case .example: say("What stands there does not fit its kind.")
            }
        }
    }

    public init(
        id: String = "own-" + UUID().uuidString, name: String, word: String?, address: String, blanks: [Blank],
        origin: Origin = .own, codes: [String] = [], at now: Date = .now
    ) throws(Problem) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.count <= 60 else { throw .name }
        let word = word.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }.flatMap { $0.isEmpty ? nil : $0 }
        guard word.map(Self.isWord) ?? (blanks.count == 1 && (blanks[0].kind == .code || blanks[0].kind == .number)) else {
            throw .word
        }
        (self.id, self.name, self.word, self.address) = (id, name, word, address)
        (self.blanks, self.origin, self.codes, self.made, self.used) = (blanks, origin, codes, now, now)
        guard address.hasPrefix("https://"), address.count <= 2000 else { throw .address }
        let rest = address.dropFirst("https://".count), site = rest.prefix { !"/?#".contains($0) }
        guard !site.isEmpty, !site.contains(where: { "{}@%\\ ".contains($0) }), site.count < rest.count else { throw .address }
        guard (1...2).contains(blanks.count),
            blanks.indices.allSatisfy({ address.components(separatedBy: "{\($0 + 1)}").count == 2 }),
            address.filter({ $0 == "{" || $0 == "}" }).count == blanks.count * 2
        else { throw .blanks }
        guard Self.url(address, blanks, blanks.map(\.example)) != nil else { throw .example }
        for (blank, example) in zip(blanks, blanks.map(\.example)) where blank.kind == .code {
            let letters = Self.code(example)!.letters
            if !self.codes.contains(letters) { self.codes.append(letters) }
        }
    }

    private enum CodingKeys: CodingKey { case id, name, word, address, blanks, origin, codes, isOn, made, used, failures }

    /// A file can be changed by anybody, so it is checked again.
    public init(from decoder: any Decoder) throws {
        let file = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            id: file.decode(String.self, forKey: .id), name: file.decode(String.self, forKey: .name),
            word: file.decodeIfPresent(String.self, forKey: .word), address: file.decode(String.self, forKey: .address),
            blanks: file.decode([Blank].self, forKey: .blanks), origin: file.decode(Origin.self, forKey: .origin),
            codes: file.decode([String].self, forKey: .codes), at: file.decode(Date.self, forKey: .made))
        isOn = try file.decode(Bool.self, forKey: .isOn)
        used = try file.decode(Date.self, forKey: .used)
        failures = try file.decodeIfPresent(Int.self, forKey: .failures) ?? 0
    }

    public var host: String { URL(string: address.prefix { $0 != "{" && $0 != "?" }.description)?.host()?.lowercased() ?? "" }
    public var example: URL? { url(for: blanks.map(\.example)) }

    /// How it is typed, such as "order 5734".
    public var usage: String { ((word.map { [$0] } ?? []) + blanks.map(\.example)).joined(separator: " ") }

    static func isWord(_ word: String) -> Bool {
        (1...24).contains(word.count) && word.allSatisfy { $0.isLetter || $0.isNumber } && word.contains(where: \.isLetter)
    }

    // MARK: Filling the blanks

    /// Nil when something does not fit. The result is always on the same site.
    public func url(for values: [String]) -> URL? { Self.url(address, blanks, values) }

    private static func url(_ address: String, _ blanks: [Blank], _ values: [String]) -> URL? {
        guard values.count == blanks.count else { return nil }
        var filled = address
        for (index, blank) in blanks.enumerated() {
            guard let hole = filled.range(of: "{\(index + 1)}") else { return nil }
            let isPath = !filled[..<hole.lowerBound].contains("?")
            guard let text = written(values[index], blank, inPath: isPath) else { return nil }
            filled.replaceSubrange(hole, with: text)
        }
        // Whatever was typed, it stays on this site and at this depth.
        let blank = address.replacingOccurrences(of: "{1}", with: "x").replacingOccurrences(of: "{2}", with: "x")
        guard let url = URL(string: filled), let known = URL(string: blank), url.scheme == "https", url.host() == known.host(),
            url.port == known.port, url.user() == nil, url.password() == nil
        else { return nil }
        return url
    }

    /// The value as it stands in the address, or nil when it is not of this kind.
    private static func written(_ text: String, _ blank: Blank, inPath: Bool) -> String? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.count <= 200,
            !text.unicodeScalars.contains(where: { $0.properties.generalCategory == .control })
        else { return nil }
        switch blank.kind {
        case .code: return code(text).map { "\($0.letters)-\($0.number)" }
        case .number:
            let digits = text.hasPrefix("#") ? String(text.dropFirst()) : text
            return digits.count <= 12 && !digits.isEmpty && digits.allSatisfy { $0.isASCII && $0.isNumber } ? digits : nil
        case .date:
            guard let format = dateFormat(of: blank.example), dateFormat(of: text) == format else { return nil }
            return text
        case .name, .search:
            // "..", "/" and "\" would lead to another place of the site.
            guard !inPath || text != "." && text != ".." && !text.contains("/") && !text.contains("\\") else { return nil }
            if blank.kind == .name, text.contains(where: \.isWhitespace) { return nil }
            return text.addingPercentEncoding(withAllowedCharacters: free)
        }
    }

    private static let free = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")

    /// "PROJ-120", also typed in small letters.
    static func code(_ text: String) -> (letters: String, number: String)? {
        let parts = text.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 2, (2...10).contains(parts[0].count), (1...7).contains(parts[1].count),
            parts[0].allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") }), parts[0].first?.isLetter == true,
            parts[1].allSatisfy({ $0.isASCII && $0.isNumber })
        else { return nil }
        return (parts[0].uppercased(), String(parts[1]))
    }

    // MARK: Dates

    /// How a date is written there. Only with the year first, because others can be read in two ways.
    static func dateFormat(of text: String) -> String? {
        let digits = text.split(whereSeparator: { "-/._".contains($0) }).map(String.init)
        guard digits.allSatisfy({ $0.allSatisfy { $0.isASCII && $0.isNumber } }) else { return nil }
        let marks = text.filter { !$0.isNumber }
        let parts: [Int], format: String
        if marks.isEmpty, text.count == 8 {
            parts = [text.prefix(4), text.dropFirst(4).prefix(2), text.suffix(2)].compactMap { Int($0) }
            format = "%04d%02d%02d"
        } else if marks.count == 2, marks.first == marks.last, digits.map(\.count) == [4, 2, 2] {
            parts = digits.compactMap(Int.init)
            format = "%04d\(marks.first!)%02d\(marks.first!)%02d"
        } else {
            return nil
        }
        return (1900...2200).contains(parts[0]) && (1...12).contains(parts[1]) && (1...31).contains(parts[2]) ? format : nil
    }

    private static let days: [String: Int] = [
        "today": 0, "yesterday": -1, "tomorrow": 1, "hari ini": 0, "kemarin": -1, "besok": 1,
    ]
    private static let months = [
        ["jan"], ["feb"], ["mar"], ["apr"], ["may", "mei"], ["jun"], ["jul"], ["aug", "agu"], ["sep"], ["oct", "okt"], ["nov"],
        ["dec", "des"],
    ]

    /// "yesterday", "2026-12-24" and "24 Dec" in the way the address has it.
    static func date(_ text: String, like example: String, at now: Date, in calendar: Calendar) -> String? {
        guard let format = dateFormat(of: example) else { return nil }
        let text = text.lowercased()
        var year = calendar.component(.year, from: now), month = 0, day = 0
        if let offset = days[text], let date = calendar.date(byAdding: .day, value: offset, to: now) {
            (year, month) = (calendar.component(.year, from: date), calendar.component(.month, from: date))
            day = calendar.component(.day, from: date)
        } else if dateFormat(of: text) != nil {
            let digits = text.filter(\.isNumber)
            (year, month) = (Int(digits.prefix(4))!, Int(digits.dropFirst(4).prefix(2))!)
            day = Int(digits.suffix(2))!
        } else {
            let words = text.split(separator: " ").map(String.init)
            guard (2...3).contains(words.count), let number = Int(words[0]), words[1].count >= 3,
                let place = months.firstIndex(where: { $0.contains(String(words[1].prefix(3))) })
            else { return nil }
            (day, month) = (number, place + 1)
            if words.count == 3 {
                guard words[2].count == 4, let said = Int(words[2]) else { return nil }
                year = said
            }
        }
        // There is no 30 February.
        let asked = DateComponents(year: year, month: month, day: day)
        guard asked.isValidDate(in: calendar) else { return nil }
        return String(format: format, year, month, day)
    }

    // MARK: Is it one of these?

    /// What stands in the blanks of this address. Nil when it does not follow the pattern.
    public func values(in url: URL) -> [String]? {
        guard let parts = AddressParts(url), let mine = example.flatMap(AddressParts.init), parts.shape == mine.shape else {
            return nil
        }
        let places = (0..<mine.count).filter { !Self.same(mine, parts, $0) || isBlank($0, mine) }
        guard places.count == blanks.count else { return nil }
        let values = places.map(parts.text)
        // The strongest proof: filled in again, it leads to the same address.
        guard let again = self.url(for: values).flatMap(AddressParts.init),
            (0..<parts.count).allSatisfy({ again.text($0) == parts.text($0) })
        else { return nil }
        return values
    }

    private static func same(_ a: AddressParts, _ b: AddressParts, _ index: Int) -> Bool { a.text(index) == b.text(index) }
    private func isBlank(_ index: Int, _ parts: AddressParts) -> Bool {
        // The pattern itself, cut in the same way.
        let raw = address.dropFirst("https://".count).split(separator: "?", maxSplits: 1).map(String.init)
        let path = raw[0].split(separator: "/").dropFirst().map(String.init)
        if index < parts.path.count { return path.indices.contains(index) && path[index].hasPrefix("{") }
        guard raw.count > 1 else { return false }
        let items = raw[1].split(separator: "&").map(String.init), place = index - parts.path.count
        return items.indices.contains(place) && items[place].contains("={")
    }

    // MARK: Making one

    /// From an address in which some parts were marked.
    public init(
        id: String = "own-" + UUID().uuidString, from url: URL, blanks marked: [Int], name: String, word: String?,
        origin: Origin = .own, codes: [String] = [], at now: Date = .now
    ) throws(Problem) {
        guard let parts = AddressParts(url) else { throw .address }
        let marked = marked.filter { (0..<parts.count).contains($0) }.sorted()
        guard (1...2).contains(marked.count) else { throw .blanks }
        try self.init(
            id: id, name: name, word: word, address: parts.template(marked),
            blanks: marked.map { Blank(Self.kind(of: [parts.text($0)], key: parts.key($0)) ?? .name, parts.text($0)) },
            origin: origin, codes: codes, at: now)
    }

    /// From several addresses of one site that differ in one or two parts, or from one with a part that probably changes.
    /// It leads to each of them, or there is none.
    public init(from urls: [URL], name: String, word: String?, origin: Origin, at now: Date = .now) throws(Problem) {
        guard let url = urls.first, let first = AddressParts(url), !first.looksSecret else { throw .address }
        let others = urls.dropFirst().compactMap(AddressParts.init)
        guard others.count == urls.count - 1, others.allSatisfy({ $0.shape == first.shape && !$0.looksSecret }) else {
            throw .address
        }
        let differ = (0..<first.count).filter { index in others.contains { $0.text(index) != first.text(index) } }
        try self.init(
            from: url, blanks: differ.isEmpty ? Self.likelyBlanks(in: url) : differ, name: name, word: word, origin: origin,
            at: now)
        let link = self
        guard urls.allSatisfy({ link.values(in: $0) != nil }) else { throw .example }
    }

    /// Which parts of its example are the blanks.
    public var marked: [Int] {
        guard let parts = example.flatMap(AddressParts.init) else { return [] }
        return (0..<parts.count).filter { isBlank($0, parts) }
    }

    static let searchKeys: Set<String> = [
        "q", "query", "search", "s", "k", "keyword", "keywords", "term", "search_query", "searchterm",
    ]

    /// What all of these are. Nil when they have nothing in common that a person would type.
    static func kind(of values: [String], key: String?) -> Kind? {
        if let key, searchKeys.contains(key.lowercased()) { return .search }
        if values.allSatisfy({ dateFormat(of: $0) != nil }), Set(values.map(dateFormat)).count == 1 { return .date }
        if values.allSatisfy({ (1...12).contains($0.count) && $0.allSatisfy { $0.isASCII && $0.isNumber } }) { return .number }
        if values.allSatisfy({ code($0).map { QuickLinkBook.isCode($0.letters) } ?? false }) { return .code }
        let isName = values.allSatisfy { value in
            value.count <= 30 && value.first?.isLetter == true && !AddressParts.isRandom(value)
                && value.allSatisfy { $0.isLetter || $0.isNumber || "-_.".contains($0) }
                // Longer ones are the titles of articles, which nobody types.
                && value.split(whereSeparator: { "-_".contains($0) }).count <= 2 && !value.contains(".")
        }
        return isName ? .name : nil
    }

    /// Which part probably changes: a code, a number, a date, what was searched for, or the last piece.
    public static func likelyBlanks(in url: URL) -> [Int] {
        guard let parts = AddressParts(url), parts.count > 0 else { return [] }
        let kinds = (0..<parts.count).map { kind(of: [parts.text($0)], key: parts.key($0)) }
        for wanted in [Kind.code, .number, .date, .search] {
            if let index = kinds.lastIndex(of: wanted) { return [index] }
        }
        return parts.path.isEmpty ? [0] : [parts.path.count - 1]
    }

    /// A name and a short word from what stands before the blank, such as "Orders" and "order".
    public static func names(for url: URL, blanks: [Int], taken: Set<String> = []) -> (name: String, word: String) {
        guard let parts = AddressParts(url), let first = blanks.min(), first < parts.count else { return ("", "") }
        let site = parts.siteLabel
        let isSearch = parts.key(first).map { searchKeys.contains($0.lowercased()) } ?? false
        var before = parts.key(first) ?? ""
        if !isSearch, first < parts.path.count { before = first > 0 && !blanks.contains(first - 1) ? parts.text(first - 1) : "" }
        // For two blanks beside each other, what comes after says more: /app/issues/12.
        if blanks.count > 1, let second = blanks.max(), second > first + 1, second < parts.path.count {
            before = parts.text(second - 1)
        }
        var word = before.lowercased().filter { $0.isLetter }
        if word.count > 4, word.hasSuffix("ies") {
            word = word.dropLast(3) + "y"
        } else if word.count > 3, word.hasSuffix("s"), !word.hasSuffix("ss") {
            word.removeLast()
        }
        let label = site.lowercased().filter { $0.isLetter || $0.isNumber }
        let everyday: Set = ["open", "go", "visit", "search", "find", "ask", "id", "page", "p", "view", "item", "show", "index"]
        let name = isSearch || word.count < 2 || everyday.contains(word) ? site : before
        if isSearch || word.count < 2 || everyday.contains(word) { word = label }
        if taken.contains(word) { word = label == word ? word + "2" : label + word }
        return (name.prefix(1).uppercased() + name.dropFirst(), isWord(word) ? word : "link")
    }
}
