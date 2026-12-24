import Foundation
import Testing

@testable import SelancarCore

/// Where a skill for certain sites does its work, in the order the plan says.
struct SkillPlaceTests {
    private let mail = SkillItem(
        id: "m", name: "mail", title: "Unread mail",
        sites: ["mail.google.com", "outlook.live.com", "outlook.office.com", "outlook.office365.com"])
    private let gmail = TabID(), outlook = TabID(), other = TabID()
    private var tabs: [(id: TabID, url: URL)] {
        [
            (gmail, URL(string: "https://mail.google.com/mail/u/0/")!),
            (outlook, URL(string: "https://outlook.office.com/mail/")!),
            (other, URL(string: "https://news.example/")!),
        ]
    }
    private func place(_ skill: SkillItem?, _ known: SkillPlace.Known) -> SkillPlace? { .of(skill ?? mail, known) }
    private var opensOutlook: SkillPlace { .opens(URL(string: "https://outlook.live.com/")!) }

    @Test func `addresses of one service count as one`() {
        #expect(mail.services.map(\.name) == ["Gmail", "Outlook"] && mail.services[1].sites.count == 3)
        #expect(SkillService.question(mail.services) == "Where is your mail?")
        let two = SkillItem(id: "", name: "", title: "", sites: ["one.atlassian.net", "two.atlassian.net"])
        #expect(two.services.count == 2, "two companies are two places")
    }

    @Test func `by hand, in view, added, used last, chosen last time, visited last, and only then it asks`() {
        let everything = SkillPlace.Known(
            chosen: .opens(URL(string: "https://mail.google.com/")!), inView: outlook, tabs: tabs, added: [outlook],
            chosenBefore: ["outlook"], visited: ["gmail"])
        var known = everything
        #expect(place(nil, known) == .opens(URL(string: "https://mail.google.com/")!))
        known.chosen = nil
        #expect(place(nil, known) == .tab(outlook))
        known.inView = other
        #expect(place(nil, known) == .tab(outlook), "an added tab")
        known.added = []
        #expect(place(nil, known) == .tab(gmail), "the one used last")
        known.tabs = [tabs[2]]
        #expect(place(nil, known) == opensOutlook, "chosen last time")
        known.chosenBefore = ["github"]
        #expect(place(nil, known) == .opens(URL(string: "https://mail.google.com/")!), "visited last")
        known.visited = []
        #expect(place(nil, known) == .unclear(mail.services))
        known.mayOpen = false
        #expect(place(nil, known) == .closed(mail.services), "AI may not open pages")
    }

    @Test func `a choice that no longer fits does not count`() {
        let gone = SkillPlace.Known(chosen: .tab(other), tabs: tabs)
        #expect(place(nil, gone) == .tab(gmail))
        #expect(place(nil, .init(chosen: .opens(URL(string: "https://evil.example/")!))) == .unclear(mail.services))
    }

    @Test func `it begins on its start page, and a skill without sites has no place`() {
        let start = URL(string: "https://github.com/notifications")!
        let skill = SkillItem(id: "", name: "", title: "", sites: ["github.com"], starts: [start])
        #expect(place(skill, .init()) == .opens(start))
        #expect(place(SkillItem(id: "", name: "", title: ""), .init(tabs: tabs)) == nil)
        let here = SkillItem(id: "", name: "", title: "", sites: ["127.0.0.1:81"])
        #expect(here.services.first?.start.absoluteString == "http://127.0.0.1:81/")
    }

    @Test func `one that needs all of its sites takes the open ones, and opens the first when none is`() {
        let all = SkillItem(id: "", name: "", title: "", sites: ["github.com", "mail.google.com"], opensAll: true)
        #expect(place(all, .init()) == .all(tabs: [], opens: URL(string: "https://github.com/")))
        #expect(place(all, .init(tabs: tabs)) == .all(tabs: [gmail], opens: nil))
        #expect(place(all, .init(mayOpen: false)) == .closed(all.services))
    }

    @Test func `a choice counts for every skill with that service and goes with the history`() throws {
        let now = Date(timeIntervalSince1970: 1000)
        var choices = SkillChoices()
        choices.choose("gmail", at: now)
        choices.choose("outlook", at: now + 60)
        #expect(choices.services == ["outlook", "gmail"])
        choices.forget(since: now + 30)
        #expect(choices.services == ["gmail"])
        choices.forget(sites: [try #require(URL(string: "https://mail.google.com/mail/u/0/"))])
        #expect(choices.services.isEmpty)
        choices.choose("news.example", at: now)
        choices.forget(since: nil)
        #expect(choices.services.isEmpty)
    }

    @Test func `addresses in a text are suggested, and only when it names no sites`() {
        let text = "Open https://News.example/today and http://shop.example, then https://news.example/x."
        #expect(SkillHosts.suggested(for: text, sites: []) == ["news.example", "shop.example"])
        #expect(SkillHosts.suggested(for: text, sites: ["a.example"]).isEmpty)
    }
}
