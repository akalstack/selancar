import Foundation
import Testing

@testable import SelancarCore

struct SkillItemTests {
    // MARK: Sites

    @Test(arguments: [
        ("https://mail.google.com/mail/u/0", true), ("https://MAIL.google.com", true), ("https://google.com", false),
        ("https://mail.google.com.bad.example/", false), ("https://notmail.google.com", false),
        ("https://bad.example/?u=mail.google.com", false), ("https://mail.google.com@bad.example/", false),
        ("javascript:mail.google.com", false),
    ])
    func `only the site itself is inside`(address: String, isInside: Bool) {
        #expect(SiteName.isInside(URL(string: address)!, ["mail.google.com"]) == isInside)
    }

    @Test func `a port has to be the same`() {
        #expect(SiteName.isInside(URL(string: "http://127.0.0.1:81/")!, ["127.0.0.1:81"]))
        #expect(!SiteName.isInside(URL(string: "http://127.0.0.1:82/")!, ["127.0.0.1:81"]))
    }

    @Test func `what a person types becomes the name of a site, or is refused as a whole`() {
        #expect(SiteName.of("https://GitHub.com/akalstack") == "github.com")
        #expect(SiteName.all(in: "github.com, mail.google.com") == ["github.com", "mail.google.com"])
        #expect(SiteName.all(in: "") == [])
        #expect(SiteName.all(in: "github.com, *.com") == nil)
        #expect(SiteName.of("com") == nil && SiteName.of("file:///etc") == nil)
    }

    // MARK: The list

    private let all = [
        SkillItem(id: "1", name: "explain-simply", title: "Explain simply"),
        SkillItem(id: "2", name: "mail-reply", title: "Draft a reply", sites: ["mail.example.com"]),
        SkillItem(id: "3", name: "check-offer", title: "Check this offer"),
    ]

    @Test func `those of the site in view come first, and those of others are not there`() {
        #expect(SkillItem.list(all, on: URL(string: "https://mail.example.com/1")).map(\.id) == ["2", "1", "3"])
        #expect(SkillItem.list(all, on: URL(string: "https://example.com")).map(\.id) == ["1", "3"])
        #expect(SkillItem.list(all, on: nil, query: "reply").isEmpty)
    }

    @Test func `it is found by its title and by its name`() {
        #expect(SkillItem.list(all, on: nil, query: "offer").map(\.id) == ["3"])
        #expect(SkillItem.list(all, on: nil, query: "explain-s").map(\.id) == ["1"])
        #expect(SkillItem.list(all, on: nil, query: "zzz").isEmpty)
    }

    @Test func `the command bar offers only skills after a slash`() {
        var sources = CommandBar.Sources()
        sources.skills = all
        let items = CommandBar.items(query: "/check", mode: .commands, destinations: [], from: sources)
        #expect(items.map(\.title) == ["Check this offer"])
    }
}
