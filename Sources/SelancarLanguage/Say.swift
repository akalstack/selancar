import Foundation

/// Everything a person reads or hears goes through here. The English sentence stands where it is used, whole and with
/// its values in it, and is what a translation is found by: `say("Open \(site)?")` is "Open {0}?" in `Languages/`.
/// What only an AI, a page or a log reads stays English and does not come here. See docs/languages.md.
public func say(_ sentence: Sentence) -> String {
    Language.current.words(for: sentence.key).map { sentence.filled($0) } ?? sentence.filled(sentence.key)
}

/// The same for a word that means different things. `meaning` says which one, and stands behind the English word in the
/// language files: `say("Open", meaning: "is open now")` is "Open ‹is open now›".
public func say(_ sentence: Sentence, meaning: String) -> String {
    Language.current.words(for: "\(sentence.key) ‹\(meaning)›").map { sentence.filled($0) }
        ?? sentence.filled(sentence.key)
}

/// The same for a number of things: `say(tabs.count, "Closed 1 tab", "Closed \(tabs.count) tabs")`. Both are whole
/// sentences, because the rest of one can change with the number too. A language file finds them by the second.
public func say(_ number: Int, _ one: Sentence, _ many: Sentence) -> String {
    let language = Language.current
    if let words = language.words(for: many.key, number: number) { return many.filled(words) }
    return number == 1 ? one.filled(one.key) : many.filled(many.key)
}

/// "Monday, Tuesday and Friday"
public func say(all: [String]) -> String {
    all.formatted(.list(type: .and).locale(Language.current.locale))
}

/// "Bali, Lombok or Flores"
public func say(oneOf all: [String]) -> String {
    all.formatted(.list(type: .or).locale(Language.current.locale))
}

/// An English sentence with its blanks numbered from 0, and what goes into them.
public struct Sentence: ExpressibleByStringInterpolation, Sendable {
    public struct Parts: StringInterpolationProtocol, Sendable {
        var key: String
        var values: [String] = []

        public init(literalCapacity: Int, interpolationCount: Int) {
            key = ""
            key.reserveCapacity(literalCapacity + interpolationCount * 3)
        }

        public mutating func appendLiteral(_ literal: String) { key += literal }

        public mutating func appendInterpolation(_ value: some StringProtocol) { add(String(value)) }

        /// Years and ports are numbers too, so only the large ones get their marks.
        public mutating func appendInterpolation(_ value: some BinaryInteger) {
            add(value.magnitude < 10_000 ? String(value) : Int(value).formatted(.number.locale(Language.current.locale)))
        }

        private mutating func add(_ value: String) {
            key += "{\(values.count)}"
            values.append(value)
        }
    }

    let key: String
    let values: [String]

    public init(stringLiteral value: String) { (key, values) = (value, []) }

    public init(stringInterpolation parts: Parts) { (key, values) = (parts.key, parts.values) }

    /// Puts the values into the blanks. Whatever a value holds stays as it is, also when it looks like a blank.
    func filled(_ text: String) -> String {
        if values.isEmpty { return text }
        var out = ""
        var rest = text[...]
        while let start = rest.firstIndex(of: "{") {
            let after = rest.index(after: start)
            guard let end = rest[after...].firstIndex(of: "}") else { break }
            if let number = Int(rest[after..<end]), values.indices.contains(number) {
                out += rest[..<start]
                out += values[number]
                rest = rest[rest.index(after: end)...]
            } else {
                out += rest[...start]
                rest = rest[after...]
            }
        }
        return out + rest
    }
}

/// Other words people type to find something: the English ones and those of every language of the app, because people
/// mix them.
public func say(search words: String) -> String {
    ([words] + Languages.otherNames(of: words)).joined(separator: " ")
}
