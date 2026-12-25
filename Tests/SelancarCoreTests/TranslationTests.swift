import Foundation
import Testing

@testable import SelancarCore

@Suite struct TranslationTests {
    private let german = "Der Fischer brachte seine frischen Makrelen noch vor dem Sonnenaufgang zum Hafen."

    @Test func `the language comes from the words, also when the page says another one`() {
        #expect(PageLanguage.of(german) == "de")
        #expect(PageLanguage.of(german, said: "en-US") == "de")
        #expect(PageLanguage.of("Nelayan itu membawa ikan segar ke pelabuhan sebelum matahari terbit.") == "id")
        #expect(PageLanguage.of("漁師は日の出前に新鮮なサバを港へ運びました。") == "ja")
    }

    @Test(arguments: ["", "Menu", "123 456 789 000 111 222 333 444 555 666"])
    func `too few words have no language`(_ text: String) { #expect(PageLanguage.of(text) == nil) }

    @Test func `the region of a language does not matter, how Chinese is written does`() {
        #expect(PageLanguage.forTranslation("de-ID") == "de")
        #expect(PageLanguage.forTranslation("zh-Hant-HK") == "zh-TW")
        #expect(PageLanguage.forTranslation("zh-Hans") == "zh")
        #expect(PageLanguage.base("in") == "id" && PageLanguage.base("no") == "nb")
    }

    @Test func `a language of this Mac is read, and one that is read is never translated by itself`() {
        var choices = TranslationChoices()
        #expect(choices.canRead("de", known: ["id-ID", "de-AT"]))
        choices.setAlways(true, "fr")
        choices.setReads(true, "fr")
        #expect(choices.canRead("fr", known: ["id-ID"]) && !choices.isAlways("fr"))
    }

    @Test func `translations go into the first language of this Mac until another one is chosen`() {
        var choices = TranslationChoices()
        #expect(choices.goal(known: ["id-ID", "en-US"]) == "id")
        choices.target = "ja"
        #expect(choices.goal(known: ["id-ID"]) == "ja")
    }

    @Test func `marks are found where the other language put them`() {
        #expect(
            MarkedText.read("In <a2>1912</a2> it was <a1>rebuilt</a1>.", marks: 2)
                == [.init(0, "In "), .init(2, "1912"), .init(0, " it was "), .init(1, "rebuilt"), .init(0, ".")])
        #expect(MarkedText.read("Plain", marks: 0) == [.init(0, "Plain")])
    }

    @Test(arguments: [
        "The <a1>tide table says.", "<a1>One</a1> only", "<a1>a</a1> <a1>b</a1> <a2>c</a2>", "<a1>a <a2>b</a2></a1>",
        "<a1> </a1> and <a2>b</a2>", "<a1>a</a2> <a2>b</a1>", "<a1>a</a1> <a2>b</a2> <a3>c</a3>",
    ])
    func `a translation with broken marks is not believed`(_ text: String) { #expect(MarkedText.read(text, marks: 2) == nil) }

    @Test func `an answer of an AI needs one text for each question`() {
        #expect(MarkedText.answers("Here you are:\n[\"One\", \"Two\"]", count: 2) == ["One", "Two"])
        #expect(MarkedText.answers("[\"One\"]", count: 2) == nil)
        #expect(MarkedText.answers("I cannot do this", count: 1) == nil)
    }

    @Test func `a site that is never translated keeps that for itself`() throws {
        var rules = SiteRules()
        let url = try #require(URL(string: "https://news.example/a")), other = try #require(URL(string: "https://other.example"))
        rules.setNeverTranslates(true, url)
        #expect(rules.neverTranslates(url) && !rules.neverTranslates(other))
        rules.setNeverTranslates(false, url)
        #expect(rules.neverTranslated.isEmpty)
    }
}
