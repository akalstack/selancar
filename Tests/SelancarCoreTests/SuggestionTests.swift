import Foundation
import Testing

@testable import SelancarCore

/// What may leave the Mac before Return, and what comes back.
struct SuggestionTests {
    @Test(arguments: [
        "tide", "waves in bali", "cari kos jakarta", "covid-19 news", "best films 2026", "what is", "résumé tips", "東京 天気",
    ])
    func `ordinary words are asked for`(words: String) {
        #expect(Suggestions.mayAsk(words, kind: .search, allowsAI: true))
    }

    @Test(arguments: [
        "a", "12345", "example.com", "example.c", "open example.com now", "http://a", "https://example.com/x", "/usr/bin",
        "~/notes/x",
        "ann@example.com", "@budi", "0812 3456 78", "4111-1111", "order 573412", "reef7Coral!wave", "ghx_Ab12Cd34Ef56", "a\nb",
        "name=ann", String(repeating: "wave ", count: 30),
    ]) func `what could be private stays here`(words: String) {
        #expect(!Suggestions.mayAsk(words, kind: .search, allowsAI: true))
        #expect(!Suggestions.mayAsk(words, kind: .search, allowsAI: false))
    }

    @Test func `the beginning of a question for AI stays here, unless AI is off`() {
        for words in ["summarize my", "how do", "why does my", "write an email", "my salary", "bagaimana cara", "tolong buat"] {
            #expect(!Suggestions.mayAsk(words, kind: .search, allowsAI: true), "\(words)")
            #expect(Suggestions.mayAsk(words, kind: .search, allowsAI: false), "\(words)")
        }
    }

    @Test(arguments: [Destination.Kind.open, .ask, nil]) func `only what would be a search is asked for`(kind: Destination.Kind?)
    {
        #expect(!Suggestions.mayAsk("tide", kind: kind, allowsAI: true))
    }

    // MARK: Who typed it

    @Test func `pasted text stays here until it is gone`() {
        var typed = TypedText()
        typed.change(from: "", to: "t")
        typed.change(from: "t", to: "ti")
        #expect(typed.isTyped)
        typed.change(from: "ti", to: "ti secret words")
        #expect(!typed.isTyped)
        typed.change(from: "ti secret words", to: "ti secret word")
        typed.change(from: "ti secret word", to: "ti secret words")
        #expect(!typed.isTyped, "what is left of it is still pasted")
        typed.change(from: "ti secret words", to: "x")
        #expect(typed.isTyped)
    }

    @Test func `one pasted letter is no typing, and a word from an input method is`() {
        var typed = TypedText()
        typed.change(from: "", to: "7", by: .other)
        #expect(!typed.isTyped)
        typed.change(from: "7", to: "")
        typed.change(from: "", to: "天気", by: .key)
        #expect(typed.isTyped)
    }

    // MARK: The answer

    @Test func `the answer is read as OpenSearch says, at most five, without what was typed`() {
        let answer = Data(#"["ti", ["ti", "tide", "Tide", "tide table", "tiger", "tile", "time", "tin"], [], {"x": 1}]"#.utf8)
        #expect(Suggestions.read(answer, for: "ti") == ["tide", "tide table", "tiger", "tile", "time"])
    }

    @Test(arguments: ["", "<html>", "{}", "[]", #"["a"]"#, #"["a", "b"]"#, #"["a", [1, null, {}, ""]]"#])
    func `any other answer shows nothing`(text: String) {
        #expect(Suggestions.read(Data(text.utf8), for: "a").isEmpty)
    }

    @Test func `signs that hide or turn a text are taken out, and a huge answer is none`() {
        #expect(Suggestions.read(Data("[\"a\", [\"a\u{202E}bc\u{200B}\\nd\"]]".utf8), for: "a") == ["abcd"])
        #expect(Suggestions.read(Data(repeating: 32, count: Suggestions.largestAnswer + 1), for: "a").isEmpty)
    }

    @Test func `rows in view keep their places when an answer comes`() {
        let shown = Suggestions.fitting(["tide", "tide table", "tiger"], "tid")
        #expect(shown == ["tide", "tide table"])
        #expect(Suggestions.joined(shown, ["tidal wave", "tide", "tidy"]) == ["tide", "tide table", "tidal wave", "tidy"])
    }

    // MARK: The engines

    @Test func `only engines that name an address for it are asked, and with nothing about the person`() throws {
        #expect(SearchEngine.ready.filter { $0.suggestionsURL(for: "x") != nil }.map(\.id) == ["duckduckgo", "brave", "ecosia"])
        #expect(
            SearchEngine.duckDuckGo.suggestionsURL(for: "a&b c")?.absoluteString
                == "https://duckduckgo.com/ac/?q=a%26b%20c&type=list")
        let own = try SearchEngine(name: "Tides", address: "https://a.example/?q=%s", suggestions: "https://a.example/s?q=%s")
        #expect(own.suggestionsURL(for: "x")?.absoluteString == "https://a.example/s?q=x")
        #expect(throws: SearchEngine.Problem.insecure) {
            try SearchEngine(name: "Tides", address: "https://a.example/?q=%s", suggestions: "http://a.example/s?q=%s")
        }
    }

    @Test func `nothing is asked before an engine is chosen or after it was turned off, and a broken choice is a no`() throws {
        var choice = SearchChoice()
        #expect(choice.suggesting == nil)
        choice.choose("brave")
        #expect(choice.suggesting == .brave && choice.suggests == nil)
        choice.suggest(false)
        #expect(choice.suggesting == nil)
        #expect(try JSONDecoder().decode(SearchChoice.self, from: JSONEncoder().encode(choice)).suggests == false)
        #expect(
            try JSONDecoder().decode(SearchChoice.self, from: Data(#"{"chosen":"brave","suggests":"maybe"}"#.utf8)).suggests
                == false)
    }
}
