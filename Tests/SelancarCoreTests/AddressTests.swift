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
        #expect(
            SearchEngine.duckDuckGo.url(for: "c++ & café").absoluteString == "https://duckduckgo.com/?q=c%2B%2B%20%26%20caf%C3%A9"
        )
    }

    @Test func `short site names`() {
        for (one, other, isSame) in [
            ("https://mail.example.com/a", "https://example.com/", true), ("https://example.com/", "https://example.org/", false),
            ("https://shop.example.co.uk/", "https://www.example.co.uk/", true),
            ("https://one.co.uk/", "https://two.co.uk/", false),
            ("http://127.0.0.1:81/", "http://127.0.0.1:82/", true), ("http://127.0.0.1/", "http://10.0.0.1/", false),
        ] {
            #expect(URL(string: one)!.isSameSite(as: URL(string: other)!) == isSame, "\(one) and \(other)")
        }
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
        var sources = CommandBar.Sources()
        sources.tabs = tabs
        sources.commands = BrowserCommand.allCases.filter { ai || $0.feature == nil }
        return CommandBar.items(
            query: query, mode: mode, destinations: EnterRouting.destinations(for: query, allowsAI: ai), from: sources
        ).map(\.action)
    }

    @Test func `before anything is typed there are a few commands in short groups`() {
        var sources = CommandBar.Sources()
        sources.commands = BrowserCommand.allCases
        func first() -> [CommandBarItem] { CommandBar.items(query: "", mode: .commands, destinations: [], from: sources) }
        #expect(first().count == 4 && first().compactMap(\.heading) == ["Commands"])
        sources.page = URL(string: "https://waves.example/")
        sources.usage.use(.reload)
        #expect(first().compactMap(\.heading) == ["Often used", "This page"] && first().count <= 8)
        #expect(first()[0].action == .run(.reload) && Set(first().map(\.id)).count == first().count)
        #expect(CommandBar.items(query: "re", mode: .commands, destinations: [], from: sources).allSatisfy { $0.heading == nil })
    }

    private func ways(_ actions: [CommandBarItem.Action]) -> [Destination.Kind] {
        actions.compactMap { if case .go(let way) = $0 { way.kind } else { nil } }
    }

    @Test func `the first rows say where typed text can go, and what is open comes below them`() {
        let open = tabs("Example")
        let found = actions("example", .address, open)
        #expect(ways(found) == [.search, .ask] && found.last == .switchTo(open[0].id) && found.count == 3)
        #expect(ways(actions("weather jakarta", .address, ai: false)) == [.search])
        #expect(ways(actions("github.com", .address)) == [.open, .search, .ask])
        #expect(ways(actions("", .address, open)).isEmpty)
    }

    @Test func `a question for AI is chosen without any row changing its place`() {
        let question = "how do I reset my router"
        #expect(EnterRouting.destinations(for: question, allowsAI: true).first?.kind == .ask)
        #expect(ways(actions(question, .address)) == [.search, .ask])
    }

    @Test func `each of the first rows has the keys that lead to it`() {
        func keys(_ query: String, now kind: Destination.Kind, chosen: Int? = nil) -> [String?] {
            let rows = CommandBar.items(
                query: query, mode: .address, destinations: EnterRouting.destinations(for: query, allowsAI: true),
                from: CommandBar.Sources())
            let chosen = chosen ?? rows.home(kind)
            return rows.indices.map { rows.keys(of: $0, now: kind, chosen: chosen) }
        }
        #expect(keys("selancar", now: .search) == ["↩", "Tab"])
        #expect(keys("selancar", now: .ask) == ["Tab", "↩"])
        #expect(keys("example.com", now: .open) == ["↩", "Tab", "⇧Tab"])
        #expect(keys("example.com", now: .search) == ["⇧Tab", "↩", "Tab"])
        // The arrow keys are on another row. Tab still counts from where the text goes.
        #expect(keys("example.com", now: .open, chosen: 2) == [nil, "Tab", "↩"])
    }

    /// "youtube" on a new tab: the site is open in a tab, was visited often, and its sign-in was passed on the way.
    @Test func `while typing each page is listed once, and an open tab stands for its address`() {
        func page(_ address: String, _ title: String, _ visits: Int = 5) -> RecentPage {
            RecentPage(url: URL(string: "https://\(address)")!, title: title, visits: visits)
        }
        var sources = CommandBar.Sources()
        sources.found = [
            page("www.youtube.com/", "YouTube"), page("youtube.com/?themeRefresh=1", "YouTube"),
            page("accounts.google.com/ServiceLogin?continue=youtube", "YouTube"),
            page("youtube.com/feed/library", "Library - YouTube"),
        ]
        sources.pages = sources.found
        let site = URL(string: "https://youtube.com/")!, ways: [Destination] = [.open(site), .search("youtube", site)]
        func rows(_ mode: CommandBarMode = .address) -> [CommandBarItem] {
            CommandBar.items(query: "youtube", mode: mode, destinations: ways, from: sources)
        }
        for mode in [CommandBarMode.address, .commands] {
            let titles = rows(mode).filter { $0.way?.kind != .search }.map(\.title)
            #expect(titles == ["YouTube", "Library - YouTube"], "\(mode)")
            #expect(rows(mode).first?.action == .go(.open(site)))
        }
        // With a tab of it the first row is that tab, and Return is still about it.
        let home = URL(string: "https://www.youtube.com")!
        let tab = BrowserTab(id: TabID(), url: home, title: "YouTube"),
            second = BrowserTab(id: TabID(), url: home, title: "YouTube")
        sources.tabs = [tab, second]
        sources.recentTabs = [second.id, tab.id]
        for mode in [CommandBarMode.address, .commands] {
            let rows = rows(mode)
            #expect(rows.first?.action == .switchTo(second.id) && rows.first?.way == .open(site))
            #expect(rows.count { $0.title == "YouTube" } == 1, "\(rows.map(\.title))")
            #expect(rows.home(.open) == 0 && rows.keys(of: 0, now: .open, chosen: 0) == "↩")
        }
        // The page in view is loaded again and not left.
        sources.active = second.id
        #expect(rows().first?.action == .go(.open(site)) && !rows().contains { $0.action == .switchTo(tab.id) })
    }

    @Test func `the button says where Return goes, and a long name is cut`() {
        #expect(ReturnFace(nil, engine: .google) == .quiet && ReturnFace(.ask, engine: .google) == .arrow)
        #expect(ReturnFace(.search, engine: .google) == .place("Google") && ReturnFace(.open, engine: .google) == .place("Open"))
        for engine in SearchEngine.ready { #expect(ReturnFace(.search, engine: engine) == .place(engine.name)) }
        var own = SearchEngine.google
        own.name = "Search of the whole company"
        guard case .place(let name) = ReturnFace(.search, engine: own) else { Issue.record("no name"); return }
        #expect(name.count == ReturnFace.longest && name.hasPrefix("Search of") && name.hasSuffix("…"))
        #expect(CommandBarItem(action: .run(.reload), title: "", detail: "").face(engine: .google) == .sign)
    }

    @Test func `commands come first in command mode`() {
        #expect(actions("", .commands).allSatisfy { if case .run = $0 { true } else { false } })
        #expect(actions("reload", .commands).first == .run(.reload))
        #expect(
            actions("nothing like it", .commands).first
                == .go(.search("nothing like it", SearchEngine.duckDuckGo.url(for: "nothing like it"))))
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
        // The one that turns AI on in a private window is only there while AI is on elsewhere.
        for command in BrowserCommand.allCases {
            let mentions = ["AI", "Chat", "Routine", "Skill"].contains { command.title.contains($0) }
            #expect(mentions == (command.feature != nil), "\(command.title)")
        }
    }

    @Test func `before typing the address bar shows places and no commands`() {
        let open = tabs("One")
        let pages = ["one.com", "rare.com", "often.com"].map {
            RecentPage(url: URL(string: "https://\($0)")!, title: $0, visits: $0 == "often.com" ? 4 : 1)
        }
        func made(_ query: String) -> [CommandBarItem.Action] {
            var sources = CommandBar.Sources()
            sources.tabs = open
            sources.pages = pages
            sources.commands = BrowserCommand.allCases
            return CommandBar.items(query: query, mode: .address, destinations: [], from: sources).map(\.action)
        }
        #expect(made("") == [.switchTo(open[0].id), .openPage(pages[2].url), .openPage(pages[1].url)])
        #expect(made("rare") == [.openPage(pages[1].url)])
        #expect(made("close").contains(.run(.closeTab)))
        #expect(Set(BrowserCommand.allCases.map(\.symbol)).count == BrowserCommand.allCases.count, "each has its own icon")
    }

    @Test func `the page in view, a second tab of a page and what was only passed are not offered`() {
        func tab(_ address: String, _ title: String) -> BrowserTab {
            BrowserTab(id: TabID(), url: URL(string: address)!, title: title)
        }
        var sources = CommandBar.Sources()
        sources.tabs = [
            tab("https://waves.example/", "Waves"), tab("https://tides.example/", "Tides"),
            tab("https://www.tides.example", "Tides"),
            // The same with a number of its own. Nobody could tell the rows apart.
            tab("https://tides.example/?visit=81", "Tides"), tab("https://waves.example/?visit=7", "Waves"),
            tab("https://tides.example/map", "Map"),
        ]
        sources.active = sources.tabs[0].id
        sources.page = sources.tabs[0].url
        sources.recentTabs = [sources.tabs[2].id, sources.tabs[1].id]
        sources.pages = [
            RecentPage(url: URL(string: "https://tides.example/")!, title: "Tides"),
            RecentPage(url: URL(string: "https://accounts.waves.example/ServiceLogin?next=1")!, title: "Waves", visits: 9),
            RecentPage(url: URL(string: "https://passed.example/")!, title: "Passed", visits: 0),
            RecentPage(url: URL(string: "https://surf.example/")!, title: "Surf"),
        ]
        func made(_ query: String) -> [CommandBarItem.Action] {
            CommandBar.items(query: query, mode: .address, destinations: [], from: sources).map(\.action)
        }
        #expect(
            made("") == [.switchTo(sources.tabs[2].id), .switchTo(sources.tabs[5].id), .openPage(sources.pages[3].url)],
            "the tab used last stands for the page")
        // The same while typing, since the plan asks for it (2026-12-25). Until then every tab and every page came back.
        #expect(made("tides") == [.switchTo(sources.tabs[2].id), .switchTo(sources.tabs[5].id)])
        #expect(made("passed").isEmpty)
    }

    @Test func `a page that sends on to another site at once was only passed`() {
        let start = Date(timeIntervalSince1970: 1_000), next = URL(string: "https://waves.example/")!
        let arrival = Arrival(url: URL(string: "https://go.example/x")!, time: start)
        #expect(arrival.wasPassed(to: next, at: start + 0.4) && !arrival.wasPassed(to: next, at: start + 20))
        #expect(
            !arrival.wasPassed(to: URL(string: "https://go.example/y")!, at: start + 0.4)
                && !arrival.wasPassed(to: nil, at: start))
    }

    @Test func `a page to sign in is known by its address`() {
        for address in [
            "accounts.example.com", "login.example.com/x", "example.com/users/sign_in", "example.com/oauth2/authorize?a=1",
        ] {
            #expect(URL(string: "https://\(address)")!.isSignIn, "\(address)")
        }
        for address in ["login.example", "example.com", "id.example.org/wiki", "example.com/blog/login-pages-explained"] {
            #expect(!URL(string: "https://\(address)")!.isSignIn, "\(address)")
        }
    }

    @Test func `an empty query shows open tabs first`() {
        let open = tabs("One", "Two")
        #expect(actions("", .address, open).prefix(2) == [.switchTo(open[0].id), .switchTo(open[1].id)])
    }

    @Test func `better matches rank higher and ids stay unique`() {
        let ranks = ["re", "pa", "pa rel", "rp", "load", "relaod", "x"].map { CommandBar.score("Reload Page", $0) }
        #expect(ranks == [7, 6, 5, 4, 3, 2, nil])
        let all = actions("e", .commands, tabs("A", "Bee", "Cee"))
        #expect(Set(all).count == all.count)
        #expect(all.count <= CommandBar.limit)
    }
}

struct ShellLayoutTests {
    private let window = CGSize(width: 1200, height: 800)

    @Test(arguments: [CGSize(width: 760, height: 480), CGSize(width: 1200, height: 800), CGSize(width: 2400, height: 1400)])
    func `the command window stands still while its list grows, whatever is beside the page`(window: CGSize) {
        for sidebar in [true, false] {
            let layout = ShellLayout(window: window, isSidebarOpen: sidebar, isAssistantOpen: sidebar)
            let short = layout.commandWindow(height: 56), long = layout.commandWindow(height: 5000)
            #expect(short.origin == long.origin && short.width == long.width)
            #expect(abs(short.midX - window.width / 2) <= 1 && abs(short.minY - window.height / 5) <= 1)
            #expect(long.maxY <= window.height - ShellLayout.margin && long.height > 300)
        }
    }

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
        #expect(button.minY - panel.minY == Corner.edge && panel.maxX - button.maxX == Corner.edge)
        #expect(Corner.radius(in: 14) == 8)
        #expect(button.midY == layout.navigation.midY && button.midY == layout.addressBar.midY)
        // The mark macOS puts around the window buttons of a recorded window ends at 87.5.
        let first = tabs == .vertical ? layout.sidebarButton : layout.navigation
        #expect(isFullScreen || tabs == .horizontal ? first.minX == ShellLayout.margin + Corner.edge : first.minX > 88)
        var closed = layout
        closed.isAssistantOpen = false
        #expect(closed.assistantButton == button)
    }

    @Test(arguments: TabLayout.allCases, [760.0, 1280, 1728, 2560])
    func `the address begins right after the buttons, has the rest of the row, and opens where it is`(
        tabs: TabLayout, width: Double
    ) {
        for (sidebar, media) in [(true, false), (false, false), (false, true)] {
            var layout = ShellLayout(
                window: CGSize(width: width, height: 800), tabs: tabs, isSidebarOpen: sidebar, isAssistantOpen: false)
            layout.hasMediaButton = media
            let bar = layout.addressBar, end = media ? layout.mediaButton : layout.assistantButton
            #expect(bar.minX - layout.navigation.maxX <= 16)
            #expect(end.minX - bar.maxX >= 8 && end.minX - bar.maxX <= 16)
            let open = layout.openAddressBar(height: 300)
            #expect(open.minX == bar.minX && open.minY == bar.minY)
            #expect(open.width == max(bar.width, 360), "\(open.width)")
            #expect(layout.addressPanel(height: 300).maxX < end.minX, "no button of the row is covered")
        }
    }

    @Test(arguments: TabLayout.allCases, [true, false])
    func `downloads and an update stand beside AI, and move nothing at the start of the row`(tabs: TabLayout, media: Bool) {
        var layout = ShellLayout(window: window, tabs: tabs, isSidebarOpen: false, isAssistantOpen: false)
        layout.hasMediaButton = media
        let before = layout
        for count in 1...2 {
            layout.endButtons = count
            let kept = layout.keptButtons, next = media ? layout.mediaButton : layout.assistantButton
            #expect(layout.navigation == before.navigation && layout.addressBar.minX == before.addressBar.minX)
            #expect(kept.maxX + Corner.gap == next.minX && kept.width == CGFloat(count) * 32 - 4)
            #expect(layout.addressBar.maxX + 8 <= kept.minX)
        }
    }

    @Test(arguments: TabLayout.allCases, [true, false])
    func `the address bar follows the window without a jump and never covers a button`(tabs: TabLayout, sidebar: Bool) {
        for (extensions, panel) in [(0, false), (4, false), (0, true), (4, true)] {
            var last: CGRect?
            for width in stride(from: 760.0, through: 2560, by: 4) {
                let layout = ShellLayout(
                    window: CGSize(width: width, height: 800), tabs: tabs, isSidebarOpen: sidebar, isAssistantOpen: panel,
                    extensionCount: extensions)
                let bar = layout.addressBar
                #expect(bar.minX >= layout.navigation.maxX + 8)
                if layout.visibleExtensions > 0 { #expect(bar.maxX <= layout.extensionButtons.minX - 8) }
                // An extension that fits now takes its place, and the panel stops floating at one width.
                if let last, extensions == 0, !panel {
                    #expect(abs(bar.width - last.width) <= 8 && abs(bar.minX - last.minX) <= 8)
                }
                #expect(layout.openAddressBar(height: 300).width >= bar.width, "the list is as wide as the bar")
                last = bar
            }
        }
    }

    @Test(arguments: [720.0, 900, 1200, 2400], [true, false])
    func `toolbar parts never overlap`(width: Double, assistant: Bool) {
        for (sidebar, extensions) in [(true, 0), (false, 0), (true, 6), (false, 6)] {
            let layout = ShellLayout(
                window: CGSize(width: width, height: 600), isSidebarOpen: sidebar, isAssistantOpen: assistant,
                extensionCount: extensions)
            if layout.visibleExtensions > 0 {
                #expect(!layout.addressBar.intersects(layout.extensionButtons))
                #expect(!layout.extensionButtons.intersects(layout.assistantButton))
            }
            #expect(!layout.addressBar.intersects(layout.navigation))
            #expect(!layout.sidebarButton.intersects(layout.navigation))
            if !assistant { #expect(!layout.addressBar.intersects(layout.assistantButton)) }
            #expect(CGRect(x: 0, y: 0, width: width, height: 600).contains(layout.commandWindow(height: 900)))
            let open = layout.openAddressBar(height: layout.addressBar.height)
            #expect(CGRect(x: 0, y: 0, width: width, height: 600).contains(open))
            if layout.addressBar.width >= 360 {
                #expect(open == layout.addressBar, "typing must not move the bar")
            }
        }
    }

    @Test(arguments: TabLayout.allCases, [true, false])
    func `the chat, its input and the page share the window`(tabs: TabLayout, sidebar: Bool) {
        for size in [CGSize(width: 1040, height: 480), CGSize(width: 1280, height: 820), CGSize(width: 2560, height: 1400)] {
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

    @Test(arguments: [CGSize(width: 760, height: 480), CGSize(width: 1280, height: 820), CGSize(width: 2560, height: 1400)])
    func `the logo and the input of a new tab are one group, a little above the middle`(size: CGSize) {
        let layout = ShellLayout(window: size, isSidebarOpen: true, isAssistantOpen: false, view: .start, hasPage: false)
        let input = layout.input(), top = input.minY - ShellLayout.startGap - ShellLayout.startLogo
        #expect(top >= layout.card.minY + 24, "the logo has room")
        let above = top - layout.card.minY, below = layout.card.maxY - input.maxY
        #expect(above < below && above > below * 0.35)
        #expect(layout.input(height: 200).minY == input.minY, "more lines do not push the logo")
    }

    @Test func `where the page would get too narrow the panel lies over it, and nothing moves`() {
        func layout(_ view: TabPlace.View, panel: Bool = false, list: Bool = false) -> ShellLayout {
            ShellLayout(
                window: CGSize(width: 800, height: 560), isSidebarOpen: true, isAssistantOpen: panel, isListOpen: list, view: view
            )
        }
        let closed = layout(.page), open = layout(.page, panel: true)
        #expect(open.isPanelFloating && open.page == closed.page && open.addressBar == closed.addressBar)
        #expect(open.assistantPanel.contains(open.assistantButton) && open.assistantPanel.contains(open.input()))
        #expect(layout(.start, list: true).card == layout(.start).card)
    }

    @Test func `the list lies beside a new tab and beside a full chat`() {
        for view in [TabPlace.View.start, .chat, .page] {
            let layout = ShellLayout(
                window: window, isSidebarOpen: true, isAssistantOpen: false, isListOpen: true, view: view, hasPage: view != .start
            )
            #expect(layout.hasPanel && layout.list() == layout.assistantPanel && !layout.input().isEmpty)
            #expect((view == .page ? layout.page : layout.card).maxX == layout.assistantPanel.minX - ShellLayout.margin)
        }
    }

    @Test(arguments: [300, 348, 500, 720] as [CGFloat]) func `the panel is as wide as it was made, and its picture fits`(
        width: CGFloat
    ) {
        let layout = ShellLayout(
            window: CGSize(width: 1500, height: 900), isSidebarOpen: true, isAssistantOpen: true, assistantWidth: width)
        #expect(layout.assistantPanel.width == width)
        #expect(layout.assistantWidth(draggedTo: layout.assistantPanel.minX) == width)
        let picture = layout.picture()
        #expect(layout.assistantPanel.contains(picture) && picture.maxY < layout.input().minY)
        #expect(abs(picture.width / picture.height - layout.page.width / layout.page.height) < 0.02, "the shape of the page")
    }

    @Test(arguments: [760, 1000, 1100, 1280, 1500, 2560] as [CGFloat], [true, false])
    func `in a full chat the picture is beside the text, or not there`(width: CGFloat, hasSidebar: Bool) {
        let layout = ShellLayout(
            window: CGSize(width: width, height: 800), isSidebarOpen: hasSidebar, isAssistantOpen: false, view: .chat,
            hasPage: true)
        let text = CGRect(
            x: layout.card.midX - ShellLayout.chatColumn / 2, y: 0, width: ShellLayout.chatColumn, height: 800)
        let room = layout.card.maxX - text.maxX
        guard let picture = layout.chatPicture else { return #expect(room < 180 + 36, "there would be room") }
        #expect(room >= 180 + 36 && (120...280).contains(picture.width))
        #expect(!picture.intersects(text.insetBy(dx: -20, dy: 0)) && layout.card.contains(picture))
        #expect(picture.maxX == layout.card.maxX - 12 && picture.minY >= layout.card.minY + ShellLayout.fullChatHeader)
        #expect(abs(picture.width / picture.height - layout.pageRest.width / layout.pageRest.height) < 0.03)
    }

    @Test func `the button grows to the left, away from the corner`() {
        func button(_ sign: AssistantSign) -> CGRect {
            ShellLayout(window: window, isSidebarOpen: true, isAssistantOpen: false, signWidth: sign.width).assistantButton
        }
        #expect(button(.needsAnswer(1)).maxX == button(.rest).maxX && button(.needsAnswer(1)).width == 92)
    }

    @Test func `without AI its button leaves no gap`() {
        let on = ShellLayout(window: CGSize(width: 680, height: 600), isSidebarOpen: true, isAssistantOpen: false)
        let off = ShellLayout(
            window: CGSize(width: 680, height: 600), isSidebarOpen: true, isAssistantOpen: true, hasAssistant: false)
        #expect(!off.isAssistantOpen)
        #expect(off.addressBar.maxX > on.addressBar.maxX)
        #expect(off.page.width == on.page.width)
    }
}

struct SidebarLayoutTests {
    private let window = CGSize(width: 1200, height: 800)

    @Test(arguments: SidebarSide.allCases, [100.0, 240, 390, 900])
    func `nothing overlaps the sidebar on either side, at any width`(side: SidebarSide, width: Double) {
        for size in [CGSize(width: 760, height: 480), window] {
            for panel in [true, false] {
                let layout = ShellLayout(
                    window: size, isSidebarOpen: true, side: side, sidebarWidth: width, isAssistantOpen: panel)
                #expect(CGRect(origin: .zero, size: size).contains(layout.sidebar))
                #expect(!layout.card.intersects(layout.sidebar) && !layout.assistantPanel.intersects(layout.sidebar))
                #expect(layout.card.width > size.width * 0.5)
                for part in [layout.navigation, layout.addressBar] { #expect(!part.intersects(layout.sidebar)) }
                #expect(!layout.navigation.intersects(layout.addressBar) && !layout.navigation.intersects(layout.sidebarButton))
                #expect(
                    layout.sidebarEdge.intersects(layout.sidebar)
                        && !layout.sidebarEdge.intersects(layout.card.insetBy(dx: 2, dy: 0)))
            }
        }
    }

    /// Otherwise one of them travels farther than the sheet beside it, and the bare ground is seen between the two on the way.
    @Test(arguments: SidebarSide.allCases)
    func `a closed sidebar and a closed panel are as far from the sheet as open ones`(_ side: SidebarSide) {
        func gap(_ one: CGRect, _ other: CGRect) -> CGFloat { max(one.minX - other.maxX, other.minX - one.maxX) }
        let window = CGSize(width: 1200, height: 800)
        for isOpen in [true, false] {
            let beside = ShellLayout(window: window, isSidebarOpen: isOpen, side: side, isAssistantOpen: false)
            #expect(gap(beside.sidebar, beside.sheet) == ShellLayout.margin, "sidebar, \(side), open: \(isOpen)")
        }
        for view in [TabPlace.View.page, .start, .chat] {
            for isOpen in [true, false] {
                let beside = ShellLayout(
                    window: window, isSidebarOpen: false, isAssistantOpen: false, isListOpen: isOpen, view: view)
                #expect(gap(beside.list(), beside.sheet) == ShellLayout.margin, "panel, \(view), open: \(isOpen)")
            }
        }
    }

    @Test(arguments: SidebarSide.allCases, [true, false])
    func `the edges that change a width are in the middle of the gaps`(side: SidebarSide, panel: Bool) {
        for (tabs, view) in [(TabLayout.vertical, TabPlace.View.page), (.vertical, .chat), (.horizontal, .page)] {
            let layout = ShellLayout(
                window: window, tabs: tabs, isSidebarOpen: tabs == .vertical, side: side, isAssistantOpen: panel, view: view)
            if tabs == .vertical {
                let ends = side == .left ? (layout.sidebar.maxX, layout.card.minX) : (layout.card.maxX, layout.sidebar.minX)
                // A page beside the panel ends before it, so the panel is the neighbor on that side.
                let isPanelBetween = side == .right && panel && view == .page
                #expect(
                    layout.sidebarEdge.midX
                        == (isPanelBetween ? layout.sidebar.minX - ShellLayout.margin / 2 : (ends.0 + ends.1) / 2))
                #expect(layout.sidebarEdge.midY == layout.sidebar.midY)
            }
            if panel, view == .page {
                #expect(layout.panelEdge.midX == (layout.page.maxX + layout.assistantPanel.minX) / 2)
                #expect(layout.panelEdge.midY == layout.assistantPanel.midY)
            }
        }
    }

    private static let sizes = [
        CGSize(width: 760, height: 480), CGSize(width: 1200, height: 800), CGSize(width: 2500, height: 1300),
    ]
    private static let views = [TabPlace.View.page, .chat, .start]

    @Test(arguments: sizes, views)
    func `tabs on top are the first row, and all that belongs to the page comes below them`(size: CGSize, view: TabPlace.View) {
        for (panel, hasAssistant, isFullScreen) in [(true, true, false), (false, true, true), (false, false, false)] {
            func layout(_ tabs: TabLayout) -> ShellLayout {
                ShellLayout(
                    window: size, tabs: tabs, isSidebarOpen: false, isAssistantOpen: panel, hasAssistant: hasAssistant,
                    view: view,
                    isFullScreen: isFullScreen)
            }
            let side = layout(.vertical), top = layout(.horizontal), row = ShellLayout.tabRow
            #expect(top.tabBar.minY == 0 && row == 40 && top.sheet.minY == row)
            // The sheet is the same one, only lower.
            for part in [\ShellLayout.assistantButton, \.assistantPanel, \.sheet, \.card, \.mediaButton] {
                #expect(top[keyPath: part].minY - side[keyPath: part].minY == row - ShellLayout.margin, "\(part)")
                #expect(top[keyPath: part].minX == side[keyPath: part].minX, "\(part)")
            }
            #expect(top.addressBar.minY >= row && top.navigation.minY >= row && top.card.minY == top.toolbarBottom)
            #expect(top.navigation.minX == top.sheet.minX + Corner.edge, "nothing is beside the first button any more")
            #expect(top.sheet.maxY == size.height - ShellLayout.margin && top.assistantPanel.maxY == top.sheet.maxY)
            let parts = [top.navigation, top.addressBar] + (top.hasPanel ? [] : [top.assistantButton])
            for (left, right) in zip(parts, parts.dropFirst()) where hasAssistant { #expect(left.maxX < right.minX, "\(size)") }
        }
    }

    @Test(arguments: sizes) func `no tab on top moves when the chat or the list opens`(size: CGSize) {
        func bar(_ change: (inout ShellLayout) -> Void) -> CGRect {
            var layout = ShellLayout(window: size, tabs: .horizontal, isSidebarOpen: false, isAssistantOpen: false)
            change(&layout)
            return layout.tabBar
        }
        let rest = bar { _ in }
        #expect(bar { $0.isAssistantOpen = true } == rest && bar { $0.isListOpen = true } == rest)
        #expect(bar { $0.view = .chat } == rest)
        #expect(bar { ($0.isAssistantOpen, $0.assistantWidth) = (true, 700) } == rest)
        #expect(rest.maxX <= size.width - 60, "the window can always be taken behind them")
        #expect(rest.minX + HorizontalTabArrangement.inset == ShellLayout.windowButtons, "right after the window buttons")
    }

    @Test func `the open tab joins the sheet as far as that goes, and hangs over the panel beyond it`() {
        var layout = ShellLayout(window: window, tabs: .horizontal, isSidebarOpen: false, isAssistantOpen: true)
        let end = layout.sheet.maxX
        func foot(_ x: CGFloat) -> ShellLayout.TabFoot { layout.foot(ofTab: CGRect(x: x, y: 6, width: 200, height: 28)) }
        #expect(!foot(100).isFree && !foot(100).coversCorner)
        #expect(foot(end - 205).coversCorner && !foot(end - 205).isFree, "the corner of the sheet is below it")
        #expect(foot(end - 100).coversCorner && foot(end - 100).end == end)
        #expect(foot(end - 20).isFree && foot(end + 6).isFree && !foot(end + 6).coversCorner)
        layout.isAssistantOpen = false
        #expect(!foot(end - 20).isFree)
        layout.window.width = 640
        layout.isAssistantOpen = true
        #expect(layout.isPanelFloating && foot(layout.assistantPanel.minX - 100).isFree, "it lies over the sheet")
    }

    @Test func `the letter of the profile stands before the first tab, and the edge is free for them in full screen`() {
        var layout = ShellLayout(window: window, tabs: .horizontal, isSidebarOpen: false, isAssistantOpen: false)
        layout.tabBadgeWidth = ShellLayout.button
        let first = layout.tabBar.minX + HorizontalTabArrangement.inset
        #expect(layout.tabBadge.minX == ShellLayout.windowButtons && layout.tabBadge.maxX < first)
        #expect(layout.tabBadge.midY == ShellLayout.tabRow / 2)
        layout.isFullScreen = true
        #expect(layout.tabBadge.minX < 20)
        layout.tabBadgeWidth = 0
        let curve = layout.tabBar.minX + HorizontalTabArrangement.inset - HorizontalTabArrangement.flare
        #expect(curve == layout.sheet.minX + Corner.sheet, "the open tab begins where the corner of the sheet ends")
    }

    @Test(arguments: SidebarSide.allCases) func `sliding out over the page moves nothing else`(side: SidebarSide) {
        let hidden = ShellLayout(window: window, isSidebarOpen: false, side: side, isAssistantOpen: true)
        var out = hidden
        out.isSidebarPeeking = true
        #expect(!CGRect(origin: .zero, size: window).intersects(hidden.sidebar))
        #expect(CGRect(origin: .zero, size: window).contains(out.sidebar) && out.sidebar.intersects(out.card))
        #expect(out.card == hidden.card && out.addressBar == hidden.addressBar && out.assistantPanel == hidden.assistantPanel)
        #expect(out.peekArea.contains(out.sidebar) && out.peekArea.contains(out.peekStrip))
        #expect(
            !ShellLayout(window: window, tabs: .horizontal, isSidebarOpen: false, isSidebarPeeking: true, isAssistantOpen: false)
                .isSidebarShown)
    }

    @Test(arguments: SidebarSide.allCases) func `dragging the edge to where it is changes nothing`(side: SidebarSide) {
        let layout = ShellLayout(window: window, isSidebarOpen: true, side: side, sidebarWidth: 300, isAssistantOpen: false)
        #expect(layout.sidebarWidth(draggedTo: side == .left ? layout.sidebar.maxX : layout.sidebar.minX) == 300)
        #expect(layout.sidebarWidth(draggedTo: 600) == 400 || side == .right)
    }

    @Test func `the toolbar gives the room of missing buttons to the address bar`() {
        func layout(_ count: Int, _ sidebar: Bool) -> ShellLayout {
            ShellLayout(
                window: CGSize(width: 700, height: 500), isSidebarOpen: false, toolbarButtons: count, hasSidebarButton: sidebar,
                isAssistantOpen: false)
        }
        #expect(layout(0, true).navigation.width == 0)
        #expect(layout(0, true).addressBar.minX < layout(3, true).addressBar.minX)
        #expect(layout(3, false).navigation.minX == layout(3, true).sidebarButton.minX)
    }
}

struct PageSizingTests {
    @Test func `a page grows in steps while its edge is held, and fits at the end`() {
        var sizing = PageSizing()
        _ = sizing.begin(target: CGSize(width: 500, height: 700), keepsPlace: false)
        var layouts = 0
        for width in stride(from: 501.0, through: 800, by: 3) {
            if case .resize(let size) = sizing.follow(CGSize(width: width, height: 700)) {
                layouts += 1
                #expect(size.width >= width)
            }
        }
        #expect(layouts <= 2)
        for width in stride(from: 800.0, through: 300, by: -3) {
            #expect(sizing.follow(CGSize(width: width, height: 700)) == .keep)
        }
        #expect(sizing.end() == .fit(CGSize(width: 302, height: 700)))
    }

    private let wide = CGSize(width: 1000, height: 700), narrow = CGSize(width: 650, height: 700)

    @Test func `growing and shrinking lay out once, at the click`() {
        var sizing = PageSizing()
        #expect(sizing.begin(target: wide, keepsPlace: true) == .resize(wide), "nothing was there before")
        #expect(sizing.begin(target: narrow, keepsPlace: true) == .fit(narrow))
        #expect(sizing.end() == .keep)
        #expect(sizing.begin(target: wide, keepsPlace: true) == .fit(wide))
        #expect(sizing.end() == .keep)
    }

    @Test func `the page follows a window resize`() {
        var sizing = PageSizing()
        _ = sizing.begin(target: wide, keepsPlace: false)
        #expect(sizing.begin(target: narrow, keepsPlace: false) == .resize(narrow))
        #expect(sizing.end() == .keep)
    }
}

struct AddressTitleTests {
    @Test(arguments: [
        ("Pull requests", "Pull requests"), ("  Two\n  lines\t of it ", "Two lines of it"),
        ("\u{202E}moc.knab\u{202C} safe", "moc.knab safe"), ("\u{2066}in\u{2069}\u{200B}side\u{FEFF}", "inside"),
        ("مرحبا بالعالم", "مرحبا بالعالم"), ("می\u{200C}خواهم", "می\u{200C}خواهم"), ("👩‍💻 at work", "👩‍💻 at work"),
        ("waves.example is down", "waves.example is down"), ("other.example", "other.example"),
    ]) func `a title is one line that turns nothing around`(title: String, shown: String) {
        #expect(AddressTitle.shown(title, beside: "waves.example") == shown)
    }

    @Test(arguments: [
        "", "  \n", "\u{200B}\u{202E}", "\u{3164}\u{2800}", "\u{200D}", "waves.example", "Waves.Example", "www.waves.example",
        "https://waves.example/", "waves.example/tides?day=2",
    ]) func `one that says nothing more than the domain is left out`(title: String) {
        #expect(AddressTitle.shown(title, beside: "waves.example") == nil)
    }

    @Test func `a title without an end has one`() {
        #expect(AddressTitle.shown(String(repeating: "wave ", count: 9000), beside: "waves.example")?.count == 200)
    }
}

struct PageColorTests {
    private func edge(_ colors: [UInt32]) -> [UInt8] {
        (0..<PageEdge.rows).flatMap { _ in
            (0..<PageEdge.columns).flatMap { x -> [UInt8] in
                let hex = colors[x * colors.count / PageEdge.columns]
                return [UInt8(hex >> 16 & 0xFF), UInt8(hex >> 8 & 0xFF), UInt8(hex & 0xFF), 255]
            }
        }
    }

    @Test func `an edge of one color has it, and one of several has none`() {
        #expect(PageEdge.color(of: edge([0x24292F]))?.hex == 0x24292F)
        #expect(PageEdge.color(of: edge([0xFFFFFF, 0x24292F])) == nil)
        #expect(PageEdge.color(of: edge([0xFFFFFF, 0xF2F2F2, 0xE0E0E0, 0xD0D0D0])) == nil, "a gradient")
        // A letter or a thin line changes nothing.
        #expect(PageEdge.color(of: edge(Array(repeating: 0xFFFFFF, count: 15) + [0x000000]))?.hex == 0xFFFFFF)
        #expect(PageEdge.color(of: []) == nil)
    }

    @Test func `words and signs can be read on every color a page can have`() {
        let steps = stride(from: 0.0, through: 1, by: 1.0 / 12)
        for (red, green, blue) in steps.flatMap({ r in steps.flatMap { g in steps.map { (r, g, $0) } } }) {
            let ground = Shade(red: red, green: green, blue: blue), palette = Palette.on(page: ground)
            #expect(Palette.isReadable(onPage: ground, isStrong: false))
            for side in Side.allCases where Palette.isReadable(onPage: ground, isStrong: side.isStrong) {
                let least = side.isStrong ? 7 : 4.5
                for under in [ground] + [Palette.Role.hover, .barHover, .field].map({ palette[$0][side].over(ground) }) {
                    for role in [Palette.Role.ink, .quiet, .symbol] {
                        let ratio = palette[role][side].contrast(to: under)
                        if ratio < least - 0.001 { Issue.record("\(role) on \(String(ground.hex, radix: 16)): \(ratio)") }
                    }
                }
                #expect(palette.meaning(.warning, side).contrast(to: ground) >= 4.5)
            }
        }
    }
}
