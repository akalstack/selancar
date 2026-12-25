import Foundation
import Testing

@testable import SelancarLanguage

/// How a text finds its translation. Every test makes its own language, because the one of the app is chosen only once.
struct LanguageTests {
    private func language(_ plural: String, _ texts: String) throws -> Language {
        try Language(
            code: "xx", file: Data(#"{ "name": "Made up", "plural": "\#(plural)", "macos": {}, "texts": \#(texts) }"#.utf8))
    }

    @Test func `a value stands where the translation wants it`() throws {
        let (site, profile) = ("example.com", "Work")
        let sentence: Sentence = "Open \(site) in \(profile)?"
        let made = try language("none", #"{ "Open {0} in {1}?": "Di {1}, buka {0}?" }"#)
        let words = try #require(made.words(for: sentence.key))
        #expect(sentence.filled(words) == "Di Work, buka example.com?")
    }

    @Test func `a value that looks like a blank stays as it is`() {
        let (name, other) = ("{1}", "secret")
        let sentence: Sentence = "\(name) and \(other)"
        #expect(sentence.filled(sentence.key) == "{1} and secret")
    }

    @Test func `a text without a translation stays English`() throws {
        #expect(try language("none", "{}").words(for: "Reload") == nil)
        #expect(say("Words that no language file has") == "Words that no language file has")
    }

    @Test func `one word can have two meanings`() throws {
        let made = try language("none", #"{ "Open": "Buka", "Open ‹is open now›": "Terbuka" }"#)
        #expect(made.words(for: "Open") == "Buka")
        #expect(made.words(for: "Open ‹is open now›") == "Terbuka")
    }

    @Test(arguments: [(1, "karta"), (3, "karty"), (5, "kart"), (12, "kart"), (22, "karty")])
    func `a language with three forms gets the right one`(number: Int, word: String) throws {
        let made = try language("few-many", #"{ "{0} tabs": { "one": "karta", "few": "karty", "many": "kart" } }"#)
        #expect(made.words(for: "{0} tabs", number: number) == word)
    }

    @Test func `Indonesian says the same for one and for many`() throws {
        let made = try language("none", #"{ "Closed {0} tabs": "{0} tab ditutup" }"#)
        #expect(made.words(for: "Closed {0} tabs", number: 1) == "{0} tab ditutup")
        #expect(made.words(for: "Closed {0} tabs", number: 7) == "{0} tab ditutup")
    }

    @Test func `dates follow the language, and numbers the region of macOS`() throws {
        let file = Data(#"{ "name": "Bahasa Indonesia", "plural": "none", "texts": {} }"#.utf8)
        let made = try Language(code: "id", file: file).following(Locale(identifier: "en_ID"))
        #expect(made.locale.language.languageCode == "id")
        #expect(made.locale.region == "ID")
        #expect(1234.5.formatted(.number.locale(made.locale)) == "1.234,5")
    }
}

/// The files that come with the app, and one more.
@Suite(.serialized) struct LanguageFileTests {
    private let files = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../Languages")
        .standardizedFileURL

    @Test func `a third language needs only its file`() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "languages-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let before = Languages.folder
        Languages.folder = folder
        defer {
            Languages.folder = before
            try? FileManager.default.removeItem(at: folder)
        }
        try FileManager.default.copyItem(at: files.appending(path: "id.json"), to: folder.appending(path: "id.json"))
        try Data(#"{ "name": "Français", "plural": "zero-one", "texts": { "Reload": "Actualiser" } }"#.utf8)
            .write(to: folder.appending(path: "fr.json"))

        #expect(Languages.all.map(\.name) == ["English", "Bahasa Indonesia", "Français"])
        #expect(Languages.best(for: ["fr-CA", "en-GB"]) == "fr")
        #expect(Languages.best(for: ["id-ID"]) == "id")
        #expect(Languages.best(for: ["ja-JP"]) == "en")
        #expect(Languages.read("fr")?.words(for: "Reload") == "Actualiser")
    }

    @Test func `a broken file leaves the app in English`() throws {
        #expect(throws: (any Error).self) { try Language(code: "xx", file: Data("{ \"name\": ".utf8)) }
    }
}
