import Foundation
import Testing

@testable import SelancarCore

struct PlaybackTests {
    private func file(_ sites: String, format: Int = 1, number: Int = 5) -> Data {
        Data(#"{"format": \#(format), "number": \#(number), "sites": [\#(sites)]}"#.utf8)
    }
    private func site(_ host: String, _ systems: String = #""mac""#, played: String = "2026-12-23") -> String {
        #"{"host": "\#(host)", "systems": [\#(systems)], "played": "\#(played)"}"#
    }
    private func address(_ text: String) throws -> URL { try #require(URL(string: text)) }

    /// The file everybody gets.
    @Test func `the list in the repository is in order`() throws {
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let list = try PlaybackList(Data(contentsOf: root.appending(path: "lists/protected-playback.json")))
        #expect(list.number > 0 && list.hosts.contains("open.spotify.com"))
        #expect(list.offer(for: try address("https://www.netflix.com/title/1"))?.place == "www.netflix.com")
        #expect(list.offer(for: try address("https://www.bilibili.com/bangumi/play/ep1"))?.place == "www.bilibili.com/bangumi")
        #expect(list.offer(for: try address("https://www.amazon.com/gp/video/detail/1")) != nil)
        for other in [
            "https://www.bilibili.com/video/1", "https://www.amazon.com/dp/1", "https://www.amazon.com/gp/videos",
            "http://www.netflix.com/",
        ] {
            #expect(list.offer(for: try address(other)) == nil, "\(other)")
        }
    }

    @Test(arguments: [
        "*.example.com", "example", "https://play.example.com", "play.example.com/x", "play.example.com:443", "Play.example.com",
        "", "127.0.0.1", ".example.com", "play..example.com", "user@play.example.com", "play.example.com ",
    ]) func `only the exact address of one player is taken`(_ host: String) {
        #expect(throws: PlaybackList.Problem.site(host)) { try PlaybackList(file(site(host))) }
    }

    @Test func `a file that is broken, too big, doubled or of another kind is refused`() {
        #expect(throws: PlaybackList.Problem.unreadable) { try PlaybackList(Data("<html>".utf8)) }
        #expect(throws: PlaybackList.Problem.tooBig) { try PlaybackList(Data(count: PlaybackList.maximumSize + 1)) }
        #expect(throws: PlaybackList.Problem.format) { try PlaybackList(file("", format: 2)) }
        #expect(throws: PlaybackList.Problem.number) { try PlaybackList(file("", number: 0)) }
        #expect(throws: PlaybackList.Problem.site("a.example")) {
            try PlaybackList(file([site("a.example"), site("a.example")].joined(separator: ",")))
        }
        #expect(throws: PlaybackList.Problem.site("a.example")) { try PlaybackList(file(site("a.example", played: "soon"))) }
        #expect(throws: PlaybackList.Problem.site("a.example")) { try PlaybackList(file(site("a.example", #""amiga""#))) }
    }

    private func offers(_ offers: String, sites: String = "") -> Data {
        Data(#"{"format": 1, "number": 5, "sites": [\#(sites)], "offers": [\#(offers)]}"#.utf8)
    }
    private func offer(_ host: String, path: String? = nil, source: String = "https://source.example/", more: String = "")
        -> String
    {
        #"{"host": "\#(host)", \#(path.map { #""path": "\#($0)","# } ?? "") "source": "\#(source)"\#(more)}"#
    }

    @Test func `sites others know about are checked as strictly`() throws {
        let list = try PlaybackList(offers([offer("a.example"), offer("b.example", path: "/x/y")].joined(separator: ",")))
        #expect(list.hosts.isEmpty && Set(list.offers.map(\.place)) == ["a.example", "b.example/x/y"])
        let wrong = [
            offer("*.example"), offer("a.example", path: "x"), offer("a.example", path: "/x/"), offer("a.example", path: "/../x"),
            offer("a.example", source: "a friend"), offer("a.example", source: "http://source.example/"),
            offer("a.example", more: #", "fails": ["amiga"]"#), offer("a.example") + "," + offer("a.example"),
        ]
        for one in wrong { #expect(throws: PlaybackList.Problem.self, "\(one)") { try PlaybackList(offers(one)) } }
        #expect(throws: PlaybackList.Problem.site("a.example")) {
            try PlaybackList(offers(offer("a.example"), sites: site("a.example")))
        }
        #expect(throws: Never.self) { try PlaybackList(offers(offer("a.example", path: "/films"), sites: site("a.example"))) }
    }

    @Test func `where it was seen failing is told apart by system`() throws {
        let data = offers(offer("a.example", more: #", "fails": ["windows"]"#))
        #expect(try PlaybackList(data).offers.first?.fails == false)
        #expect(try PlaybackList(data, system: "windows").offers.first?.fails == true)
    }

    @Test func `such a site never switches by itself, and a choice counts for its part only`() throws {
        let list = try PlaybackList(offers(offer("shop.example", path: "/video")))
        let video = try address("https://shop.example/video/1"), shop = try address("https://shop.example/basket")
        var choices = PlaybackChoices()
        #expect(PlaybackPlan(video, list: list, choices: choices) == .normal)
        choices.choose(true, "shop.example/video")
        #expect(PlaybackPlan(video, list: list, choices: choices) == .protected)
        #expect(PlaybackPlan(shop, list: list, choices: choices) == .normal)
        choices.choose(false, "shop.example")
        #expect(PlaybackPlan(video, list: list, choices: choices) == .protected, "the part counts before the whole")
    }

    @Test func `choices from before the second list are read`() throws {
        let old = Data(#"{"own": {"a.example": true}, "used": ["b.example"]}"#.utf8)
        let choices = try JSONDecoder().decode(PlaybackChoices.self, from: old)
        #expect(choices.own == ["a.example": true] && choices.used == ["b.example"] && choices.offered.isEmpty)
        #expect(try JSONDecoder().decode(PlaybackChoices.self, from: JSONEncoder().encode(choices)) == choices)
    }

    @Test func `a site counts only on the systems it played on`() throws {
        let data = file([site("a.example"), site("b.example", #""windows""#)].joined(separator: ","))
        #expect(try PlaybackList(data).hosts == ["a.example"])
        #expect(try PlaybackList(data, system: "windows").hosts == ["b.example"])
    }

    @Test func `the person comes first, then the list, then the normal engine`() throws {
        let list = try PlaybackList(file(site("play.example.com")))
        var choices = PlaybackChoices()
        let player = try address("https://play.example.com/title/1"), other = try address("https://www.example.com/")
        #expect(PlaybackPlan(player, list: list, choices: choices) == .protectedUnlessSignedIn)
        #expect(PlaybackPlan(other, list: list, choices: choices) == .normal)
        choices.choose(false, "play.example.com")
        choices.choose(true, "www.example.com")
        #expect(PlaybackPlan(player, list: list, choices: choices) == .normal)
        #expect(PlaybackPlan(other, list: list, choices: choices) == .protected)
        choices.forget("play.example.com")
        #expect(PlaybackPlan(player, list: list, choices: choices) == .protectedUnlessSignedIn)
    }

    @Test func `a site that was used stays when it leaves the list`() throws {
        var choices = PlaybackChoices()
        choices.use("play.example.com")
        #expect(PlaybackPlan(try address("https://play.example.com/"), list: PlaybackList(), choices: choices) == .protected)
    }

    @Test(arguments: ["http://play.example.com/", "https://play.example.com:8443/", "https://play.example.com.evil.example/"])
    func `an address that only looks like the player opens normally`(_ text: String) throws {
        let list = try PlaybackList(file(site("play.example.com")))
        #expect(PlaybackPlan(try address(text), list: list, choices: PlaybackChoices()) == .normal)
    }

    @Test func `what a person types becomes one host, or nothing`() {
        #expect(PlaybackChoices.host(from: " Play.Example.com ") == "play.example.com")
        #expect(PlaybackChoices.host(from: "https://play.example.com/watch?v=1") == "play.example.com")
        #expect(PlaybackChoices.host(from: "two words") == nil && PlaybackChoices.host(from: "file:///x") == nil)
        #expect(PlaybackChoices.host(from: "*.example.com") == nil && PlaybackChoices.host(from: "localhost") == nil)
    }

    /// Signing in goes over other sites, also by links.
    @Test func `a link leaves protected playback only from the player to another site`() throws {
        let player = "play.example.com", page = try address("https://play.example.com/")
        #expect(PlaybackPlan.leaves(try address("https://news.test/"), from: page, player: player))
        #expect(!PlaybackPlan.leaves(try address("https://accounts.example.com/"), from: page, player: player))
        let signIn = try address("https://accounts.example.com/")
        #expect(!PlaybackPlan.leaves(try address("https://id.test/"), from: signIn, player: player))
    }
}
