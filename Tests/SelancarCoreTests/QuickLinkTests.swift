import Foundation
import Testing

@testable import SelancarCore

struct QuickLinkTests {
    private let now = Date(timeIntervalSince1970: 1_798_113_600)  // 24 December 2026, 12:00 UTC
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }
    private func url(_ text: String) -> URL { URL(string: text)! }

    private func learned(_ pages: (String, String)...) -> QuickLinkBook {
        var book = QuickLinkBook()
        for (address, title) in pages { book.learn(url(address), title: title, at: now) }
        return book
    }

    private func typedAll(_ addresses: [String]) -> QuickLinkBook {
        var book = QuickLinkBook()
        for address in addresses { book.changedByHand(url(address), at: now) }
        return book
    }

    // MARK: Codes

    @Test func `one visit teaches the code of a site`() throws {
        let book = learned(("https://example.atlassian.net/browse/PROJ-120?focus=1", "[PROJ-120] Tides are late - Jira"))
        let match = try #require(book.matches("PROJ-300").first)
        #expect(match.url.absoluteString == "https://example.atlassian.net/browse/PROJ-300" && match.isSure)
        #expect(match.title == "PROJ-300 · Jira")
        #expect(book.matches("proj-300").first == match)
        #expect(EnterRouting.destinations(for: "PROJ-300", allowsAI: true, link: match).map(\.kind) == [.open, .search, .ask])
        #expect(EnterRouting.destinations(for: "PROJ-300", allowsAI: true, link: match)[0].title == "Open PROJ-300 · Jira")
    }

    @Test func `another project of the same site is only offered until it was opened`() {
        var book = learned(("https://example.atlassian.net/browse/PROJ-120", "PROJ-120 Tides - Jira"))
        #expect(book.matches("WAVE-7").map(\.isSure) == [false])
        book.learn(url("https://example.atlassian.net/browse/WAVE-7"), title: "WAVE-7 Foam - Jira")
        #expect(book.matches("WAVE-8").map(\.isSure) == [true] && book.links.count == 1)
    }

    @Test func `a code of two sites lists both, the last used first`() throws {
        var book = learned(
            ("https://a.example/browse/PROJ-1", "PROJ-1 A - Jira"), ("https://b.example/t/PROJ-2/some-title", "PROJ-2 B | Linear")
        )
        let other = try #require(book.links.last)
        book.use(other.id, at: now + 60)
        #expect(
            book.matches("PROJ-9").map(\.url.absoluteString) == ["https://b.example/t/PROJ-9", "https://a.example/browse/PROJ-9"])
    }

    @Test(arguments: ["COVID-19", "UTF-8", "GPT-5", "ISO-9001", "SHA-256"])
    func `everyday words are neither learned nor caught`(word: String) {
        var book = learned(("https://news.example/topic/\(word)", "\(word) explained"))
        #expect(book.links.isEmpty)
        book.learn(url("https://example.atlassian.net/browse/PROJ-1"), title: "PROJ-1 - Jira")
        #expect(book.matches(word).isEmpty)
    }

    @Test(arguments: [
        ("https://en.example/wiki/PROJ-120", "PROJ-120"), ("http://a.example/browse/PROJ-120", "PROJ-120"),
        ("https://a.example/browse/PROJ-120", "Not found"), ("https://a.example/browse/PROJ-120", "PROJ-1201 is another"),
        ("https://a.example/invite/x/PROJ-120", "PROJ-120"), ("https://a.example/login/PROJ-120", "PROJ-120"),
        ("https://a.example/browse/PROJ-120?token=abc", "PROJ-120"), ("https://me:pass@a.example/browse/PROJ-120", "PROJ-120"),
    ]) func `errors, secrets and unsafe pages teach nothing`(address: String, title: String) {
        #expect(learned((address, title)).links.isEmpty)
    }

    @Test func `a removed one does not come back, and clearing history takes the learned ones`() {
        let page = ("https://a.example/browse/PROJ-120", "PROJ-120 A - Jira")
        var book = learned(page)
        book.remove(book.links[0].id)
        book.learn(url(page.0), title: page.1)
        #expect(book.links.isEmpty)
        var other = learned(page)
        other.forget(since: now + 1)
        #expect(other.links.count == 1)
        other.forget(since: nil)
        #expect(other.links.isEmpty)
    }

    // MARK: Every kind in the plan

    @Test(arguments: [
        ("https://shop.example/orders/5734", "order", "order 380", "https://shop.example/orders/380"),
        ("https://code.example/owner/app/pull/378", "pr", "pr #380", "https://code.example/owner/app/pull/380"),
        ("https://work.example/team/anna", "team", "team budi", "https://work.example/team/budi"),
        (
            "https://shop.example/find?q=red+shoes&sort=new", "shop", "shop blue shoes",
            "https://shop.example/find?q=blue%20shoes&sort=new"
        ),
        ("https://work.example/report/2026-12-01", "report", "report yesterday", "https://work.example/report/2026-12-23"),
        ("https://work.example/report/2026-12-01", "report", "report kemarin", "https://work.example/report/2026-12-23"),
        ("https://work.example/report/2026/12/01", "report", "report 5 nov 2025", "https://work.example/report/2025/11/05"),
        ("https://work.example/report/20261201", "report", "report 2026-02-28", "https://work.example/report/20260228"),
    ]) func `a short word and what changes open the page`(example: String, word: String, typed: String, expected: String) throws {
        let page = url(example)
        var book = QuickLinkBook()
        book.keep(try QuickLink(from: page, blanks: QuickLink.likelyBlanks(in: page), name: "X", word: word))
        let match = try #require(book.matches(typed, at: now, in: calendar).first)
        #expect(match.url.absoluteString == expected && match.isSure)
    }

    @Test func `two parts are filled in their order`() throws {
        var book = QuickLinkBook()
        let link = try QuickLink(
            from: url("https://code.example/owner/app/issues/12"), blanks: [1, 3], name: "Issues", word: "issue")
        book.keep(link)
        #expect(book.matches("issue site 15").first?.url.absoluteString == "https://code.example/owner/site/issues/15")
        #expect(link.values(in: url("https://code.example/owner/site/issues/15")) == ["site", "15"])
        #expect(link.values(in: url("https://code.example/other/site/issues/15")) == nil)
        #expect(book.matches("issue site").isEmpty)
    }

    @Test func `a plain number is only offered, and only on its own site`() throws {
        var book = QuickLinkBook()
        book.keep(try QuickLink(from: url("https://code.example/a/pull/1"), blanks: [2], name: "Pulls", word: "pr"))
        #expect(book.matches("#380", on: url("https://code.example/a")).map(\.isSure) == [false])
        #expect(book.matches("#380", on: url("https://other.example/")).isEmpty && book.matches("380").isEmpty)
    }

    @Test(arguments: [
        "../../admin", "..", ".", "a/b", "a\\b", "@evil.example", "x y", "a\u{0}b", "",
    ]) func `what is typed never leads to another place or site`(typed: String) throws {
        let name = try QuickLink(from: url("https://work.example/team/anna"), blanks: [1], name: "Team", word: "team")
        if let made = name.url(for: [typed]) {
            #expect(made.host() == "work.example" && made.path().split(separator: "/").count == 2 && made.user() == nil)
        }
        for bad in ["..", ".", "a/b", "a\\b", "x y", ""] { #expect(name.url(for: [bad]) == nil, "\(bad)") }
        let search = try QuickLink(from: url("https://shop.example/?q=a"), blanks: [0], name: "Shop", word: "shop")
        #expect(search.url(for: ["x&admin=1#y"])?.absoluteString == "https://shop.example/?q=x%26admin%3D1%23y")
    }

    @Test(arguments: [
        "http://a.example/{1}", "https://{1}.example/x", "https://a.example@evil.example/{1}", "https://a.example/x",
        "javascript:{1}",
        "https://a.example/{1}/{1}", "https://a.example/{2}", "https://a.example:{1}/x", "https://a.example/{1}{",
    ]) func `an unsafe pattern is refused, also from a file`(address: String) {
        #expect(throws: (any Error).self) {
            try QuickLink(name: "X", word: "x", address: address, blanks: [.init(.name, "a")])
        }
    }

    @Test func `there is no 30 February`() throws {
        #expect(QuickLink.date("30 feb 2026", like: "2026-12-01", at: now, in: calendar) == nil)
        #expect(QuickLink.date("besok", like: "2026-12-01", at: now, in: calendar) == "2026-12-25")
        #expect(QuickLink.date("whenever", like: "2026-12-01", at: now, in: calendar) == nil)
    }

    // MARK: The suggestion

    @Test(arguments: [
        (["https://shop.example/orders/1", "https://shop.example/orders/2", "https://shop.example/orders/9"], "order 9"),
        (["https://a.example/team/anna", "https://a.example/team/budi", "https://a.example/team/citra"], "team citra"),
        (["https://a.example/r/2026-12-01", "https://a.example/r/2026-12-02", "https://a.example/r/2026-12-03"], "a 2026-12-03"),
        (
            ["https://a.example/o/app/issues/1", "https://a.example/o/web/issues/2", "https://a.example/o/api/issues/3"],
            "issue api 3"
        ),
        (
            ["https://shop.example/f?q=red", "https://shop.example/f?q=blue", "https://shop.example/f?q=sea+green"],
            "shop sea green"
        ),
    ]) func `the same change three times is offered with the right blank`(addresses: [String], usage: String) throws {
        let two = typedAll(Array(addresses.dropLast()))
        #expect(two.suggestion(at: now) == nil)
        let found = try #require(typedAll(addresses).suggestion(at: now))
        #expect(found.usage == usage)
        for address in addresses { #expect(found.values(in: url(address)) != nil, "\(address)") }
    }

    @Test func `200 mixed addresses without a pattern suggest nothing`() {
        var numbers = SystemRandomNumberGenerator()
        let words = ["tide", "foam", "reef", "coast", "swell", "shore", "gull", "kelp"]
        var addresses: [String] = []
        for index in 0..<200 {
            let site = "site\(index % 40).example", word = words[index % 8]
            let random = String((0..<12).map { _ in "abcdefghijk0123456789".randomElement(using: &numbers)! })
            let kinds = [
                "", "news/why-the-\(word)-comes-in-\(index)-parts", "d/\(random)", word,
                "\(words[(index / 40) % 8])/\(words[(index / 8) % 8])/\(index)",
            ]
            addresses.append("https://\(site)/\(kinds[index % 5])")
        }
        var book = QuickLinkBook()
        for address in addresses {
            book.changedByHand(url(address), at: now)
            #expect(book.suggestion(at: now) == nil, "\(address)")
        }
    }

    @Test func `at most one a day, never again after no, and none after a week`() throws {
        let orders = ["https://a.example/orders/1", "https://a.example/orders/2", "https://a.example/orders/3"]
        let bills = ["https://b.example/bills/1", "https://b.example/bills/2", "https://b.example/bills/3"]
        var book = typedAll(orders)
        book.refuse(try #require(book.suggestion(at: now, in: calendar)), at: now)
        for address in bills { book.changedByHand(url(address), at: now) }
        #expect(book.suggestion(at: now, in: calendar) == nil)
        let tomorrow = now + 86400
        #expect(book.suggestion(at: tomorrow, in: calendar)?.usage == "bill 3")
        book.add(try #require(book.suggestion(at: tomorrow, in: calendar)), at: tomorrow)
        for address in orders { book.changedByHand(url(address), at: tomorrow) }
        #expect(book.suggestion(at: tomorrow + 86400, in: calendar) == nil, "no counts for good")

        var slow = QuickLinkBook()
        for (day, address) in orders.enumerated() { slow.changedByHand(url(address), at: now + Double(day) * 5 * 86400) }
        #expect(slow.suggestion(at: now + 11 * 86400) == nil)
        slow.suggests = false
        for address in orders { slow.changedByHand(url(address), at: now) }
        #expect(slow.suggestion(at: now) == nil)
    }

    @Test func `searches on a search engine are no pattern`() {
        #expect(typedAll(["red", "blue", "green"].map { "https://www.google.com/search?q=\($0)" }).suggestion(at: now) == nil)
    }

    // MARK: AI and files

    @Test func `a proposal has to lead to exactly the addresses it came from`() throws {
        let good = ["https://a.example/orders/1", "https://a.example/orders/22"].map(url)
        #expect(try QuickLink(from: good, name: "Orders", word: "order", origin: .ai).usage == "order 1")
        for bad in [
            ["https://a.example/orders/1", "https://b.example/orders/2"], ["https://a.example/a/1", "https://a.example/b/2/3"],
            ["https://a.example/a/b/1", "https://a.example/c/d/2"], ["http://a.example/orders/1"], [],
        ] {
            #expect(throws: (any Error).self) { try QuickLink(from: bad.map(url), name: "X", word: "x", origin: .ai) }
        }
    }

    @Test func `they are the same after a restart, without what is broken`() throws {
        var book = learned(("https://a.example/browse/PROJ-120", "PROJ-120 A - Jira"))
        book.keep(try QuickLink(from: url("https://a.example/orders/1"), blanks: [1], name: "Orders", word: "order"))
        let data = try JSONEncoder().encode(book)
        #expect(try JSONDecoder().decode(QuickLinkBook.self, from: data) == book)
        let bad = String(decoding: data, as: UTF8.self).replacingOccurrences(of: "orders\\/{1}", with: "{1}{1}")
        #expect(try JSONDecoder().decode(QuickLinkBook.self, from: Data(bad.utf8)).links.map(\.name) == ["Jira"])
    }

    @Test func `a page that is missing twice in a row is said once`() {
        var book = learned(("https://a.example/browse/PROJ-120", "PROJ-120 A - Jira"))
        let id = book.links[0].id
        #expect([true, false, true, true, true].map { book.arrived(id, isMissing: $0) } == [false, false, false, true, false])
    }

    @Test func `the bar lists other places of a code, and a question about it`() throws {
        let book = learned(
            ("https://a.example/browse/PROJ-1", "PROJ-1 A - Jira"), ("https://b.example/t/PROJ-2", "PROJ-2 B | Linear"))
        let matches = book.matches("PROJ-9")
        var sources = CommandBar.Sources()
        sources.links = matches
        let rows = CommandBar.items(query: "PROJ-9", mode: .address, destinations: [.link(matches[0])], from: sources)
        #expect(rows.map(\.action) == [.go(.link(matches[0])), .go(.link(matches[1]))])
        #expect(book.question("PROJ-9 what is still open?") == matches[0] && book.question("PROJ-9 open") == nil)
        #expect(book.question("waves what is still open?") == nil)
    }
}
