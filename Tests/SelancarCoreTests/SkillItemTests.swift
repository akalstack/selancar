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

    private let mail = URL(string: "https://mail.example.com/1")!, other = URL(string: "https://example.com")!

    @Test func `every skill is in the list, whatever page is in view`() {
        for page in [mail, other, nil] { #expect(Set(SkillItem.rows(all, on: page).map(\.id)) == ["1", "2", "3"]) }
    }

    @Test func `without a word there are parts, and each skill stands in one of them`() {
        let rows = SkillItem.rows(all, on: mail, recent: ["2", "gone", "1"])
        #expect(rows.map(\.id) == ["2", "1", "3"])
        #expect(rows.map(\.heading) == ["For this page", "Used recently", "All skills"])
        let elsewhere = SkillItem.rows(all, on: nil)
        #expect(elsewhere.map(\.skill.title) == ["Check this offer", "Draft a reply", "Explain simply"])
        #expect(elsewhere.map(\.heading) == ["All skills", nil, nil], "an empty part has no heading")
    }

    @Test func `at most three were used recently`() {
        let many = (1...6).map { SkillItem(id: "\($0)", name: "s\($0)", title: "Skill \($0)") }
        let rows = SkillItem.rows(many, on: nil, recent: ["6", "5", "4", "3"])
        #expect(rows.map(\.id) == ["6", "5", "4", "1", "2", "3"] && rows[3].heading == "All skills")
    }

    @Test func `what Selancar offers by itself keeps to the page`() {
        #expect(SkillItem.offered(all, on: mail).map(\.id) == ["2", "1", "3"])
        #expect(SkillItem.offered(all, on: other).map(\.id) == ["1", "3"])
    }

    @Test(arguments: [("offer", "3"), ("explain-s", "1"), ("mail.example", "2"), ("answers", "4")])
    func `it is found by its title, its name, its site and what it does`(word: String, id: String) {
        let more = all + [SkillItem(id: "4", name: "sort", title: "Sort", about: "Puts answers in order")]
        let rows = SkillItem.rows(more, on: nil, query: word)
        #expect(rows.map(\.id) == [id] && rows.allSatisfy { $0.heading == nil })
    }

    @Test func `of equal matches the one for this page comes first, and a better one before it`() {
        let twins = [
            SkillItem(id: "a", name: "a", title: "Reply short"),
            SkillItem(id: "b", name: "b", title: "Reply long", sites: ["mail.example.com"]),
            SkillItem(id: "c", name: "c", title: "Long reply", sites: ["mail.example.com"]),
        ]
        #expect(SkillItem.rows(twins, on: mail, query: "reply").map(\.id) == ["b", "a", "c"])
        #expect(SkillItem.rows(twins, on: nil, query: "reply").map(\.id) == ["a", "b", "c"])
    }

    @Test(arguments: ["zzz", "usr", "etc", "tmp"]) func `a path is not taken for a skill`(word: String) {
        #expect(SkillItem.rows(all, on: mail, query: word).isEmpty)
    }

    @Test func `it knows the first page of its site`() {
        #expect(all[1].firstPage?.absoluteString == "https://mail.example.com/" && all[0].firstPage == nil)
        #expect(
            SkillItem(id: "", name: "", title: "", sites: ["127.0.0.1:81"]).firstPage?.absoluteString == "http://127.0.0.1:81/")
    }

    @Test func `the command bar offers only skills after a slash`() {
        var sources = CommandBar.Sources()
        sources.skills = all
        let items = CommandBar.items(query: "/check", mode: .commands, destinations: [], from: sources)
        #expect(items.map(\.title) == ["Check this offer"])
    }

    @Test func `the command bar finds those of other sites when somebody looks for them`() {
        var sources = CommandBar.Sources()
        (sources.skills, sources.page) = (all, other)
        func found(_ query: String) -> [CommandBarItem] {
            CommandBar.items(query: query, mode: .commands, destinations: [], from: sources)
        }
        #expect(!found("").map(\.title).contains("Draft a reply"), "it is not offered")
        #expect(found("reply").first?.title == "Draft a reply" && found("reply").first?.detail == "Skill for mail.example.com")
        #expect(found("/").count == 3)
    }
}
