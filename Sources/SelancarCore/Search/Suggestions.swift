import Foundation

/// Whether the text of an input came letter by letter from the person. What is pasted, dropped or filled in is not sent
/// anywhere before Return.
public struct TypedText: Equatable, Sendable {
    public enum Hand: Sendable {
        /// A key without Command. With it, the text came from somewhere else.
        case key, other
        /// Nobody can say. One letter at a time counts as typed.
        case unknown
    }

    public private(set) var isTyped = true

    public init() {}

    public mutating func change(from old: String, to new: String, by hand: Hand = .unknown) {
        guard !new.isEmpty else { return isTyped = true }
        // Nobody looks for that much, and comparing it would take time with every letter.
        guard new.utf8.count <= 400 else { return isTyped = false }
        let start = zip(old, new).prefix { $0 == $1 }.count
        let end = zip(old.dropFirst(start).reversed(), new.dropFirst(start).reversed()).prefix { $0 == $1 }.count
        let added = new.count - start - end
        // Something was deleted, and what is left is as good or bad as before.
        guard added > 0 else { return }
        // Some scripts put in a whole word with one key.
        let isByHand = hand == .key && added <= 12 || hand == .unknown && added == 1
        // Nothing of the old text is left.
        if start + end == 0 { isTyped = isByHand } else if !isByHand { isTyped = false }
    }
}

/// What a search engine proposes while somebody types.
public enum Suggestions {
    public static let limit = 5
    /// An answer is a few hundred bytes. Everything else is none.
    public static let largestAnswer = 64 * 1024

    /// Whether these words may go to the search engine before Return. When in doubt, no.
    /// - Parameters:
    ///   - kind: Where Return goes right now.
    ///   - allowsAI: Then half a question may become one for AI, which is nobody else's business.
    public static func mayAsk(_ text: String, kind: Destination.Kind?, allowsAI: Bool) -> Bool {
        let words = text.trimmingCharacters(in: .whitespaces)
        guard kind == .search, 2...100 ~= words.count, !words.contains(where: \.isNewline), words.contains(where: \.isLetter)
        else { return false }
        // A name, an address of a letter, a path or another address, also while it is only half there.
        guard !words.contains(where: { "@\\<>{}|=".contains($0) }), !words.contains("://"), !hasLongNumber(words) else {
            return false
        }
        let parts = words.split(whereSeparator: \.isWhitespace)
        guard !parts.contains(where: { isPrivate(String($0), isAlone: parts.count == 1) }) else { return false }
        return !(allowsAI && EnterRouting.mayBecomeQuestion(words))
    }

    /// Of a phone, a card, an account or a parcel, however it is spaced.
    private static func hasLongNumber(_ text: String) -> Bool {
        var digits = 0
        for letter in text {
            if letter.isNumber { digits += 1 } else if !letter.isWhitespace, !"-.,/()+".contains(letter) { digits = 0 }
            if digits > 5 { return true }
        }
        return false
    }

    private static func isPrivate(_ word: String, isAlone: Bool) -> Bool {
        if word.contains("/") || word.contains(":") { return !word.hasSuffix(":") || isAlone }
        if case .address = AddressInput(word) { return true }
        // "example.c" becomes an address with the next letter.
        if isAlone, word.contains("."), !word.hasSuffix(".") { return true }
        // A password, a key or a code looks like this, and no word does.
        let hasDigit = word.contains(where: \.isNumber), hasLetter = word.contains(where: \.isLetter)
        let signs = word.count { !$0.isLetter && !$0.isNumber && !"-'’.,!?\"".contains($0) }
        return word.count > 7 && hasDigit && hasLetter && (word.count > 11 || signs > 0) || signs > 2
    }

    /// Reads the answer that OpenSearch describes: ["wea", ["weather", …], …].
    /// - Returns: Without what was typed already. Empty for anything else.
    public static func read(_ answer: Data, for words: String) -> [String] {
        guard answer.count <= largestAnswer, let all = try? JSONSerialization.jsonObject(with: answer) as? [Any], all.count > 1,
            let list = all[1] as? [Any]
        else { return [] }
        var seen: Set = [words.lowercased()], found: [String] = []
        for case let text as String in list.prefix(50) {
            // It comes from outside. Signs that turn the direction or hide could make a row look like another one.
            let plain = String(
                String.UnicodeScalarView(
                    text.unicodeScalars.filter {
                        ![.control, .format, .privateUse, .unassigned].contains($0.properties.generalCategory)
                    }
                )
            ).trimmingCharacters(in: .whitespacesAndNewlines)
            guard 1...120 ~= plain.count, seen.insert(plain.lowercased()).inserted else { continue }
            found.append(plain)
            if found.count == limit { break }
        }
        return found
    }

    /// What stays in view until the answer for the new letters is there.
    public static func fitting(_ shown: [String], _ words: String) -> [String] {
        let words = words.lowercased()
        return shown.filter { $0.lowercased().hasPrefix(words) && $0.lowercased() != words }
    }

    /// The rows in view keep their places, and new ones join below them.
    public static func joined(_ shown: [String], _ new: [String]) -> [String] {
        let known = Set(shown.map { $0.lowercased() })
        return Array((shown + new.filter { !known.contains($0.lowercased()) }).prefix(limit))
    }
}
