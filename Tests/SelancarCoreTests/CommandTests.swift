import Foundation
import Testing
@testable import SelancarCore

struct CommandSearchTests {
    private func titles(_ query: String, _ change: (inout CommandBar.Sources) -> Void = { _ in }) -> [String] {
        var sources = CommandBar.Sources()
        sources.commands = BrowserCommand.allCases
        sources.settings = SettingsPlace.allCases
        change(&sources)
        return CommandBar.items(query: query, mode: .commands, destinations: [], from: sources).map(\.title)
    }

    @Test(arguments: [
        ("relaod", "Reload Page"), ("spilt", "Open Side by Side"), ("grop", "New Group with Tab"), ("setings", "Settings"),
        ("side by", "Open Side by Side"), ("nt", "New Tab"), ("horizontal", "Tabs on Top or in Sidebar"),
        ("sidbar", "Show or Hide Sidebar"),
        ("palete", "Commands…"), ("compct", "Compact or Comfortable Tabs"), ("theme", "Light and Dark"),
        ("shortcut", "Shortcuts"),
    ])
    func `typos and other words find the command`(query: String, expected: String) {
        #expect(titles(query).prefix(3).contains(expected), "\(query): \(titles(query).prefix(4))")
    }

    @Test func `short or strange words do not match by accident`() {
        #expect(titles("xqz").isEmpty && titles("tba").isEmpty && titles("weather in jakarta").isEmpty)
    }

    @Test func `what is used often comes first, among equal matches`() {
        var usage = CommandUsage()
        #expect(titles("").first == "New Tab")
        for _ in 0..<3 { usage.use(.separatePages) }
        usage.use(.reload)
        #expect(titles("") { $0.usage = usage }.prefix(2) == ["Separate Pages", "Reload Page"])
        #expect(titles("move page") { $0.usage = usage }.first == "Move Page Left")
        for _ in 0..<2 { usage.use(.movePageDown) }
        #expect(titles("move page") { $0.usage = usage }.first == "Move Page Down")
        #expect(titles("new tab") { $0.usage = usage }.first == "New Tab", "a better match still wins")
        for _ in 0..<200 { usage.use(.reload) }
        #expect(usage[.separatePages] == 0, "old habits fade")
    }

    @Test func `groups are places to move a tab to`() {
        let group = TabGroup(id: TabGroup.ID(), name: "Trip", color: .blue)
        #expect(titles("trip") { $0.groups = [group] }.first == "Move Tab to “Trip”")
        #expect(titles("move tab") { $0.groups = [group] }.contains("Move Tab to “Trip”"))
    }

    @Test func `each row shows the keys the person chose`() {
        var sources = CommandBar.Sources()
        sources.commands = [.reload]
        sources.shortcuts.set(Shortcut("5", [.control, .command]), for: .reload)
        #expect(CommandBar.items(query: "", mode: .commands, destinations: [], from: sources).first?.detail == "⌃⌘5")
    }

    @Test(arguments: [3, 40, 2000]) func `a bookmark that is in two folders is found once, however many there are`(count: Int) {
        let pages = (0..<count).map { Bookmark("Wave \($0)", url: URL(string: "https://wave.example/\($0)")!) }
        let copies = pages.map { Bookmark($0.title, url: $0.url!) }
        let all = Bookmarks([Bookmark(folder: "One", pages), Bookmark(folder: "Two", copies)]).found
        let found = CommandBar.bookmarks(for: "wave", in: all)
        #expect(found.map(\.bookmark.url) == pages.prefix(10).map(\.url))
    }

    // MARK: Order

    private let pages = [
        RecentPage(url: URL(string: "https://www.example.com/")!, title: "Example", visits: 9),
        RecentPage(url: URL(string: "http://example.com")!, title: "Example", visits: 2),
        RecentPage(url: URL(string: "https://example.com/mail")!, title: "Mail of Example"),
    ]
    private let ofSite = (0..<5).map {
        SkillItem(id: "tool-\($0)", name: "tool-\($0)", title: "Tidy \($0)", sites: ["example.com"])
    }

    private func rows(_ query: String, often: [String] = [], _ change: (inout CommandBar.Sources) -> Void = { _ in })
        -> [CommandBarItem]
    {
        var sources = CommandBar.Sources()
        sources.commands = BrowserCommand.allCases
        sources.settings = SettingsPlace.allCases
        sources.found = pages
        sources.skills = ofSite
        change(&sources)
        return CommandBar.items(
            query: query, mode: .commands,
            destinations: EnterRouting.destinations(for: query, frequentSites: often, allowsAI: true), from: sources)
    }

    @Test(arguments: ["example.com", "https://www.example.com/", "http://example.com", "open example.com"])
    func `Return opens the address that was typed, and its page is listed once`(query: String) throws {
        let tab = BrowserTab(id: TabID(), url: URL(string: "https://example.com/open")!, title: "Open one")
        let found = rows(query) { $0.tabs = [tab] }
        guard case .go(.open(let url)) = try #require(found.first).action else { Issue.record("\(found[0])"); return }
        #expect(url.siteName == "example.com" && found[0].title == "Example")
        #expect(found.count { $0.title == "Example" } == 1)
        #expect(found.dropFirst().prefix(4).map(\.title) == ["Open one", "Mail of Example", "Tidy 0", "Tidy 1"])
        #expect(!found.contains { $0.title == "Tidy 2" })
    }

    @Test func `a site that is visited often comes first, unless something is called so`() {
        let often = ["example.com"]
        #expect(rows("example", often: often).first?.title == "Example")
        let macro = rows("example", often: often) { $0.macros = [(Macro.ID(), "Example of the day")] }
        #expect(macro.first?.title == "Example of the day")
        #expect(macro.contains { $0.title == "Example" })
    }

    @Test func `a skill that only fits by its site stands below the places to go and the names`() throws {
        let titles = rows("example").map(\.title)
        let skill = try #require(titles.firstIndex(of: "Tidy 0"))
        #expect(try #require(titles.firstIndex(of: "Mail of Example")) < skill)
        let named = rows("tidy 3").map(\.title)
        #expect(named.first == "Tidy 3")
    }

    @Test func `typos`() {
        #expect(CommandBar.typos("reload", "reload") == 0 && CommandBar.typos("relaod", "reload") == 1)
        #expect(CommandBar.typos("abc", "") == 3 && CommandBar.typos("kitten", "sitting") == 3)
    }
}

struct ShortcutTests {
    @Test func `the defaults are valid and nobody shares keys`() {
        let all = BrowserCommand.allCases.compactMap(\.defaultShortcut)
        #expect(Set(all).count == all.count)
        for command in BrowserCommand.allCases where command != .settings {
            #expect(command.defaultShortcut?.problem == nil, "\(command)")
        }
    }

    @Test(arguments: BrowserCommand.allCases.compactMap(\.defaultShortcut) + [Shortcut("+", [.shift, .command])])
    func `keys survive being saved`(shortcut: Shortcut) { #expect(Shortcut(text: shortcut.text) == shortcut) }

    @Test func `labels look like those of macOS`() {
        #expect(Shortcut("t", [.command, .shift]).label == "⇧⌘T")
        #expect(Shortcut("tab", [.shift, .control]).label == "⌃⇧⇥")
        #expect(Shortcut(text: "hyper+t") == nil && Shortcut(text: "cmd+nothing") == nil && Shortcut(text: "") == nil)
    }

    @Test func `keys belong to one command`() {
        var map = ShortcutMap()
        #expect(map.command(for: Shortcut("t")) == .newTab)
        let previous = map.set(Shortcut("t"), for: .reload)
        #expect(previous == .newTab && map[.newTab] == nil && map[.reload] == Shortcut("t"))
        #expect(map.command(for: Shortcut("t")) == .reload && map.command(for: Shortcut("r")) == nil)
        #expect(ShortcutMap(saved: map.saved) == map)
        map.reset(.newTab)
        #expect(map[.newTab] == Shortcut("t") && map[.reload] == nil)
        map.set(nil, for: .back)
        #expect(map[.back] == nil && map.isChanged(.back))
        map.resetAll()
        #expect(!map.hasChanges && map[.back] == Shortcut("["))
        #expect(ShortcutMap(saved: ["gone": "cmd+x", "reload": "???"]) == ShortcutMap())
    }

    @Test func `keys that belong to others are refused`() {
        #expect(Shortcut("k", []).problem == .needsModifier && Shortcut("k", .shift).problem == .needsModifier)
        #expect(Shortcut("c").problem == .reserved && Shortcut("q").problem == .reserved && Shortcut("3").problem == .reserved)
        #expect(Shortcut("k").problem == nil)
    }
}
