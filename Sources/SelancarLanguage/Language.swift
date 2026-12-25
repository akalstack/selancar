import Foundation

/// One language of the app: a file in `Languages/`. English has none, because its sentences stand in the code.
public struct Language: Sendable {
    /// As macOS writes it, "id".
    public let code: String
    /// In the language itself, "Bahasa Indonesia".
    public let name: String
    /// For dates, numbers and lists: this language, and the region that is chosen in macOS.
    public let locale: Locale
    private let texts: [String: Text]
    private let plural: Plural

    enum Text: Decodable, Sendable {
        case same(String)
        /// By the form of the number: "one", "few", "many", "other".
        case counted([String: String])

        init(from decoder: Decoder) throws {
            let value = try decoder.singleValueContainer()
            if let text = try? value.decode(String.self) {
                self = .same(text)
            } else {
                self = .counted(try value.decode([String: String].self))
            }
        }
    }

    /// How a language counts. A new one that counts in another way gets a case here and in `core/src/language.rs`.
    enum Plural: String, Decodable, Sendable {
        case none
        case one
        case zeroOne = "zero-one"
        case fewMany = "few-many"

        func form(_ number: Int) -> String {
            let (ones, tens) = (abs(number) % 10, abs(number) % 100)
            return switch self {
            case .none: "other"
            case .one: number == 1 ? "one" : "other"
            case .zeroOne: number == 0 || number == 1 ? "one" : "other"
            case .fewMany:
                ones == 1 && tens != 11 ? "one" : (2...4).contains(ones) && !(12...14).contains(tens) ? "few" : "many"
            }
        }
    }

    private struct File: Decodable {
        let name: String
        let plural: Plural
        let texts: [String: Text]
    }

    public static let english = Language(code: "en", name: "English", texts: [:], plural: .one)

    /// Chosen once, before the first window: a text that was made stays as it is until Selancar starts again.
    public nonisolated(unsafe) static var current = english

    /// - Parameter region: Whose way to write dates and numbers. Fixed, so that a test finds the same on every Mac; the
    ///   app takes the one of macOS.
    init(code: String, name: String, texts: [String: Text], plural: Plural, region: Locale = Locale(identifier: "en_US")) {
        (self.code, self.name, self.texts, self.plural) = (code, name, texts, plural)
        var parts = Locale.Components(locale: region)
        parts.languageComponents = .init(identifier: code)
        // It belongs to the language that was just taken out.
        parts.region = region.region
        locale = Locale(components: parts)
    }

    public init(code: String, file: Data) throws {
        let read = try JSONDecoder().decode(File.self, from: file)
        self.init(code: code, name: read.name, texts: read.texts, plural: read.plural)
    }

    /// The same, with dates and numbers as the person has them in macOS.
    func following(_ region: Locale) -> Language {
        Language(code: code, name: name, texts: texts, plural: plural, region: region)
    }

    func words(for key: String) -> String? {
        guard !texts.isEmpty, case .same(let words) = texts[key] else { return nil }
        return words
    }

    func words(for key: String, number: Int) -> String? {
        guard !texts.isEmpty, let text = texts[key] else { return nil }
        return switch text {
        case .same(let words): words
        case .counted(let forms): forms[plural.form(number)] ?? forms["other"]
        }
    }

    /// From the words of this language to the English ones.
    var sameWords: [String: String] {
        var words: [String: String] = [:]
        for case (let english, .same(let own)) in texts { words[own] = english }
        return words
    }

    /// The words that belong to an English text without blanks, for finding something by its name in every language.
    public func name(of english: String) -> String? { words(for: english) }
}

/// The language files that came with the app.
public enum Languages {
    /// Where they are. In the app: `Contents/Resources/Languages`.
    public nonisolated(unsafe) static var folder = Bundle.main.resourceURL?.appending(path: "Languages")

    /// All of them, English first, by their own names.
    public static var all: [(code: String, name: String)] {
        [("en", Language.english.name)]
            + codes.compactMap { code in read(code).map { (code, $0.name) } }.sorted { $0.1 < $1.1 }
    }

    /// Takes the first language the person wants that the app has.
    /// - Parameter wanted: As macOS keeps them, `["id-ID", "en-GB"]`.
    public static func choose(for wanted: [String]) {
        Language.current = (read(best(for: wanted)) ?? .english).following(.current)
    }

    /// The code of a file, or "en".
    public static func best(for wanted: [String]) -> String {
        Bundle.preferredLocalizations(from: ["en"] + codes, forPreferences: wanted).first ?? "en"
    }

    public static func read(_ code: String) -> Language? {
        file(code).flatMap { try? Language(code: code, file: $0) }
    }

    /// For the AI core, which finds its texts in the same file.
    public static func file(_ code: String) -> Data? {
        folder.flatMap { try? Data(contentsOf: $0.appending(path: "\(code).json")) }
    }

    /// What an English name is called in the other languages of the app, so that both find it. Read once, when it is asked for.
    public static func otherNames(of english: String) -> [String] { others.compactMap { $0.name(of: english) } }

    /// What a name that is shown is called in English and in the other languages, so that both find it.
    public static func names(of shown: String) -> [String] {
        let english = Language.current.code == "en" ? shown : inEnglish[shown] ?? shown
        return [english] + otherNames(of: english)
    }

    private static let inEnglish = Language.current.sameWords
    private static let others = codes.compactMap(read)

    private static var codes: [String] {
        guard let folder, let files = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return [] }
        return files.filter { $0.hasSuffix(".json") && $0 != "notes.json" }.map { String($0.dropLast(5)) }.sorted()
    }
}
