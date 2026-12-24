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
