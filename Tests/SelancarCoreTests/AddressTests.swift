import Foundation
import Testing
@testable import SelancarCore

struct AddressTests {
    @Test(arguments: [
        ("example.com", "https://example.com"),
        ("  example.com  ", "https://example.com"),
        ("example.com/a?b=c#d", "https://example.com/a?b=c#d"),
        ("example.com:8443/x", "https://example.com:8443/x"),
        ("http://example.com", "http://example.com"),
        ("HTTPS://Example.com", "HTTPS://Example.com"),
        ("localhost", "http://localhost"),
        ("localhost:3000/app", "http://localhost:3000/app"),
        ("127.0.0.1:8080", "http://127.0.0.1:8080"),
        ("file:///tmp/a.html", "file:///tmp/a.html"),
        ("about:blank", "about:blank"),
    ])
    func `opens as an address`(text: String, expected: String) {
        #expect(AddressInput(text) == .address(URL(string: expected)!))
    }

    @Test(arguments: [
        "selancar", "what is surfing", "example.com is down", "3.14", "a@b.com", "javascript:alert(1)",
        "data:text/html,hi", "mailto:a@b.com", "https://", "foo..com", "-a.com", "example.com:99999",
        "256.1.1.1", "c++", "note:to self", "?", "/",
    ])
    func `becomes a search`(text: String) {
        guard case .search(let words, let url) = AddressInput(text) else {
            Issue.record("\(text) was not a search")
            return
        }
        #expect(words == text)
        #expect(url.host() == "duckduckgo.com")
    }

    @Test func `empty text does nothing`() {
        #expect(AddressInput("") == nil)
        #expect(AddressInput(" \n ") == nil)
    }

    @Test func `search text is encoded`() {
        #expect(AddressInput.searchURL(for: "c++ & café").absoluteString == "https://duckduckgo.com/?q=c%2B%2B%20%26%20caf%C3%A9")
    }

    @Test func `short site names`() {
        #expect(URL(string: "https://www.example.com/a")!.siteName == "example.com")
        #expect(URL(string: "http://localhost:3000/a")!.siteName == "localhost:3000")
        #expect(URL(string: "file:///tmp/a.html")!.siteName == "a.html")
    }

    @Test func `only pages that come without protection over a network are insecure`() {
        for (address, isInsecure) in [
            ("http://example.com", true), ("https://example.com", false), ("http://localhost:3000", false),
            ("http://127.0.0.1:8080", false), ("http://192.168.1.1", true), ("file:///tmp/a.html", false),
        ] {
            #expect(URL(string: address)!.isInsecure == isInsecure, "\(address)")
        }
    }

    @Test func `the letter of a site is that of its name, not of its language`() {
        let letters = [
            "en.wikipedia.org": "W", "example.com": "E", "news.bbc.co.uk": "B", "m.tokopedia.com": "T", "x.com": "X",
            "localhost:3000": "L", "127.0.0.1:8080": "1", "Mr. Surf": "M", "": "",
        ]
        for (site, letter) in letters { #expect(site.siteLetter == letter, "\(site)") }
    }
}

struct CommandBarTests {
    private func tabs(_ titles: String...) -> [BrowserTab] {
        var list = TabList()
        for title in titles { list.open(url: URL(string: "https://\(title.lowercased()).com"), title: title) }
        return list.tabs
    }

    private func actions(
        _ query: String, _ mode: CommandBarMode, _ tabs: [BrowserTab] = [], ai: Bool = true
    ) -> [CommandBarItem.Action] {
        CommandBar.items(
            query: query, mode: mode, destinations: EnterRouting.destinations(for: query, allowsAI: ai), tabs: tabs,
            commands: BrowserCommand.allCases.filter { ai || $0.feature == nil }
        ).map(\.action)
    }

    @Test func `typed text is not listed twice`() {
        let open = tabs("Example")
        #expect(actions("example", .address, open) == [.switchTo(open[0].id)])
        #expect(actions("weather jakarta", .address, open).isEmpty)
    }

    @Test func `commands come first in command mode`() {
        #expect(actions("", .commands).allSatisfy { if case .run = $0 { true } else { false } })
        #expect(actions("reload", .commands).first == .run(.reload))
        #expect(
            actions("nothing like it", .commands).first
                == .go(.search("nothing like it", AddressInput.searchURL(for: "nothing like it"))))
    }

    @Test(arguments: ["", "a", "chat", "ai", "stop", "how do I fix this"])
    func `without AI nothing in the bar mentions it`(query: String) {
        for mode in [CommandBarMode.address, .commands] {
            for action in actions(query, mode, ai: false) {
                if case .run(let command) = action { #expect(command.feature == nil) }
                if case .go(let destination) = action { #expect(destination.kind != .ask) }
            }
        }
    }

    @Test func `every command that mentions AI belongs to a switch`() {
        for command in BrowserCommand.allCases {
            let mentions = ["AI", "Chat"].contains { command.title.contains($0) }
            #expect(mentions == (command.feature != nil), "\(command.title)")
        }
    }

    @Test func `before typing the address bar shows places and no commands`() {
        let open = tabs("One")
        let pages = ["one.com", "rare.com", "often.com"].map {
            RecentPage(url: URL(string: "https://\($0)")!, title: $0, visits: $0 == "often.com" ? 4 : 1)
        }
        func made(_ query: String) -> [CommandBarItem.Action] {
            CommandBar.items(
                query: query, mode: .address, destinations: [], tabs: open, pages: pages, commands: BrowserCommand.allCases
            ).map(\.action)
        }
        #expect(made("") == [.switchTo(open[0].id), .openPage(pages[2].url), .openPage(pages[1].url)])
        #expect(made("rare") == [.openPage(pages[1].url)])
        #expect(made("close").contains(.run(.closeTab)))
        #expect(Set(BrowserCommand.allCases.map(\.symbol)).count == BrowserCommand.allCases.count, "each has its own icon")
    }

    @Test func `an empty query shows open tabs first`() {
        let open = tabs("One", "Two")
        #expect(actions("", .address, open).prefix(2) == [.switchTo(open[0].id), .switchTo(open[1].id)])
    }

    @Test func `better matches rank higher and ids stay unique`() {
        #expect(CommandBar.score("Reload Page", "re") == 3)
        #expect(CommandBar.score("Reload Page", "pa") == 2)
        #expect(CommandBar.score("Reload Page", "load") == 1)
        #expect(CommandBar.score("Reload Page", "x") == nil)
        let all = actions("e", .commands, tabs("A", "Bee", "Cee"))
        #expect(Set(all).count == all.count)
        #expect(all.count <= CommandBar.limit)
    }
}

struct ShellLayoutTests {
    private let window = CGSize(width: 1200, height: 800)

    @Test func `the AI button is inside its panel, next to the page`() {
        for sidebar in [true, false] {
            let layout = ShellLayout(window: window, isSidebarOpen: sidebar, isAssistantOpen: true)
            #expect(layout.assistantPanel.contains(layout.assistantButton))
            #expect(!layout.page.intersects(layout.assistantPanel))
        }
    }

    @Test(arguments: TabLayout.allCases, [true, false])
    func `buttons in a corner have the same gap on both sides`(tabs: TabLayout, isFullScreen: Bool) {
        let layout = ShellLayout(
            window: window, tabs: tabs, isSidebarOpen: true, isAssistantOpen: true, isFullScreen: isFullScreen)
        let panel = layout.assistantPanel, button = layout.assistantButton
        #expect(button.minY - panel.minY == Corner.gap && panel.maxX - button.maxX == Corner.gap)
        #expect(Corner.radius(in: 14) == 10)
        #expect(button.midY == layout.navigation.midY && button.midY == layout.addressBar.midY)
        // The mark macOS puts around the window buttons of a recorded window ends at 87.5.
        let first = tabs == .vertical ? layout.sidebarButton : layout.tabArea(contentWidth: 100)
        #expect(isFullScreen ? first.minX == ShellLayout.margin + Corner.gap : first.minX > 88)
        var closed = layout
        closed.isAssistantOpen = false
        #expect(closed.assistantButton == button)
    }

    @Test(arguments: [720.0, 900, 1200, 2400], [true, false])
    func `toolbar parts never overlap`(width: Double, assistant: Bool) {
        for sidebar in [true, false] {
            let layout = ShellLayout(
                window: CGSize(width: width, height: 600), isSidebarOpen: sidebar, isAssistantOpen: assistant)
            #expect(!layout.addressBar.intersects(layout.navigation))
            #expect(!layout.sidebarButton.intersects(layout.navigation))
            if !assistant { #expect(!layout.addressBar.intersects(layout.assistantButton)) }
            #expect(CGRect(x: 0, y: 0, width: width, height: 600).contains(layout.commandBar(height: 300)))
            let open = layout.openAddressBar(height: layout.addressBar.height)
            #expect(CGRect(x: 0, y: 0, width: width, height: 600).contains(open))
            if layout.addressBar.width >= 320 { #expect(open == layout.addressBar, "typing must not move the bar") }
        }
    }

    @Test(arguments: TabLayout.allCases, [true, false])
    func `the chat, its input and the page share the window`(tabs: TabLayout, sidebar: Bool) {
        for size in [CGSize(width: 760, height: 480), CGSize(width: 1280, height: 820), CGSize(width: 2560, height: 1400)] {
            func layout(_ view: TabPlace.View, _ hasPage: Bool, panel: Bool = true) -> ShellLayout {
                ShellLayout(
                    window: size, tabs: tabs, isSidebarOpen: sidebar, isAssistantOpen: panel, view: view, hasPage: hasPage)
            }
            for each in [layout(.start, false), layout(.chat, false), layout(.chat, true), layout(.page, true)] {
                #expect(CGRect(origin: .zero, size: size).contains(each.input()))
                #expect(each.view == .start || each.chat().contains(each.input()))
            }
            let full = layout(.chat, true), side = layout(.page, true)
            // The page and the chat touch the same moving edge at both ends.
            #expect(full.chat().minX - full.page.maxX == ShellLayout.margin)
            #expect(side.chat().minX - side.page.maxX == ShellLayout.margin)
            #expect(full.pageRest == side.page.size)
            #expect(layout(.page, true, panel: false).chat().minX >= size.width)
        }
    }

    @Test func `without AI its button leaves no gap`() {
        let on = ShellLayout(window: CGSize(width: 800, height: 600), isSidebarOpen: true, isAssistantOpen: false)
        let off = ShellLayout(
            window: CGSize(width: 800, height: 600), isSidebarOpen: true, isAssistantOpen: true, hasAssistant: false)
        #expect(!off.isAssistantOpen)
        #expect(off.addressBar.maxX > on.addressBar.maxX)
        #expect(off.page.width == on.page.width)
    }
}

struct PageSizingTests {
    private let wide = CGSize(width: 1000, height: 700), narrow = CGSize(width: 650, height: 700)

    @Test func `shrinking lays out once, at the end`() {
        var sizing = PageSizing()
        #expect(sizing.begin(target: wide, isMoving: true) == .resize(wide))
        #expect(sizing.begin(target: narrow, isMoving: true) == .keep)
        #expect(sizing.end() == .settle(narrow))
        #expect(sizing.end() == .keep)
    }

    @Test func `growing lays out once, at the start`() {
        var sizing = PageSizing()
        _ = sizing.begin(target: narrow, isMoving: false)
        #expect(sizing.begin(target: wide, isMoving: true) == .resize(wide))
        #expect(sizing.end() == .keep)
    }

    @Test func `turning around halfway does not lay out again`() {
        var sizing = PageSizing()
        _ = sizing.begin(target: wide, isMoving: false)
        #expect(sizing.begin(target: narrow, isMoving: true) == .keep)
        #expect(sizing.begin(target: wide, isMoving: true) == .keep)
        #expect(sizing.end() == .keep)
    }

    @Test func `the page follows a window resize`() {
        var sizing = PageSizing()
        _ = sizing.begin(target: wide, isMoving: false)
        #expect(sizing.begin(target: narrow, isMoving: false) == .resize(narrow))
        #expect(sizing.end() == .keep)
    }
}
