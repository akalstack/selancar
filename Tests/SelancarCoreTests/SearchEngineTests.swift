import Foundation
import Testing

@testable import SelancarCore

struct SearchEngineTests {
    @Test(arguments: [
        ("two  words", "two%20%20words"), ("c++ & café", "c%2B%2B%20%26%20caf%C3%A9"), ("a=b#c?d/e%s", "a%3Db%23c%3Fd%2Fe%25s"),
        ("🏄", "%F0%9F%8F%84"), ("apa itu ombak", "apa%20itu%20ombak"),
        ("بحر", "%D8%A8%D8%AD%D8%B1"), ("波乗り", "%E6%B3%A2%E4%B9%97%E3%82%8A"),
    ])
    func `words arrive whole at every engine`(words: String, sent: String) throws {
        for engine in SearchEngine.ready {
            let url = engine.url(for: words)
            #expect(url.absoluteString == engine.address.replacingOccurrences(of: "%s", with: sent))
            let items = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
            #expect(items.map(\.value) == [words], "nothing else is sent, such as the code of a partner")
        }
    }

    @Test func `the ready engines differ, are safe and say something about themselves`() {
        #expect(SearchEngine.ready.count == 6 && Set(SearchEngine.ready.map(\.host)).count == 6)
        for engine in SearchEngine.ready {
            #expect(engine.address.hasPrefix("https://") && !engine.line.isEmpty && engine.line != engine.host)
        }
    }

    @Test(arguments: [
        ("", "https://a.example/?q=%s", SearchEngine.Problem.name), ("A", "", .address), ("A", "a.example/?q=%s", .address),
        ("A", "http://a.example/?q=%s", .insecure), ("A", "https://a.example/?q=", .blank),
        ("A", "javascript:alert('%s')", .address),
        ("A", "file:///tmp/%s", .address), ("A", "https://%s.example/", .address), ("A", "https://%s/?q=%s", .address),
        ("A", "https://a.example@evil.example/?q=%s", .address), ("A", "https:///?q=%s", .address),
        ("A", "https://a.example/?q=%s and more", .address),
    ])
    func `a wrong address is refused with a reason`(name: String, address: String, problem: SearchEngine.Problem) {
        #expect(throws: problem) { try SearchEngine(name: name, address: address) }
    }

    @Test func `an engine of one's own can be added, changed, chosen and removed`() throws {
        var choice = SearchChoice(.bing)
        let own = try SearchEngine(name: " Tides ", address: " https://tides.example/find/%s?lang=en ")
        #expect(own.name == "Tides" && own.url(for: "a b").absoluteString == "https://tides.example/find/a%20b?lang=en")
        choice.keep(own)
        choice.choose(own.id)
        #expect(choice.engine == own)
        let changed = try SearchEngine(id: own.id, name: "Waves", address: "https://waves.example/?q=%s")
        choice.keep(changed)
        #expect(choice.own == [changed] && choice.engine == changed)
        choice.remove(own.id)
        #expect(choice.engine == changed, "the one in use stays")
        choice.choose("google")
        choice.remove(own.id)
        #expect(choice.own.isEmpty && choice.engine == .google)
        #expect(!choice.choose("unknown") && choice.engine == .google)
    }

    @Test func `a file somebody changed cannot bring in an unsafe address, and the rest of it stays`() throws {
        let file = """
            {"chosen": "own-1", "own": [
                {"id": "own-1", "name": "Bad", "address": "http://bad.example/?q=%s"},
                {"id": "google", "name": "Google", "address": "https://bad.example/?q=%s"},
                {"id": "own-2", "name": "Good", "address": "https://good.example/?q=%s"}]}
            """
        let choice = try JSONDecoder().decode(SearchChoice.self, from: Data(file.utf8))
        #expect(choice.own.map(\.name) == ["Good"] && choice.engine == nil)
        #expect(try JSONDecoder().decode(SearchChoice.self, from: JSONEncoder().encode(choice)) == choice)
    }

    @Test func `the command bar offers other engines only to those who look for them`() {
        var sources = CommandBar.Sources()
        sources.engines = [.bing, .ecosia]
        func offered(_ query: String) -> [CommandBarItem.Action] {
            CommandBar.items(query: query, mode: .commands, destinations: [], from: sources).map(\.action)
        }
        for query in ["search", "search engine", "engine"] {
            #expect(offered(query).contains(.searchWith(.bing)) && offered(query).contains(.searchWith(.ecosia)), "\(query)")
        }
        for query in ["", "sea", "search for waves", "bing"] { #expect(!offered(query).contains(.searchWith(.bing)), "\(query)") }
    }
}
