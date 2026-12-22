import Foundation
import Testing
@testable import SelancarCore

struct TabGroupTests {
    var list = TabList()

    private var titles: String { list.tabs.map(\.title).joined() }

    private mutating func open(_ titles: String) -> [TabID] { titles.map { list.open(url: nil, title: String($0)) } }

    @Test mutating func `grouping gathers tabs where the first one is`() throws {
        let ids = open("abcdef")
        let group = list.group([ids[4], ids[1], ids[3]], name: "Trip")!
        #expect(titles == "abdecf")
        #expect(list.tabs(in: group) == [ids[1], ids[3], ids[4]])
        #expect(list.groups.map(\.name) == ["Trip"])
        #expect(list.activeID == ids[5], "the page in view stays")
        let none = list.group([])
        #expect(none == nil)
    }

    @Test mutating func `each new group gets a color of its own`() {
        let ids = open("abcdef")
        for id in ids { list.group([id]) }
        #expect(Set(list.groups.map(\.color)).count == 6)
    }

    @Test mutating func `a group without tabs is gone`() throws {
        let ids = open("abcd")
        let group = list.group([ids[1], ids[2]])!
        list.close(ids[1])
        #expect(list.groups.count == 1)
        list.removeFromGroup([ids[2]])
        #expect(list.groups.isEmpty && titles == "acd")
        #expect(list[group: group] == nil)
    }

    @Test mutating func `while dragging, an empty group waits`() throws {
        let ids = open("abc")
        let group = list.group([ids[1]])!
        list.move([ids[1]], to: TabSlot(.list, 0), keepsEmptyGroups: true)
        #expect(list.groups.count == 1 && titles == "bac")
        #expect(list.outline().rows.count == 5)
        list.move([ids[1]], to: TabSlot(.group(group), 0), keepsEmptyGroups: true)
        #expect(titles == "abc" && list.tabs(in: group) == [ids[1]])
        list.move([ids[1]], to: TabSlot(.list, 9), keepsEmptyGroups: true)
        list.removeEmptyGroups()
        #expect(list.groups.isEmpty)
    }

    @Test mutating func `a group moves as one, and ungrouping leaves the tabs in place`() throws {
        let ids = open("abcde")
        let group = list.group([ids[1], ids[2]])!
        list.move(group, to: 0)
        #expect(titles == "bcade")
        list.move(group, to: 99)
        #expect(titles == "adebc")
        list.ungroup(group)
        #expect(titles == "adebc" && list.groups.isEmpty && list.tabs.allSatisfy { $0.groupID == nil })
    }

    @Test mutating func `pinning takes a tab out of its group`() throws {
        let ids = open("abc")
        let group = list.group([ids[1], ids[2]])!
        list.setPinned(true, ids[2])
        #expect(titles == "cab" && list[ids[2]]?.groupID == nil && list.tabs(in: group) == [ids[1]])
    }

    @Test mutating func `a link opens inside the group of its page`() throws {
        let ids = open("abc")
        let group = list.group([ids[0], ids[1]])!
        list.open(url: nil, title: "x", opener: ids[0])
        list.open(url: nil, title: "y", opener: ids[0])
        #expect(titles == "axybc")
        #expect(list.tabs(in: group).count == 4)
    }

    @Test mutating func `a folded group shows its heading, and the tab in view`() throws {
        let ids = open("abcd")
        let group = list.group([ids[1], ids[2]])!
        list.setFolded(true, group)
        list.select(ids[0])
        #expect(list.outline().tabs == [ids[0], ids[3]])
        #expect(list.outline().members[group] == [ids[1], ids[2]])
        list.selectNeighbor(offset: 1)
        #expect(list.activeID == ids[3], "folded tabs are skipped")
        list.select(ids[2])
        #expect(list.outline().tabs == [ids[0], ids[2], ids[3]])
    }

    @Test mutating func `closing the tab in view does not open a folded group`() throws {
        let ids = open("abcd")
        let group = list.group([ids[2], ids[3]])!
        list.setFolded(true, group)
        list.select(ids[1])
        list.close(ids[1])
        #expect(list.activeID == ids[0])
    }

    @Test mutating func `closing several at once comes back in one step, with groups and split views`() throws {
        let ids = open("abcdef")
        let group = list.group([ids[1], ids[2]], name: "Work", color: .pink)!
        list.openSideBySide([ids[3], ids[4]])
        list.setPinned(true, ids[0])
        list.select(ids[4])
        let before = list
        list.close([ids[0], ids[1], ids[2], ids[4]])
        #expect(titles == "df" && list.activeID == ids[3] && list.groups.isEmpty && list.split(of: ids[3]) == nil)
        let back = list.reopen()
        #expect(back == [ids[0], ids[1], ids[2], ids[4]])
        #expect(list.tabs.map(\.id) == before.tabs.map(\.id))
        #expect(list[group: group] == before[group: group])
        #expect(list.split(of: ids[3])?.panes == [ids[3], ids[4]])
        #expect(list.activeID == ids[4])
        #expect(!list.canReopen)
    }

    @Test mutating func `closed tabs find their neighbours after the list changed`() {
        let ids = open("abcdef")
        list.close([ids[2], ids[3]])
        list.move(ids[1], to: TabSlot(.list, 9))
        #expect(titles == "aefb")
        list.reopen()
        #expect(titles == "aefbcd")
    }

    @Test mutating func `a drag that is cancelled leaves no trace, and keeps news from pages`() throws {
        let ids = open("abcd")
        list.group([ids[1]], name: "Work")
        let before = list
        list.move([ids[1]], to: TabSlot(.list, 0), keepsEmptyGroups: true)
        list.update(ids[2], url: nil, title: "news")
        list.arrange(like: before)
        #expect(titles == "abnewsd" && list.groups == before.groups && list[ids[1]]?.groupID != nil)
    }

    @Test mutating func `the keyboard moves a tab into a group, through it and out again`() throws {
        let ids = open("abcd")
        list.group([ids[1], ids[2]], name: "Work")
        var seen: [String] = []
        for _ in 0..<5 {
            list.shift([ids[0]], by: 1)
            seen.append(titles + (list[ids[0]]?.groupID == nil ? "" : "*"))
        }
        #expect(seen == ["abcd*", "bacd*", "bcad*", "bcad", "bcda"])
        list.shift([ids[0]], by: 1)
        #expect(titles == "bcda", "it stops at the end")
        list.shift([ids[0]], by: -1)
        #expect(titles == "bcad")
    }

    @Test mutating func `tabs in Earlier can be grouped, and are back in the list then`() {
        let ids = open("abc")
        list.sweep(olderThan: 60, now: .now.addingTimeInterval(120))
        #expect(list[ids[0]]?.isEarlier == true)
        #expect(list.group([ids[0], ids[1]], name: "Work") != nil)
        #expect(list[ids[0]]?.isEarlier == false && list.outline().tabs == ids)
    }

    @Test mutating func `the list survives being saved`() throws {
        let ids = open("abcdef")
        list.group([ids[1], ids[2]], name: "Work")
        list.openSideBySide([ids[3], ids[4]])
        list.setHome(URL(string: "https://mail.example")!, ids[0])
        let copy = try JSONDecoder().decode(TabList.self, from: JSONEncoder().encode(list))
        #expect(copy.tabs == list.tabs && copy.groups == list.groups && copy.activeID == list.activeID)
        #expect(copy.split(of: ids[3]) == list.split(of: ids[3]))
    }

    @Test mutating func `an App stays when it is left, a pinned tab does not become one by itself`() {
        let ids = open("abc")
        list.setHome(URL(string: "https://mail.example")!, ids[2])
        #expect(list[ids[2]]?.isApp == true && titles == "cab")
        list.select(ids[2])
        list.leave(ids[2])
        #expect(list.activeID == ids[0] && list.tabs.count == 3)
        list.setPinned(false, ids[2])
        #expect(list[ids[2]]?.isApp == false)
    }

    // MARK: Earlier

    @Test mutating func `unused tabs go to Earlier and return to their place`() throws {
        let start = Date(timeIntervalSince1970: 0), day = 86_400.0
        let ids = "abcdef".map { list.open(url: nil, title: String($0), at: start) }
        list.setPinned(true, ids[0])
        let group = list.group([ids[1], ids[2]])!
        list.select(ids[5], at: start + 2 * day)
        list.select(ids[4], at: start + 2 * day)
        let now = start + 4 * day
        #expect(Set(list.old(olderThan: 3 * day, now: now)) == [ids[1], ids[2], ids[3]])
        list.sweep(olderThan: 3 * day, now: now, keeping: [ids[3]])
        #expect(list.tabs.filter(\.isEarlier).map(\.id) == [ids[1], ids[2]])
        #expect(titles == "abcdef", "everything keeps its place")
        #expect(
            list.outline().rows == [
                .unit(.init(tabs: [ids[3]], group: nil)), .unit(.init(tabs: [ids[4]], group: nil)),
                .unit(.init(tabs: [ids[5]], group: nil)), .newTab, .earlier(count: 2, isOpen: false),
            ])
        #expect(list.outline(isEarlierOpen: true).rows.count == 7)
        list.select(ids[2], at: now)
        #expect(list[ids[2]]?.isEarlier == false && list[ids[2]]?.groupID == group)
        #expect(list.outline().members[group] == [ids[2]])
        // Slots count only what is seen.
        list.move(ids[5], to: TabSlot(.group(group), 0))
        #expect(titles == "abfcde")
        list.sweep(olderThan: nil)
        #expect(list.tabs.allSatisfy { !$0.isEarlier })
    }

    @Test mutating func `leaving a tab counts as using it`() {
        let start = Date(timeIntervalSince1970: 0)
        let ids = "ab".map { list.open(url: nil, title: String($0), at: start) }
        list.select(ids[0], at: start + 10_000)
        #expect(list[ids[1]]?.lastUsed == start + 10_000)
    }
}

struct TabSelectionTests {
    var list = TabList()
    var selection = TabSelection()
    var ids: [TabID] = []

    init() { ids = "abcdefgh".map { list.open(url: nil, title: String($0)) }; list.select(ids[2]) }

    private func row(_ index: Int) -> TabOutline.RowID { .unit(ids[index]) }

    @Test mutating func `shift takes everything from the tab in view to the clicked one`() {
        selection.extend(to: row(5), in: list.outline(), active: list.activeID)
        #expect(selection.ids == Set(ids[2...5]))
        selection.extend(to: row(0), in: list.outline(), active: list.activeID)
        #expect(selection.ids == Set(ids[0...2]), "the start stays")
    }

    @Test mutating func `command adds and removes one, and begins with the tab in view`() {
        let outline = list.outline()
        selection.toggle(row(5), in: outline, active: ids[2])
        #expect(selection.ids == [ids[2], ids[5]])
        selection.toggle(row(7), in: outline, active: ids[2])
        selection.toggle(row(5), in: outline, active: ids[2])
        #expect(selection.ids == [ids[2], ids[7]])
        selection.extend(to: row(3), in: outline, active: ids[2])
        #expect(selection.ids == Set(ids[3...5]), "a range begins at the tab clicked last")
        selection.clear()
        selection.toggle(row(5), in: outline, active: ids[2])
        selection.toggle(row(5), in: outline, active: ids[2])
        #expect(selection.isEmpty, "only the tab in view is no selection")
    }

    @Test mutating func `a folded group counts as all its tabs`() {
        let group = list.group([ids[4], ids[5]])!
        list.setFolded(true, group)
        let outline = list.outline()
        selection.toggle(.group(group), in: outline, active: ids[2])
        #expect(selection.ids == [ids[2], ids[4], ids[5]])
        selection.clear()
        selection.extend(to: row(6), in: outline, active: ids[2])
        #expect(selection.ids == Set(ids[2...6]))
    }

    @Test mutating func `a split view is one item`() {
        list.openSideBySide([ids[4], ids[5]])
        selection.toggle(.unit(ids[4]), in: list.outline(), active: ids[2])
        #expect(selection.ids == [ids[2], ids[4], ids[5]])
    }

    @Test mutating func `the arrow keys move, and extend with shift`() {
        let outline = list.outline()
        selection.beginKeyboard(in: outline, active: ids[2])
        selection.moveCursor(by: 1, extending: true, in: outline, active: ids[2])
        selection.moveCursor(by: 1, extending: true, in: outline, active: ids[2])
        #expect(selection.ids == Set(ids[2...4]) && selection.cursor == row(4))
        selection.moveCursor(by: -1, extending: true, in: outline, active: ids[2])
        #expect(selection.ids == Set(ids[2...3]))
        selection.moveCursor(by: 1, extending: false, in: outline, active: ids[2])
        #expect(selection.isEmpty && selection.cursor == row(4))
        for _ in 0..<20 { selection.moveCursor(by: 1, extending: false, in: outline, active: ids[2]) }
        #expect(selection.cursor == .newTab)
        selection.selectAll(in: outline)
        #expect(selection.ids == Set(ids))
    }

    @Test mutating func `closed tabs leave the selection`() {
        selection.selectAll(in: list.outline())
        list.close([ids[0], ids[1]])
        selection.keep(Set(list.tabs.map(\.id)), in: list.outline())
        #expect(selection.ids == Set(ids[2...]))
        #expect(Set(selection.targets(for: ids[3], in: list.outline())) == Set(ids[2...]))
    }

    @Test mutating func `an action on a tab outside the selection is about that tab only`() {
        selection.toggle(row(5), in: list.outline(), active: ids[2])
        #expect(selection.targets(for: ids[0], in: list.outline()) == [ids[0]])
    }
}

struct TabSuggestionTests {
    var list = TabList()
    private let search = URL(string: "https://duckduckgo.com/?q=surf+camps+bali&t=h")!

    private mutating func results(_ count: Int, of url: URL, _ title: String) -> (TabID, [TabID]) {
        let source = list.open(url: url, title: title)
        let origin = TabOrigin(tab: source, url: url, title: title)
        return (
            source,
            (0..<count).map {
                list.open(
                    url: URL(string: "https://camp\($0).example"), title: "Camp \($0)", opener: source, origin: origin,
                    activate: false)
            }
        )
    }

    @Test mutating func `three tabs from one search make a suggestion, two do not`() throws {
        let (source, two) = results(2, of: search, "surf camps bali at DuckDuckGo")
        var suggester = TabSuggester()
        #expect(suggester.suggestion(for: list) == nil)
        let third = list.open(url: nil, opener: source, origin: TabOrigin(tab: source, url: search, title: ""), activate: false)
        let found = try #require(suggester.suggestion(for: list))
        #expect(found.name == "Surf camps bali")
        #expect(found.tabs == [source] + two + [third])
        suggester.refuse(found)
        #expect(suggester.suggestion(for: list) == nil, "the same one is not offered twice")
    }

    @Test mutating func `a page that moved on is not part of its group`() throws {
        let (source, links) = results(3, of: search, "surf")
        list.update(source, url: URL(string: "https://news.example"), title: "News")
        #expect(TabSuggester().suggestion(for: list)?.tabs == links)
    }

    @Test mutating func `refusing one kind a few times ends it, the other kind goes on`() throws {
        var suggester = TabSuggester()
        for index in 0..<TabSuggester.patience {
            _ = results(3, of: URL(string: "https://duckduckgo.com/?q=number\(index)")!, "x")
            suggester.refuse(try #require(suggester.suggestion(for: list)))
        }
        _ = results(3, of: search, "surf")
        #expect(suggester.suggestion(for: list) == nil)
        _ = results(3, of: URL(string: "https://reef.example")!, "Reef map: every break in Bali - Surfer")
        #expect(suggester.suggestion(for: list)?.name == "Reef map")
        let saved = try JSONDecoder().decode(TabSuggester.self, from: JSONEncoder().encode(suggester))
        #expect(saved.suggestion(for: list)?.origin.kind == .page)
    }

    @Test mutating func `grouped and pinned tabs are left alone`() {
        let (_, links) = results(3, of: search, "surf")
        list.group([links[0]])
        #expect(TabSuggester().suggestion(for: list) == nil)
    }

    @Test func `long names are cut at a word`() {
        #expect(TabSuggester.short("the ten best places to learn surfing this year") == "The ten best places to learn")
        #expect(TabSuggester.short("Inbox") == "Inbox")
    }

    @Test(arguments: [
        ("https://www.google.com/search?q=wave+pool&hl=en", "wave pool"), ("https://duckduckgo.com/?q=a%2Bb", "a b"),
        ("https://www.google.com/maps?q=", nil), ("https://example.com/?q=x", nil),
        ("https://search.yahoo.com/search?p=tide", "tide"),
    ])
    func `search words`(address: String, words: String?) { #expect(URL(string: address)?.searchWords == words) }

    @Test(arguments: [
        ("(3) Inbox", Unread.count(3)), ("Inbox (12) - me@example.com - Mail", .count(12)), ("[2] Chat", .count(2)),
        ("(1,204) Feed", .count(1204)), ("• general | Chat", .some), ("Inbox", nil), ("Dune (2021) - Films", nil),
        ("Top films (2024)", nil), ("The best phones of the year (12 reviewed)", nil), ("*", nil), ("(0) Inbox", nil),
        ("How to fold a map (7) and more", nil), ("(99+) Notifications", .count(99)),
    ])
    func `unread counts in titles`(title: String, expected: Unread?) { #expect(Unread(title: title) == expected) }

    @Test func `unread icons`() {
        #expect(Unread(title: "Chat", icon: URL(string: "https://a.example/favicon-unread.png")) == .some)
        #expect(Unread(title: "Chat", icon: URL(string: "https://a.example/favicon.ico")) == nil)
        #expect(Unread.count(120).label == "99+")
    }
}
