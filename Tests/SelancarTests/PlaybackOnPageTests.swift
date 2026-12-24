import AppKit
import Network
import SelancarCore
import SelancarEngine
import Testing

@testable import Selancar

/// One of the two engines, with made-up pages.
private final class PretendEngine: BrowserEngine {
    let isSystem: Bool
    var pages: [PretendPage] = []
    /// Hosts with something from before.
    var cookies: Set<String> = []
    var asked: [String] = []
    var cleared: [String] = []
    var abilities: Set<EngineAbility> { isSystem ? [.askAI] : Set(EngineAbility.allCases) }

    init(isSystem: Bool) { self.isSystem = isSystem }

    func makePage() -> any PageEngine {
        let page = PretendPage()
        page.isSystem = isSystem
        pages.append(page)
        return page
    }
    func hasCookies(for url: URL) async -> Bool {
        asked.append(url.host() ?? "")
        return cookies.contains(url.host() ?? "")
    }
    func clearData(since time: Date?) async { cleared.append("all") }
    func clearData(ofSite site: String) async { cleared.append(site) }
}

private final class PretendPage: BlankPage, PageActions {
    var isSystem = false
    override var playsProtected: Bool { isSystem }
    /// Every address that was asked for, also the ones before a redirect.
    var loaded: [String] = []
    var isClosed = false
    /// What the script about players finds.
    var hasWaitingPlayer = false
    var documentURL: URL? { state.url }
    var previousURL: URL? { nil }
    var guardian: (any PageGuardian)?
    func run(_ script: String, _ values: [String: any Sendable]) async throws -> String? { hasWaitingPlayer ? "yes" : "no" }
    func cookies(for url: URL) async -> [PageCookie] { [] }
    override func load(_ url: URL) {
        loaded.append(url.absoluteString)
        super.load(url)
    }
    override func close() { isClosed = true }

    func wants(pressed: Bool) {
        state.wantsProtection = true
        state.needsProtection = pressed
        delegate?.pageDidChange(self)
    }
}

/// AI at work in a page, which would say yes to everything.
private final class EagerAI: PageGuardian {
    var asked = 0
    private func yes() -> Bool {
        asked += 1
        return true
    }
    func page(_ page: any PageEngine, mayOpen url: URL) async -> Bool { yes() }
    func page(_ page: any PageEngine, mayDownload url: URL, name: String) async -> Bool { yes() }
    func page(_ page: any PageEngine, asks question: String) async -> Bool? { yes() }
    func page(_ page: any PageEngine, says message: String) -> Bool { yes() }
}

extension AppTests {
    /// Which engine opens a site, and what the person sees and can say about it.
    @Suite struct PlaybackOnPageTests {
        private let main = PretendEngine(isSystem: false)
        private let system = PretendEngine(isSystem: true)
        private let shell: ShellModel
        private let window: BrowserWindow
        private let player = URL(string: "https://open.spotify.com/album/1")!
        private let other = URL(string: "https://films.example/watch")!

        init() {
            let system = system
            (shell, window) = testWindow(engine: EnginePair(main: main) { system })
        }

        private var playback: Playback { get throws { try #require(shell.space.playback) } }
        private var page: PageModel { get throws { try #require(shell.store.activePage) } }

        private func open(_ url: URL) async throws -> TabID {
            let id = shell.store.open(url, from: .keyboard)
            try await until("the address to load") { shell.store.models[id]?.page?.url == url }
            return id
        }

        @Test func `a known site opens with protected playback at once, and says so only the first time`() async throws {
            let id = try await open(player)
            #expect(try page.engine.playsProtected)
            let early = main.pages.flatMap(\.loaded)
            #expect(early.isEmpty, "our own engine never asked the site for anything")
            #expect(shell.notice?.text == "Opened with Protected playback so it can play here")
            shell.closeNotice()
            shell.store.close(id, from: .keyboard)
            _ = try await open(player)
            let now = try page
            #expect(now.engine.playsProtected && shell.notice == nil)
        }

        @Test func `Open Normally in the note goes on in the same tab and is remembered`() async throws {
            let id = try await open(player)
            try #require(shell.notice?.action).run()
            try await until("the normal engine") { shell.store.activePage?.engine.playsProtected == false }
            #expect(shell.store.activeID == id && main.pages.last?.loaded == [player.absoluteString])
            let isClosed = system.pages.allSatisfy(\.isClosed)
            #expect(try playback.isProtected(player) == false && isClosed)
        }

        @Test func `whoever has sign-ins there keeps them and gets the offer`() async throws {
            main.cookies = ["open.spotify.com"]
            let id = try await open(player)
            let now = try page
            #expect(now.engine.playsProtected == false && system.pages.isEmpty)
            try await until("the offer") { shell.playbackOfferInView != nil }
            #expect(shell.notice == nil)
            await window.rest()
            let area = PageTools.frame(in: window.stage.layout, shell: shell)
            #expect(area.height == PlaybackCard.height(try #require(shell.playbackOfferInView)), "it can be clicked")

            shell.answer(try #require(shell.playbackOfferInView), true)
            try await until("the other engine") { shell.store.activePage?.engine.playsProtected == true }
            #expect(shell.store.activeID == id && shell.playbackOffer == nil)
            #expect(try playback.isProtected(player) == true)
        }

        @Test func `a video that needs protection is offered, and Not Now is not asked again`() async throws {
            _ = try await open(other)
            try #require(main.pages.last).wants(pressed: true)
            try await until("the offer") { shell.playbackOfferInView?.place == "films.example" }
            shell.answer(try #require(shell.playbackOfferInView), false)
            #expect(shell.playbackOffer == nil && system.pages.isEmpty)
            #expect(try playback.choices.own.isEmpty, "only for now")
            _ = try await open(other)
            try #require(main.pages.last).wants(pressed: true)
            await window.rest()
            #expect(shell.playbackOffer == nil)
        }

        @Test func `a site known to protect its videos is asked about once, before anybody signs in`() async throws {
            let films = try #require(URL(string: "https://www.netflix.com/browse"))
            let id = try await open(films)
            #expect(try page.engine.playsProtected == false && shell.notice == nil, "it never switches by itself")
            try await until("the offer") { shell.playbackOfferInView?.kind == .usual }
            shell.answer(try #require(shell.playbackOfferInView), false)
            shell.store.close(id, from: .keyboard)
            _ = try await open(films)
            await window.rest()
            #expect(shell.playbackOffer == nil, "Not Now is remembered")
        }

        @Test func `only the part with the videos is meant, and Play Here counts for it alone`() async throws {
            let shop = try #require(URL(string: "https://www.amazon.com/dp/1"))
            let video = try #require(URL(string: "https://www.amazon.com/gp/video/detail/1"))
            let id = try await open(shop)
            await window.rest()
            #expect(shell.playbackOffer == nil)
            shell.store.load(video, in: id)
            try await until("the offer") { shell.playbackOfferInView != nil }
            shell.answer(try #require(shell.playbackOfferInView), true)
            try await until("the other engine") { shell.store.activePage?.engine.playsProtected == true }
            #expect(try playback.isProtected(video) == true)
            #expect(try playback.isProtected(shop) == false)
        }

        @Test func `a suggestion for everybody has the name of the site and the system, and nothing else`() throws {
            let form = try #require(PlaybackLists.form(for: "play.example.com"))
            let values = try #require(URLComponents(url: form, resolvingAgainstBaseURL: false)?.queryItems)
            #expect(form.host() == "github.com" && values.map(\.name) == ["template", "title", "site", "system"])
            #expect(values.last?.value == "macOS" && values[2].value == "play.example.com")
        }

        @Test func `a page that only looks what the browser can do is left alone`() async throws {
            _ = try await open(other)
            let page = try #require(main.pages.last)
            page.wants(pressed: false)
            // As long as five looks take.
            try await Task.sleep(for: .milliseconds(400))
            #expect(shell.playbackOffer == nil)

            _ = try await open(URL(string: "https://series.example/")!)
            let waiting = try #require(main.pages.last)
            waiting.hasWaitingPlayer = true
            waiting.wants(pressed: false)
            try await until("the offer") { shell.playbackOfferInView?.place == "series.example" }
        }

        @Test func `the offer goes with its site and its tab`() async throws {
            let first = try await open(other)
            try #require(main.pages.last).wants(pressed: true)
            try await until("the offer") { shell.playbackOfferInView != nil }
            _ = try await open(URL(string: "https://news.example/")!)
            #expect(shell.playbackOfferInView == nil, "another tab")
            shell.store.select(first, from: .keyboard)
            #expect(shell.playbackOfferInView != nil)
            shell.store.load(URL(string: "https://news.example/")!, in: first)
            #expect(shell.playbackOfferInView == nil, "another site")
        }

        @Test func `back and forward lead from one engine to the other`() async throws {
            let id = try await open(other)
            shell.store.load(player, in: id)
            try await until("the player") { shell.store.activePage?.url == player }
            var now = try page
            #expect(now.engine.playsProtected && now.canGoBack && !now.canGoForward)
            shell.store.goBack(try page)
            now = try page
            #expect(!now.engine.playsProtected && now.url == other && now.canGoForward)
            shell.store.goForward(try page)
            now = try page
            #expect(now.engine.playsProtected && now.url == player && now.canGoBack)
        }

        @Test func `a redirect to a player is stopped before our engine asks for it`() async throws {
            let id = try await open(other)
            let page = try #require(main.pages.last)
            #expect(await shell.store.page(page, changesEngineFor: other) == false)
            #expect(await shell.store.page(page, changesEngineFor: player))
            #expect(shell.store.activeID == id && shell.store.activePage?.engine.playsProtected == true)
            #expect(system.pages.last?.loaded == [player.absoluteString] && page.isClosed)
        }

        @Test func `a link to another site leaves the player, one of its own does not`() async throws {
            _ = try await open(player)
            let page = try #require(system.pages.last)
            #expect(!shell.store.page(page, takesElsewhere: URL(string: "https://open.spotify.com/search")!))
            #expect(!shell.store.page(page, takesElsewhere: URL(string: "https://accounts.spotify.com/login")!), "signing in")
            #expect(shell.store.page(page, takesElsewhere: other))
            try await until("the link") { shell.store.activePage?.url == other }
            #expect(try !self.page.engine.playsProtected)
        }

        @Test func `the mark opens what works here, and what does not says why`() async throws {
            _ = try await open(other)
            let bar = window.stage.layout.addressBar.width
            #expect(!shell.showsPlaybackMark && shell.siteButton(in: bar).width == 26)
            shell.perform(.showSite, from: .keyboard)
            #expect(shell.sitePanel.all.first == .engine, "any site can be opened with it")
            shell.closeSitePanel()

            _ = try await open(player)
            await window.rest()
            #expect(shell.showsPlaybackMark && shell.siteButton(in: bar).width > 26 + PlaybackMark.width(in: bar) - 1)
            shell.toggleSitePanel(from: .keyboard)
            #expect(shell.sitePanel.all.first == .always)
            let works = shell.playbackAbilities.filter(\.isThere).map(\.ability)
            #expect(works == [.askAI], "as its engine says")
            #expect(shell.alwaysProtectsSite)
            #expect(shell.pressInSitePanel(.space))
            let now = try page
            #expect(!shell.alwaysProtectsSite && now.engine.playsProtected, "the open tab stays as it is")
            await window.rest()
            #expect(shell.sitePanel.height > 200)

            _ = shell.pressInSitePanel(.downArrow)
            _ = shell.pressInSitePanel(.space)
            try await until("the normal engine") { shell.store.activePage?.engine.playsProtected == false }
            #expect(!shell.sitePanel.isOpen)
        }

        @Test func `what AI opens uses the list and changes nothing`() async throws {
            let id = shell.store.open(player, activate: false, task: "chat", from: .keyboard)
            try await until("the player") { shell.store.models[id]?.page?.url == player }
            #expect(shell.store.models[id]?.page?.engine.playsProtected == true)
            #expect(try playback.choices == PlaybackChoices(), "the person was never there")
            #expect(shell.notice == nil && shell.playbackOffer == nil)
        }

        @Test(arguments: PagePermission.allCases)
        func `only the person answers what a site asks for, also while AI works in the page`(kind: PagePermission) async throws {
            _ = try await open(other)
            let page = try #require(main.pages.last), ai = EagerAI()
            page.guardian = ai
            let answer = Task { await shell.store.page(page, asksFor: [kind], site: other) }
            try await until("the question") { shell.question != nil }
            await window.rest()
            #expect(shell.question != nil && ai.asked == 0, "it waits")
            shell.answer(try #require(shell.question), false)
            #expect(await answer.value == false)
        }

        @Test func `clearing reaches both engines`() async throws {
            await shell.space.engine.clearData(ofSite: "films.example")
            await shell.space.engine.clearData(since: nil)
            #expect(main.cleared == ["films.example", "all"] && system.cleared == main.cleared)
        }

        @Test func `a private window goes on from the choices and gives nothing back`() async throws {
            let kept = try playback
            try await until("the choices to be read") { kept.isReady }
            kept.choose(true, "films.example")
            let system = system
            let space = Space(
                profile: ProfileList().first, isPrivate: true, engine: EnginePair(main: main) { system }, folder: nil,
                playback: try playback.choices)
            let own = try #require(space.playback)
            #expect(own.isProtected(other) == true)
            own.choose(false, "films.example")
            #expect(try playback.isProtected(other) == true)
        }

        @Test func `a system without an engine of its own has nothing to choose`() async throws {
            let (shell, _) = testWindow(engine: main)
            let id = shell.store.open(player, from: .keyboard)
            try await until("the page") { shell.store.models[id]?.page?.url == player }
            try #require(main.pages.last).wants(pressed: true)
            #expect(shell.space.playback == nil && shell.playbackOffer == nil && !shell.showsPlaybackMark)
            shell.perform(.showSite, from: .keyboard)
            #expect(shell.sitePanel.playback == nil)
        }
    }

    /// The list from GitHub, with a server on this Mac in its place.
    @Suite(.serialized) struct PlaybackFetchTests {
        private nonisolated static func file(_ number: Int, _ host: String) -> String {
            #"{"format":1,"number":\#(number),"sites":[{"host":"\#(host)","systems":["mac"],"played":"2026-12-24"}]}"#
        }
        private let bundled = Data(Self.file(3, "old.example").utf8)

        private func lists(_ server: PretendServer, _ folder: URL? = nil) -> PlaybackLists {
            Preferences.store.removeObject(forKey: "playbackListLooked")
            PlaybackLists.isOn = true
            return PlaybackLists(address: server.address, folder: folder, bundled: bundled)
        }

        @Test func `a newer list is taken, kept, and asked for once a day without a word about the person`() async throws {
            let server = try await PretendServer(.ok(Self.file(4, "new.example")))
            let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: folder) }
            let lists = lists(server, folder)
            let now = Date(timeIntervalSince1970: 1_800_000_000)
            await lists.lookForNewer(now: now)
            #expect(lists.list.hosts == ["new.example"])
            await lists.lookForNewer(now: now + 3_600)
            #expect(server.requests.count == 1)
            let request = try #require(server.requests.first).lowercased()
            #expect(!request.contains("cookie") && !request.contains("referer") && request.contains("user-agent: selancar\r\n"))
            await lists.lookForNewer(now: now + 90_000)
            #expect(server.requests.count == 2)
            let next = PlaybackLists(address: nil, folder: folder, bundled: bundled)
            #expect(next.list.number == 4, "also after the next start")
        }

        @Test func `turned off, it never asks`() async throws {
            let server = try await PretendServer(.ok(Self.file(4, "new.example")))
            let lists = lists(server)
            PlaybackLists.isOn = false
            defer { PlaybackLists.isOn = true }
            await lists.lookForNewer()
            #expect(server.requests.isEmpty && lists.list.number == 3)
        }

        @Test(arguments: [
            PretendServer.Answer.ok(Self.file(2, "older.example")), .ok(Self.file(4, "*.example")), .ok("<html>"),
            .ok(String(repeating: " ", count: PlaybackList.maximumSize) + Self.file(4, "big.example")), .missing,
            .elsewhere,
        ])
        func `an older, broken, too big or moved list changes nothing`(answer: PretendServer.Answer) async throws {
            let server = try await PretendServer(answer)
            let lists = lists(server)
            await lists.lookForNewer()
            #expect(!server.requests.isEmpty)
            #expect(lists.list.number == 3 && lists.list.hosts == ["old.example"])
        }
    }
}

/// Answers everything on this Mac with the same thing.
final class PretendServer {
    nonisolated enum Answer: Sendable, CustomTestStringConvertible {
        case ok(String), missing
        /// To another host, which has a valid list.
        case elsewhere

        var testDescription: String {
            switch self {
            case .ok(let text): "\(text.trimmingCharacters(in: .whitespaces).prefix(60))"
            case .missing: "missing"
            case .elsewhere: "elsewhere"
            }
        }
    }

    private let listener: NWListener
    private(set) var requests: [String] = []
    private(set) var address = URL(string: "http://127.0.0.1/")!

    init(_ answer: Answer) async throws {
        let settings = NWParameters.tcp
        settings.requiredInterfaceType = .loopback
        listener = try NWListener(using: settings)
        listener.newConnectionHandler = { [weak self] connection in
            connection.start(queue: .main)
            connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { data, _, _, _ in
                MainActor.assumeIsolated {
                    guard let self else { return connection.cancel() }
                    self.requests.append(String(decoding: data ?? Data(), as: UTF8.self))
                    let text = self.text(answer)
                    connection.send(content: Data(text.utf8), completion: .contentProcessed { _ in connection.cancel() })
                }
            }
        }
        listener.start(queue: .main)
        try await until("the server") { self.listener.port != nil && self.listener.state == .ready }
        address = URL(string: "http://127.0.0.1:\(listener.port?.rawValue ?? 0)/list.json")!
    }

    private func text(_ answer: Answer) -> String {
        let list = #"{"format":1,"number":9,"sites":[{"host":"moved.example","systems":["mac"],"played":"2026-12-24"}]}"#
        func reply(_ status: String, _ body: String, _ more: String = "") -> String {
            "HTTP/1.1 \(status)\r\nContent-Length: \(body.utf8.count)\r\n\(more)Connection: close\r\n\r\n\(body)"
        }
        switch answer {
        case .ok(let body): return reply("200 OK", body)
        case .missing: return reply("404 Not Found", list)
        case .elsewhere:
            // The same server under its other name, so a followed redirect would really get a list.
            if requests.last?.lowercased().contains("host: localhost") == true { return reply("200 OK", list) }
            return reply("302 Found", "", "Location: http://localhost:\(listener.port?.rawValue ?? 0)/list.json\r\n")
        }
    }

    deinit { listener.cancel() }
}
