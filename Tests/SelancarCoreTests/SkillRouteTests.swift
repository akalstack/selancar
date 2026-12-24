import Foundation
import Testing

@testable import SelancarCore

/// How a skill reaches the services it names: a connector that is ready, a page, or nothing.
struct SkillRouteTests {
    private let jira = SkillService(
        id: "jira", name: "Jira", sites: ["jira.example"], start: URL(string: "https://jira.example/")!, connector: "jira")
    private let linear = SkillService(
        id: "linear", name: "Linear", sites: ["linear.example"], start: URL(string: "https://linear.example/")!,
        connector: "linear")
    private let docs = SkillService(
        id: "docs", name: "Docs", sites: ["docs.example"], start: URL(string: "https://docs.example/")!, connector: "docs")
    private var book: ServiceBook {
        ServiceBook(
            services: [jira, linear, docs],
            roles: [
                .init(id: "tickets", title: "Tickets", question: "Where are your tickets?", services: ["jira", "linear"]),
                .init(id: "papers", title: "Papers", question: "Where are your papers?", services: ["docs"]),
            ])
    }

    private func skill(
        connectors: [String] = [], roles: [String] = [], sites: [String] = [], all: Bool = false, needs: [String] = []
    ) -> SkillItem {
        var item = SkillItem(id: "s", name: "s", title: "S", sites: sites, opensAll: all)
        (item.connectors, item.roles, item.necessary) = (connectors, roles, needs)
        return item.filled(from: book)
    }

    private func routes(_ skill: SkillItem, _ known: SkillPlace.Known) throws -> [SkillRoute] {
        guard case .uses(let routes)? = SkillPlace.of(skill, known) else { throw Other() }
        return routes
    }
    private struct Other: Error {}

    @Test func `a connector and a site of the same app are one service with two ways`() throws {
        let one = skill(connectors: ["jira"], sites: ["jira.example"])
        #expect(one.needs.count == 1 && one.needs[0].services.count == 1)
        let ready = try routes(one, .init(connectors: ["jira": "7"]))
        #expect(ready.map(\.way) == [.connector("7")] && ready.opens == nil, "no page is opened for it")
        let page = try routes(one, .init())
        #expect(page.map(\.way) == [.page] && page.opens == jira.start)
    }

    @Test func `two connectors, one signed in and one only as a page`() throws {
        let both = skill(connectors: ["jira", "docs"], all: true), known = SkillPlace.Known(connectors: ["jira": "7"])
        #expect(try routes(both, known).map(\.way) == [.connector("7"), .page])
        #expect(try routes(both, known).opens == nil)
    }

    @Test func `a missing one is named, and a needed one stops it`() throws {
        let closed = SkillPlace.Known(mayOpen: false, connectors: ["jira": "7"])
        #expect(try routes(skill(connectors: ["jira", "docs"], all: true), closed).map(\.way) == [.connector("7"), .missing])
        #expect(SkillPlace.of(skill(connectors: ["jira", "docs"], all: true, needs: ["docs"]), closed) == .missing(["Docs"]))
        #expect(SkillPlace.of(skill(connectors: ["docs"]), closed) == .missing(["Docs"]))
    }

    @Test func `a role asks once, and the answer counts, also none`() throws {
        let two = skill(roles: ["tickets", "papers"], all: true)
        guard case .asks(let need)? = SkillPlace.of(two, .init()) else { throw Other() }
        #expect(need.question == "Where are your tickets?" && need.services.count == 2)
        #expect(try routes(two, .init(roles: ["tickets": "linear"])).map(\.name) == ["Linear", "Docs"])
        #expect(try routes(two, .init(roles: ["tickets": ""])).map(\.way) == [.missing, .page])
        #expect(try routes(two, .init(connectors: ["linear": "3"])).first?.way == .connector("3"), "the one signed in to")
        #expect(try routes(two, .init(visited: ["jira"])).first?.service == jira)
        #expect(SkillPlace.of(skill(roles: ["tickets"]), .init(roles: ["tickets": ""])) == .missing(["Tickets"]))
    }

    @Test func `one can be left out of a message, and a page chosen by hand counts before the connector`() throws {
        let tab = TabID(), tabs = [(id: tab, url: URL(string: "https://jira.example/PROJ-120")!)]
        let both = skill(connectors: ["jira", "docs"], all: true)
        #expect(try routes(both, .init(off: ["docs"])).map(\.isUsed) == [true, false])
        let one = skill(connectors: ["jira"]), ready = ["jira": "7"]
        let chosen = try routes(one, .init(chosen: .tab(tab), tabs: tabs, connectors: ready))
        #expect(chosen.first?.way == .page && chosen.tabs == [tab])
        #expect(try routes(one, .init(inView: tab, tabs: tabs, connectors: ready)).tabs == [tab], "what is in view goes along")
        #expect(try routes(one, .init(tabs: tabs, connectors: ready)).tabs.isEmpty, "another tab does not")
    }

    @Test func `a skill with a role is offered on the pages of its services alone`() {
        let one = skill(roles: ["papers"])
        #expect(SkillItem.offered([one], on: URL(string: "https://docs.example/a")) == [one])
        #expect(SkillItem.offered([one], on: URL(string: "https://news.example/")).isEmpty)
    }
}
