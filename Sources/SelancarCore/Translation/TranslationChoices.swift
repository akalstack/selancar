import Foundation
import NaturalLanguage

/// What the person chose about pages in other languages. The same on all sites. Sites that stay as they are stand in
/// `SiteRules`.
public struct TranslationChoices: Equatable, Sendable, Codable {
    /// Nil is the first language of this Mac.
    public var target: String?
    /// Translated without a click, and only on this Mac.
    public private(set) var always: [String] = []
    /// Besides the languages of this Mac.
    public private(set) var reads: [String] = []

    public init() {}

    public func isAlways(_ language: String) -> Bool { always.contains(PageLanguage.base(language)) }
    public mutating func setAlways(_ isAlways: Bool, _ language: String) {
        let name = PageLanguage.base(language)
        always.removeAll { $0 == name }
        if isAlways { always = (always + [name]).sorted() }
    }

    public mutating func setReads(_ canRead: Bool, _ language: String) {
        let name = PageLanguage.base(language)
        reads.removeAll { $0 == name }
        guard canRead else { return }
        reads = (reads + [name]).sorted()
        setAlways(false, name)
    }

    /// - Parameter known: The languages of this Mac, the first one first.
    public func canRead(_ language: String, known: [String]) -> Bool {
        let name = PageLanguage.base(language)
        return reads.contains(name) || known.contains { PageLanguage.base($0) == name }
    }

    /// Into which language, as macOS names it.
    public func goal(known: [String]) -> String { target ?? known.first.map(PageLanguage.forTranslation) ?? "en" }
}

public enum PageLanguage {
    /// Languages with two ways of writing them are one for the person who reads them.
    public static func base(_ language: String) -> String {
        let name = language.lowercased().split { $0 == "-" || $0 == "_" }.first.map(String.init) ?? ""
        return ["no": "nb", "in": "id", "iw": "he"][name] ?? name
    }

    /// "de-ID" is no language that macOS translates, "de" is. How Chinese is written has to stay.
    public static func forTranslation(_ language: String) -> String {
        let name = base(language)
        guard name == "zh" else { return name }
        let isTraditional = ["hant", "tw", "hk", "mo"].contains { language.lowercased().contains($0) }
        return isTraditional ? "zh-TW" : "zh"
    }

    /// The language most of a text is in, found on this Mac.
    /// - Parameter said: What the page says about itself. It is often wrong, so it only decides between close ones.
    /// - Returns: Nil when that is not clear, or there is too little text.
    public static func of(_ text: String, said: String? = nil) -> String? {
        let letters = text.unicodeScalars.lazy.filter(\.properties.isAlphabetic).prefix(400).count
        // One sign of Chinese or Japanese says as much as several letters.
        let isDense = text.unicodeScalars.contains {
            (0x3040...0x9FFF).contains($0.value) || (0xAC00...0xD7AF).contains($0.value)
        }
        guard letters >= (isDense ? 12 : 40) else { return nil }
        func read(_ hints: [NLLanguage: Double]) -> String? {
            let recognizer = NLLanguageRecognizer()
            recognizer.languageHints = hints
            recognizer.processString(text)
            guard let (language, share) = recognizer.languageHypotheses(withMaximum: 1).first, language != .undetermined,
                share > 0.6
            else { return nil }
            return forTranslation(language.rawValue)
        }
        // Asked for only where the words leave it open: macOS 27 believes a hint more than a whole sentence.
        if let language = read([:]) { return language }
        guard let said, !said.isEmpty else { return nil }
        return read([NLLanguage(forTranslation(said)): 0.3])
    }

    /// Such as "German", in the language of the interface.
    public static func name(_ language: String) -> String {
        Language.current.locale.localizedString(forLanguageCode: base(language)) ?? language
    }
}
