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
}

struct CommandBarTests {
    private func tabs(_ titles: String...) -> [BrowserTab] {
        var list = TabList()
        for title in titles { list.open(url: URL(string: "https://\(title.lowercased()).com"), title: title) }
        return list.tabs
    }

    private func actions(_ query: String, _ mode: CommandBarMode, _ tabs: [BrowserTab] = []) -> [CommandBarItem.Action] {
        CommandBar.items(query: query, mode: mode, tabs: tabs, commands: BrowserCommand.allCases).map(\.action)
    }

    @Test func `return opens what was typed`() {
        let open = tabs("Example")
        #expect(actions("example.com", .address, open).first == .open(URL(string: "https://example.com")!))
        #expect(actions("example", .newTab, open).first == .search("example", AddressInput.searchURL(for: "example")))
        #expect(actions("example", .newTab, open).contains(.switchTo(open[0].id)))
    }

    @Test func `commands come first in command mode`() {
        #expect(actions("", .commands).allSatisfy { if case .run = $0 { true } else { false } })
        #expect(actions("reload", .commands).first == .run(.reload))
        #expect(
            actions("nothing like it", .commands).first
                == .search("nothing like it", AddressInput.searchURL(for: "nothing like it")))
    }

    @Test func `an empty query shows open tabs first`() {
        let open = tabs("One", "Two")
        #expect(actions("", .newTab, open).prefix(2) == [.switchTo(open[0].id), .switchTo(open[1].id)])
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

    @Test(arguments: [720.0, 900, 1200, 2400], [true, false])
    func `toolbar parts never overlap`(width: Double, assistant: Bool) {
        for sidebar in [true, false] {
            let layout = ShellLayout(
                window: CGSize(width: width, height: 600), isSidebarOpen: sidebar, isAssistantOpen: assistant)
            #expect(!layout.addressBar.intersects(layout.navigation))
            #expect(!layout.sidebarButton.intersects(layout.navigation))
            if !assistant { #expect(!layout.addressBar.intersects(layout.assistantButton)) }
            #expect(CGRect(x: 0, y: 0, width: width, height: 600).contains(layout.commandBar(height: 300)))
        }
    }
}

struct PageSizingTests {
    private let wide = CGSize(width: 1000, height: 700), narrow = CGSize(width: 650, height: 700)

    private func run(_ sizing: inout PageSizing, from: CGSize, to: CGSize, until end: Double = 1) -> [PageSizing.Step] {
        stride(from: 0, through: end, by: 0.05).map { t in
            let width = from.width + (to.width - from.width) * t
            return sizing.update(visible: CGSize(width: width, height: 700), target: to)
        }.filter { $0 != .keep }
    }

    @Test func `shrinking lays out once, at the end`() {
        var sizing = PageSizing()
        #expect(sizing.update(visible: wide, target: wide) == .resize(wide))
        #expect(run(&sizing, from: wide, to: narrow, until: 0.9).isEmpty)
        #expect(sizing.update(visible: narrow, target: narrow) == .settle(narrow))
    }

    @Test func `growing lays out once, at the start`() {
        var sizing = PageSizing()
        _ = sizing.update(visible: narrow, target: narrow)
        #expect(run(&sizing, from: narrow, to: wide) == [.resize(wide)])
    }

    @Test func `turning around halfway does not lay out again`() {
        var sizing = PageSizing()
        _ = sizing.update(visible: wide, target: wide)
        #expect(run(&sizing, from: wide, to: narrow, until: 0.5).isEmpty)
        #expect(run(&sizing, from: CGSize(width: 825, height: 700), to: wide).isEmpty)
    }

    @Test func `the page follows a window resize`() {
        var sizing = PageSizing()
        _ = sizing.update(visible: wide, target: wide)
        #expect(sizing.update(visible: narrow, target: narrow, isWindowResizing: true) == .resize(narrow))
    }
}
