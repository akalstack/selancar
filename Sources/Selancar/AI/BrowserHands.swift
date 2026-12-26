import AppKit
import SelancarAI
import SelancarCore
import SelancarEngine

/// The core asks from its own threads. Everything about tabs and pages happens on the main thread.
nonisolated final class CoreBrowser: Browser {
    private let hands: BrowserHands

    init(_ hands: BrowserHands) { self.hands = hands }

    func facts(chat: String, action: BrowserAction) async throws -> Facts {
        try await hands.whileOpen { $0.hidden(try await $0.facts(chat, action)) }
    }
    func perform(chat: String, step: String?, action: BrowserAction, expected: Facts) async throws -> Outcome {
        try await hands.whileOpen { hands in
            let did = await hands.note(action, expected), shot = await hands.beginShot(chat, step, action, did)
            var outcome: Outcome
            do { outcome = try await hands.perform(chat, action, expected) } catch {
                hands.endShot(shot, nil)
                throw error
            }
            hands.endShot(shot, outcome)
            hands.keep(did, of: action, chat)
            if let tab = outcome.tab.flatMap({ TabID(text: $0.id) }) { outcome.macros = hands.macros(in: tab) }
            return hands.hidden(outcome)
        }
    }
    func signIn(chat: String, tab: String, known: Bool, alone: Bool) async throws -> SignInAnswer {
        try await hands.whileOpen { try await $0.signIn($0.id(tab), chat, isKnown: known, isAlone: alone) }
    }
    func undo(token: String) async throws { try await hands.whileOpen { try $0.undo(token) } }
    func checkPage(routine: String, url: String) async throws -> PageLook {
        try await hands.whileOpen { hands in
            let look = try await hands.look(at: url)
            return PageLook(url: hands.hidden(look.url), text: hands.hidden(look.text))
        }
    }
    func runMacro(run: String, plan: RoutineMacro, sites: [String]) async throws -> String {
        try await hands.whileOpen { $0.hidden(try await $0.center.routines.macros.run(run, plan, sites)) }
    }
}

/// Where one task works.
struct AgentWork {
    /// The tab the chat was started in.
    var home: TabID?
    /// Where the last question was asked.
    var asked: TabID?
    /// Tabs AI opened for it, in their order.
    var opened: [TabID] = []
    /// Where AI is now.
    var current: TabID?
    /// The view follows AI.
    var isWatched = false
    var lastAction = Date.distantPast
    /// Every page of the answer under way, and what goes on there.
    var pages = TaskPages()
    /// Which of them the live picture shows.
    var choice = PageChoice()
    /// Pages the person has taken over while AI goes on with the others.
    var paused: Set<TabID> = []
    /// Tabs AI does more in than reading. Only these are marked, guarded, and given back by a click of the person.
    var touched: Set<TabID> = []
    var watches: [TabID: PageWatch] = [:]
    /// What it did in the answer under way, as steps of a macro. Nil when that is no list of steps.
    var trail: [MacroHabits.Did]? = []
    /// Where it worked last, also when none of its tabs is left.
    weak var place: ShellModel?
}

/// Does in the browser what the core has allowed. It reports only what the page and the tab list say themselves,
/// compares again right before it acts, and never takes the keyboard, the pointer or the front window.
///
/// There is one for each profile. Which window it works in follows from the tab. It cannot name a tab, a page or a list of
/// another profile, because all it knows comes from the windows of its own.
final class BrowserHands {
    unowned let host: ProfileAI
    unowned let center: AICenter
    /// The same while there still is one. What goes on by itself after a step asks this.
    private(set) weak var openHost: ProfileAI?
    private weak var openCenter: AICenter?
    var chats: ChatController? { openHost?.chats }
    let signIns = SignIns()
    /// Tabs the person works in while AI waits, and what they typed there. It is only in memory, and only to hide it.
    var turns: [TabID: PersonsTurn] = [:]
    /// Elements in frames of other sites, from the last time each tab was read.
    var places: [TabID: [UInt64: FramePlace]] = [:]
    /// How fast AI goes on each site, together for all chats.
    var pace = SitePace()
    var refusedParts: [ObjectIdentifier: Int] = [:]
    /// The button that a test in the same form holds up.
    var waitsFor: [TabID: UInt64] = [:]
    /// Chats that tell the person when they are done, also when Selancar is in front.
    var telling: Set<String> = []
    /// Files that a chat saved, or that the person chose for it.
    var ownFiles: [String: Set<String>] = [:]
    private(set) var works: [String: AgentWork] = [:]
    /// Pictures for Replay that are being made.
    var shooting: [TabID: Task<Void, Never>] = [:]
    /// What must not be in them, by tab. Only in memory, and only while the task has the tab.
    var shownWords: [TabID: KnownWords] = [:]
    /// Where each chat was last, for how far a page moved since.
    var shownPlaces: [String: ShownPlace] = [:]
    /// How to take a change back. Only for this run: later the tabs are not the same any more.
    private var undos: [String: () -> Bool] = [:]
    private var undoOrder: [String] = []

    init(host: ProfileAI, center: AICenter) {
        self.host = host
        self.center = center
        openHost = host
        openCenter = center
    }

    /// The core may still ask after AI was turned off. While it is answered, these parts stay.
    func whileOpen<Result>(_ body: @MainActor (BrowserHands) async throws -> Result) async throws -> Result {
        guard let openHost, let openCenter else { throw BrowserError.NotPossible(reason: say("The window was closed.")) }
        defer { withExtendedLifetime((openHost, openCenter)) {} }
        do { return try await body(self) } catch { throw hidden(error) }
    }

    // MARK: Which window

    /// Where a task works: with its tabs, or where it was last, or in the window used last. Without any window, behind.
    func shell(for chat: String) -> ShellModel? {
        let work = works[chat]
        for tab in [work?.current, work?.asked, work?.home].compactMap({ $0 }) + (work?.opened ?? []) {
            if let shell = host.shell(of: tab) { return shell }
        }
        if let place = work?.place, host.shells.contains(where: { $0 === place }) { return place }
        return host.place()
    }

    func place(of chat: String) throws -> ShellModel {
        guard let shell = shell(for: chat) else { throw BrowserError.NotPossible(reason: say("The window was closed.")) }
        if works[chat] != nil, works[chat]?.place !== shell { works[chat]?.place = shell }
        return shell
    }

    /// The window closes, or a new one takes over what worked behind. Tabs of runs and of other apps go along, and neither
    /// notices.
    /// - Parameter other: Nil for another window of the profile, or the place behind them.
    func move(from shell: ShellModel, to other: ShellModel?) {
        for (chat, work) in works where chats?.worksAlone(chat) == true {
            let tabs = shell.store.inOrder(work.opened)
            guard !tabs.isEmpty, chats?.isWorking(chat) == true, let next = other ?? host.place(), next !== shell else {
                continue
            }
            willMove(tabs, from: shell)
            let moving = shell.store.giveAway(tabs)
            next.store.take(moving, activates: false, keepsTasks: true)
            works[chat]?.place = next
            tabs.forEach(didMove)
        }
    }

    /// Tasks without any tab, asked in the panel of this window. Nobody waits for them any more when it closes.
    func tasks(only shell: ShellModel) -> [String] {
        works.filter { chat, work in
            work.place === shell && chats?.isWorking(chat) == true && chats?.worksAlone(chat) != true
                && ([work.current, work.asked, work.home].compactMap { $0 } + work.opened).allSatisfy { host.model($0) == nil }
        }.map(\.key)
    }

    /// What lies behind a window comes out before the tab goes to another one.
    func willMove(_ tabs: [TabID], from shell: ShellModel) {
        for tab in tabs {
            guard let view = shell.store.models[tab]?.page?.engine.view, view.superview === shell.stage?.backstage else {
                continue
            }
            view.removeFromSuperview()
        }
    }

    /// The tab is in another window now. Its page wakes up there, when it is needed.
    func didMove(_ tab: TabID) {
        for (chat, work) in works where chats?.isWorking(chat) == true && isAwake(tab, in: work) { wake(tab) }
    }

    // MARK: Which tabs belong to AI

    /// From the first step in a tab until ten seconds after the last one, unless the person took over.
    func holds(_ tab: TabID, for chat: String) -> Bool {
        guard let work = works[chat], work.touched.contains(tab), work.watches[tab] != nil, turns[tab]?.isOpen != true, let chats,
            !chats.isPaused(chat), !work.paused.contains(tab)
        else { return false }
        return chats.isWorking(chat) || Date.now.timeIntervalSince(work.lastAction) < 10
    }

    /// The task that uses this tab right now.
    func chat(using tab: TabID) -> String? {
        guard turns[tab]?.isOpen != true else { return nil }
        return works.first {
            ($0.value.current == tab || $0.value.pages.isInUse(tab, at: .now)) && $0.value.touched.contains(tab)
                && chats?.isWorking($0.key) == true
        }?.key
    }

    /// The person took this page over while others go on. False when it is the only one, and the whole task waits.
    func takesOneOfSeveral(_ tab: TabID, of chat: String) -> Bool {
        works[chat]?.pages.all.contains {
            $0.id != tab && $0.doing != .paused && works[chat]?.pages.isInUse($0.id, at: .now) == true
        }
            == true
    }

    func hold(_ tab: TabID, of chat: String, _ isHeld: Bool) {
        change(chat) {
            if isHeld { $0.paused.insert(tab) } else { $0.paused.remove(tab) }
            $0.pages.set(tab, isHeld ? .paused : .done, at: .now)
        }
    }

    func change(_ chat: String, _ body: (inout AgentWork) -> Void) {
        body(&works[chat, default: AgentWork(home: chats?.home(of: chat))])
    }

    /// A question was asked in this tab, or in the panel of a window, for a task that has no tab.
    func begin(_ chat: String, in tab: TabID?, from shell: ShellModel?, watches: Bool) {
        change(chat) { work in
            if let tab {
                if work.home == nil || !work.opened.contains(tab) { work.home = tab }
                if work.current == nil { work.current = tab }
            }
            work.asked = tab
            work.isWatched = watches
            work.touched = []
            // A message that joins a running answer changes nothing about its pages.
            if chats?.isWorking(chat) != true {
                (work.pages, work.choice, work.paused, work.trail) = (TaskPages(), PageChoice(), [], [])
            }
            if let shell { work.place = shell }
        }
        if watches, let tab { chats?.watchedID = chats?.owners[tab] }
    }

    func stopWatching() { for chat in works.keys where works[chat]?.isWatched == true { works[chat]?.isWatched = false } }

    /// AI was turned off.
    func stop() {
        for chat in Array(works.keys) { forget(chat) }
        undos = [:]
        undoOrder = []
    }

    func didClose(_ tab: TabID) {
        turns.removeValue(forKey: tab)?.stop()
        places[tab] = nil
        shownWords[tab] = nil
        shownPlaces = shownPlaces.filter { $0.value.tab != tab }
        shooting[tab] = nil
        waitsFor[tab] = nil
        for chat in works.keys {
            works[chat]?.opened.removeAll { $0 == tab }
            works[chat]?.watches[tab] = nil
            works[chat]?.pages.remove(tab)
            works[chat]?.paused.remove(tab)
            if works[chat]?.current == tab { works[chat]?.current = nil }
            if works[chat]?.home == tab { works[chat]?.home = nil }
            if works[chat]?.asked == tab { works[chat]?.asked = nil }
        }
    }

    /// The task is over. Its pages stay guarded for ten more seconds, then they are ordinary pages again.
    func didEnd(_ chat: String) {
        endTurns(of: chat)
        for shell in host.shells { shell.space.passwords.forAI.taskEnded(chat) }
        guard let work = works[chat] else { return }
        for tab in work.watches.keys { rest(tab) }
        Task {
            try? await Task.sleep(for: .seconds(10))
            guard openHost != nil, openCenter != nil, chats?.isWorking(chat) != true else { return }
            for tab in work.watches.keys { release(tab, of: chat) }
        }
    }

    /// A run of a routine is over, and its tabs go with it. One that the person looks at or kept stays.
    func closeTabs(ofRun chat: String) {
        guard let work = works[chat] else { return }
        forget(chat)
        for shell in host.shells {
            let store = shell.store
            let done = work.opened.filter { store.tabs[$0]?.task != nil && !isShown($0, in: store) }
            if !done.isEmpty { store.close(done, from: .pointer, remembers: false) }
        }
        rememberTabs()
        host.tidyBehind()
    }

    private func rememberTabs() { Routines.rememberTabs(works.values.flatMap(\.opened), of: host.id) }

    /// In view, also when the window is not.
    private func isShown(_ tab: TabID, in store: BrowserStore) -> Bool {
        tab == store.tabs.activeID || store.tabs.split(of: store.tabs.activeID)?.open.contains(tab) == true
    }

    func forget(_ chat: String) {
        for tab in Array(works[chat]?.watches.keys ?? [:].keys) { release(tab, of: chat) }
        works[chat] = nil
        shownPlaces[chat] = nil
        telling.remove(chat)
        ownFiles[chat] = nil
    }

    private func release(_ tab: TabID, of chat: String) {
        if let watch = works[chat]?.watches.removeValue(forKey: tab),
            let page = host.model(tab)?.page?.engine as? any PageActions,
            page.guardian === watch
        {
            page.guardian = nil
        }
        shownWords[tab] = nil
        rest(tab)
    }

    private func watch(_ tab: TabID, _ page: any PageActions, for chat: String) -> PageWatch {
        change(chat) { $0.lastAction = .now }
        let watch = works[chat]?.watches[tab] ?? PageWatch(chat: chat, tab: tab, hands: self)
        works[chat]?.watches[tab] = watch
        watch.beginStep()
        page.guardian = watch
        return watch
    }

    enum Wish { case goesTo(URL), downloads(URL, name: String), asks(String) }

    /// Asks the core about something the page does by itself. A card may open.
    func may(_ wish: Wish, in tab: TabID, for chat: String) async -> Bool {
        guard let engine = center.engine, let facts = try? await tabFacts(tab) else { return false }
        let event: PageEvent =
            switch wish {
            case .goesTo(let url):
                .goesTo(
                    url: hidden(url.absoluteString), signedIn: await signIns.isSignedIn(url, in: host.model(tab)?.page?.engine))
            case .downloads(let url, let name): .downloads(url: hidden(url.absoluteString), name: hidden(name, on: facts.url))
            case .asks(let question): .asks(question: hidden(question, on: facts.url))
            }
        return await engine.pageMay(chat: chat, tab: hidden(facts), event: event)
    }

    // MARK: A page nobody looks at

    /// A page has to have a size to work normally. While AI works in one that is not in view, it lies behind everything
    /// else in its window. Without a window it is in none.
    private func wake(_ tab: TabID) {
        guard let shell = host.shell(of: tab), let view = shell.store.models[tab]?.page?.engine.view else { return }
        guard view.superview == nil || view.isHiddenOrHasHiddenAncestor, !isInView(tab) else { return }
        let area = shell.stage?.pageArea.size ?? .zero
        let size = area.width > 200 && area.height > 200 ? area : CGSize(width: 1200, height: 800)
        view.autoresizingMask = []
        view.isHidden = false
        shell.stage?.backstage.addSubview(view)
        view.frame = CGRect(origin: .zero, size: size)
    }

    /// Pages that AI uses go on behind the window when their tab leaves the view.
    func viewChanged() {
        for (chat, work) in works where chats?.isWorking(chat) == true {
            for tab in Set(work.pages.all.map(\.id) + [work.current].compactMap { $0 }) where isAwake(tab, in: work) { wake(tab) }
        }
    }

    private func isAwake(_ tab: TabID, in work: AgentWork) -> Bool {
        work.current == tab || work.pages.page(tab).map { $0.doing != .done && $0.doing != .paused } == true
    }

    private func rest(_ tab: TabID) {
        guard let view = host.model(tab)?.page?.engine.view, let place = view.superview,
            host.shells.contains(where: { $0.stage?.backstage === place })
        else { return }
        view.removeFromSuperview()
    }

    /// On screen, with or without a chat beside it.
    func isInView(_ tab: TabID) -> Bool {
        guard let shell = host.shell(of: tab) else { return false }
        let store = shell.store,
            pages = store.tabs.split(of: store.tabs.activeID)?.panes ?? [store.tabs.activeID].compactMap { $0 }
        return pages.contains(tab) && shell.view == .page && shell.isWindowVisible
    }

    // MARK: Facts

    func page(_ tab: TabID) throws -> any PageActions & PageEngine {
        guard let model = host.model(tab) else { throw BrowserError.TabIsClosed }
        guard let page = model.page?.engine as? any PageActions & PageEngine else {
            throw BrowserError.NotPossible(reason: say("This page is not loaded."))
        }
        try leaveToExtension(page)
        // The gate says no before. This holds when a tab goes there in between.
        guard Self.isForAI(page.documentURL ?? page.state.url) else {
            throw BrowserError.NotPossible(reason: "Pages of extensions and of the browser are only for the person.")
        }
        return page
    }

    /// One at a time. The person decides who, with Stop in the line above the page.
    private func leaveToExtension(_ page: any PageEngine) throws {
        guard page.state.isDriven else { return }
        throw BrowserError.NotPossible(
            reason: say("An extension controls this tab. The person has to stop it first, above the page."))
    }

    /// Extensions, among them the ones that keep passwords, and the browser's own pages are not.
    static func isForAI(_ url: URL?) -> Bool {
        guard var text = url?.absoluteString.lowercased() else { return true }
        // These carry the address of the page they came from.
        while let wrapped = ["blob:", "filesystem:", "view-source:"].first(where: text.hasPrefix) {
            text.removeFirst(wrapped.count)
        }
        guard let scheme = text.split(separator: ":").first else { return true }
        return !scheme.hasSuffix("extension") && !scheme.hasPrefix("chrome") && scheme != "devtools" && scheme != "selancar"
    }

    func id(_ text: String) throws -> TabID {
        guard let id = TabID(text: text), host.tab(id) != nil else { throw BrowserError.TabIsClosed }
        return id
    }

    /// - Parameter page: What the page just said about itself. Without it, the page is asked.
    func tabFacts(_ id: TabID, _ said: PageReader.Page? = nil) async throws -> TabFacts {
        guard let tab = host.tab(id) else { throw BrowserError.TabIsClosed }
        let engine = host.model(id)?.page?.engine
        if turns[id]?.isOpen == true {
            // Which site it is may be known. Everything else is between the person and the page.
            return TabFacts(id: id.text, url: Self.site(of: tab.url), title: "", signedIn: true, private: false)
        }
        guard let page = engine as? any PageActions, let url = page.documentURL else {
            let url = tab.url
            return TabFacts(
                id: id.text, url: shown(url, in: id), title: shown(tab.title, in: id),
                signedIn: await url.async { await signIns.isSignedIn($0, in: engine) } ?? false, private: false)
        }
        var said = said
        // Without its word, a site counts as one where the person is signed in.
        if said == nil, !works.values.contains(where: { $0.watches[id]?.isStanding == true }) {
            await know(id, page)
            said = try? await page.run(PageScript.facts, ["ids": "[]"]).async { try await PageReader.page($0) }
        }
        let now = said.flatMap { URL(string: $0.url) } ?? url
        return TabFacts(
            id: id.text, url: said?.url ?? shown(url, in: id), title: said?.title ?? shown(tab.title, in: id),
            signedIn: await signIns.isSignedIn(now, in: engine, pageSaysSo: said?.signsIn ?? true), private: false)
    }

    /// - Parameter elements: They come back in the same order.
    private func facts(_ tab: String, elements: [UInt64] = []) async throws -> Facts {
        let id = try id(tab)
        try mayLook(id)
        guard !elements.isEmpty else { return Facts(tab: try await tabFacts(id), targetSignedIn: false) }
        let page = try page(id)
        await know(id, page)
        let json: String?
        let spot = try spot(of: elements, in: id, page)
        do { json = try await spot.run(PageScript.facts, ["ids": PageReader.list(elements)]) } catch { throw Self.explain(error) }
        guard let json else { throw BrowserError.PageChanged }
        let said = try await PageReader.page(json)
        // A frame knows nothing about the page around it.
        return Facts(
            tab: try await tabFacts(id, spot.place == nil ? said : nil), elements: said.elements, targetSignedIn: false)
    }

    static func explain(_ error: any Error) -> BrowserError {
        if let error = error as? BrowserError { return error }
        if let error = error as? PageScriptError, error.message.contains("secret") {
            return .NotPossible(reason: "Passwords and cards are only typed by the person.")
        }
        return .PageChanged
    }

    func facts(_ chat: String, _ action: BrowserAction) async throws -> Facts {
        // Before the question, so what the person should know stands above it.
        if Self.page(of: action)?.doing == .acting { chats?.willAct(chat) }
        var facts: Facts
        var target: URL?
        switch action {
        case .readPage(let tab), .takePicture(let tab), .findInPage(let tab, _), .scroll(let tab, .up), .scroll(let tab, .down),
            .scroll(let tab, .top), .scroll(let tab, .bottom):
            return try await self.facts(tab)
        case .scroll(let tab, .element(let element)): return try await self.facts(tab, elements: [element])
        case .openAddress(let tab, let url):
            facts = try await tab.async { try await self.facts($0) } ?? Facts(targetSignedIn: false)
            target = URL(string: url)
        case .search(let tab, let query):
            facts = try await tab.async { try await self.facts($0) } ?? Facts(targetSignedIn: false)
            // Only its search page: whatever else is on that site is asked about like any other.
            target = try place(of: chat).space.search.engine.url(for: query)
        case .goBack(let tab):
            facts = try await self.facts(tab)
            target = try page(id(tab)).previousURL
        case .click(let tab, let element), .typeText(let tab, let element, _, _), .choose(let tab, let element, _),
            .upload(let tab, let element, _, _):
            facts = try await self.facts(tab, elements: [element])
            let touched = facts.elements.first
            facts.targetUrl = touched?.href
            let leads = touched?.href ?? touched?.form?.actionUrl ?? facts.tab?.url
            facts.targetSignedIn = await isSignedIn(leads.flatMap(URL.init(string:)), near: tab)
            return facts
        case .fillIn(let tab, let fields):
            facts = try await self.facts(tab, elements: fields.map(\.element))
            facts.targetSignedIn = facts.tab?.signedIn ?? true
            return facts
        case .changeSetting(let key, let value):
            facts = Facts(targetSignedIn: false)
            guard let item = SettingsCatalog(shell: try place(of: chat))[key] else { return facts }
            let new = value.trimmingCharacters(in: .whitespaces).lowercased()
            if !item.isProtected, !item.values.contains(new) {
                throw BrowserError.NotPossible(reason: "\(item.title) can be: \(item.values.joined(separator: ", ")).")
            }
            facts.setting = SettingFacts(
                key: item.key, title: item.title, value: item.get(), newValue: new, protected: item.isProtected)
            return facts
        case .handOver(let tab), .takeBack(let tab): return Facts(tab: try await tabFacts(id(tab)), targetSignedIn: false)
        case .pageProblems(let tab), .findOffers(let tab): return try await self.facts(tab)
        case .useOffer(let tab, let offer, _, _):
            facts = try await self.facts(tab)
            facts.offer = try await self.offer(offer, in: id(tab))
            facts.targetSignedIn = facts.tab?.signedIn ?? true
            return facts
        case .runMacro(let tab, let macro, _, _, _):
            facts = try await self.facts(tab)
            facts.personMacro = macroFacts(macro, in: try id(tab))
            facts.targetSignedIn = facts.tab?.signedIn ?? true
            return facts
        case .readDownload(let name):
            guard let file = download(named: name) else { throw BrowserError.NotFound(what: "that file in the downloads") }
            return Facts(tab: nil, targetSignedIn: false, ownFile: isOwn(file, of: chat))
        case .remove(let kind, let ids): return Facts(targetSignedIn: false, changes: removals(kind, ids))
        case .saveQuickLink(let wish):
            let link: QuickLink
            do { link = try QuickLinks.made(of: wish) } catch {
                throw BrowserError.NotPossible(reason: (error as? QuickLink.Problem)?.words ?? say("This is no Quick Link."))
            }
            let shell = try place(of: chat)
            guard !shell.space.isPrivate else { throw BrowserError.NotPossible(reason: "A private window keeps no Quick Links.") }
            guard link.word.map({ !shell.space.quickLinks.book.words().contains($0) }) ?? true else {
                throw BrowserError.NotPossible(reason: QuickLink.Problem.taken.words)
            }
            return Facts(
                targetSignedIn: false,
                changes: [
                    say("“\(link.usage)” opens \(link.example?.absoluteString ?? "")"),
                    say("On \(link.host) only, in the address bar"),
                ])
        case .findTabs, .findQuickLinks, .findHistory, .findBookmarks, .findDownloads, .findSettings, .show, .showTab, .closeTabs,
            .groupTabs,
            .pinTabs, .moveTabs, .splitTabs, .saveBookmark, .installExtension, .saveFile, .tellWhenDone,
            .makeTheme:
            return Facts(targetSignedIn: false)
        }
        facts.targetUrl = target?.absoluteString
        facts.targetSignedIn = await isSignedIn(target, near: facts.tab?.id)
        return facts
    }

    /// Any page can say which cookies the browser keeps.
    private func isSignedIn(_ url: URL?, near tab: String?) async -> Bool {
        guard let url else { return true }
        let page =
            tab.flatMap(TabID.init(text:)).flatMap { host.model($0)?.page?.engine }
            ?? host.shells.lazy.compactMap(\.store.anyPage).first
        await signIns.willOpen(url, in: page, isKnown: isKnown(url))
        return await signIns.isSignedIn(url, in: page)
    }

    /// The person was on this site in this run, in a tab of their own.
    private func isKnown(_ url: URL) -> Bool {
        let mine = Set(
            works.values.flatMap(\.opened)
                + works.values.compactMap { $0.home }.filter { host.model($0)?.place.isFromChat == true })
        return host.allTabs.contains { $0.task == nil && !mine.contains($0.id) && $0.url?.siteName == url.siteName }
    }

    // MARK: Doing

    func perform(_ chat: String, _ action: BrowserAction, _ expected: Facts) async throws -> Outcome {
        // The first step of a run may come before the first word about it.
        await chats?.core?.meet(chat)
        let place = Self.page(of: action)
        if let place, let page = host.model(place.tab)?.page?.engine { try leaveToExtension(page) }
        if let place { begin(place.tab, place.doing, chat) }
        defer {
            if let place { end(place.tab, chat) }
            chats?.showPlace(of: chat)
        }
        switch action {
        case .scroll(let tab, _), .goBack(let tab), .click(let tab, _), .typeText(let tab, _, _, _), .fillIn(let tab, _),
            .choose(let tab, _, _), .upload(let tab, _, _, _), .openAddress(.some(let tab), _), .search(.some(let tab), _),
            .useOffer(let tab, _, _, _), .runMacro(let tab, _, _, _, _):
            if let tab = TabID(text: tab) { change(chat) { $0.touched.insert(tab) } }
        default: break
        }
        switch action {
        case .handOver(let tab): return try await handOver(id(tab), chat)
        case .takeBack(let tab): return try await takeBack(id(tab))
        case .pageProblems(let tab): return try await problems(id(tab), expected, chat)
        case .saveFile(let name, let format, let text): return try await save(name, format, text, for: chat)
        case .readDownload(let name): return try await readDownload(name)
        case .tellWhenDone:
            telling.insert(chat)
            Task { await News.ask() }
            return Outcome()
        case .readPage(let tab): return try await read(id(tab), expected, chat)
        case .findOffers(let tab): return try await findOffers(id(tab), expected, chat)
        case .useOffer(let tab, let offer, _, let input): return try await use(offer, input, in: id(tab), expected, chat)
        case .runMacro(let tab, let macro, _, let blanks, let goesOn):
            return try await runMacro(macro, blanks, goesOn: goesOn, in: id(tab), expected, chat)
        case .takePicture(let tab): return try await takePicture(id(tab), expected, chat)
        case .findInPage(let tab, let text): return try await find(text, id(tab), expected, chat)
        case .scroll(let tab, let to): return try await scroll(id(tab), to, expected, chat)
        case .openAddress(let tab, _), .search(let tab, _):
            guard let url = expected.targetUrl.flatMap(URL.init(string:)) else { throw BrowserError.PageChanged }
            return try await open(url, in: tab.map(id), expected, chat)
        case .goBack(let tab): return try await goBack(id(tab), expected, chat)
        case .click(let tab, let element):
            let id = try id(tab)
            try await aim(at: element, in: id, chat, presses: true)
            return try await act(.press, PageScript.press, elements: [element], in: id, expected, chat)
        case .typeText(let tab, let element, let text, let submit):
            let id = try id(tab)
            try await aim(at: element, in: id, chat)
            return try await act(
                .type([text], submits: submit), PageScript.type, elements: [element],
                ["texts": PageReader.list([text]), "submits": submit], in: id, expected,
                chat)
        case .fillIn(let tab, let fields):
            let id = try id(tab)
            if let first = fields.first { try await aim(at: first.element, in: id, chat) }
            return try await act(
                .type(fields.map(\.text), submits: false), PageScript.type, elements: fields.map(\.element),
                ["texts": PageReader.list(fields.map(\.text)), "submits": false], in: id, expected, chat)
        case .choose(let tab, let element, let option):
            let id = try id(tab)
            try await aim(at: element, in: id, chat)
            return try await act(
                .choose(option), PageScript.choose, elements: [element], ["option": option], in: id, expected, chat)
        case .upload(let tab, let element, let path, let name):
            let id = try id(tab)
            let file = try await Self.file(at: path)
            try await aim(at: element, in: id, chat)
            return try await act(
                nil, PageScript.upload, elements: [element], ["name": name, "mime": file.mime, "data": file.data], in: id,
                expected,
                chat)
        default: return try await operate(chat, action, expected)
        }
    }

    /// The page a step is about, and whether AI does more there than reading.
    private static func page(of action: BrowserAction) -> (tab: TabID, doing: TaskPage.Doing)? {
        switch action {
        case .readPage(let tab), .takePicture(let tab), .findInPage(let tab, _), .pageProblems(let tab), .findOffers(let tab),
            .openAddress(.some(let tab), _), .search(.some(let tab), _), .goBack(let tab), .scroll(let tab, _):
            TabID(text: tab).map { ($0, .reading) }
        case .click(let tab, _), .typeText(let tab, _, _, _), .fillIn(let tab, _), .choose(let tab, _, _),
            .upload(let tab, _, _, _), .useOffer(let tab, _, _, _), .runMacro(let tab, _, _, _, _):
            TabID(text: tab).map { ($0, .acting) }
        default: nil
        }
    }

    private func begin(_ tab: TabID, _ doing: TaskPage.Doing, _ chat: String) {
        change(chat) { $0.pages.begin(tab, doing, at: .now) }
        chats?.showPlace(of: chat)
    }

    private func end(_ tab: TabID, _ chat: String) { change(chat) { $0.pages.end(tab, at: .now) } }

    @concurrent private static func file(at path: String) async throws -> (data: String, mime: String) {
        let url = URL(fileURLWithPath: path)
        guard let data = try? Data(contentsOf: url) else { throw BrowserError.NotFound(what: "the file") }
        return (data.base64EncodedString(), Attachments.mime(of: url))
    }

    /// The person can stop or take over at any moment, also between two halves of a step.
    /// - Parameter tab: One of several pages can be the person's while AI goes on with the others.
    func check(_ chat: String, _ tab: TabID? = nil) throws {
        if let tab { try mayLook(tab) }
        try Task.checkCancellation()
        guard let chats, chats.isWorking(chat), host.ai.isOn(.browsing) else { throw CancellationError() }
        if chats.isPaused(chat) || tab.map({ works[chat]?.paused.contains($0) == true }) == true {
            throw BrowserError.PageChanged
        }
    }

    /// The page has to be loaded and awake, and AI is there from now on.
    func enter(_ tab: TabID, _ chat: String) async throws -> (page: any PageActions & PageEngine, watch: PageWatch) {
        try check(chat, tab)
        try mayLook(tab)
        if let store = host.shell(of: tab)?.store, store.models[tab]?.page == nil, let url = store.tabs[tab]?.url {
            store.load(url, in: tab)
        }
        let page = try page(tab)
        let watch = watch(tab, page, for: chat)
        change(chat) { $0.current = tab }
        wake(tab)
        chats?.showPlace(of: chat)
        try await waitUntilLoaded(tab, watch)
        try mayLook(tab)
        await know(tab, page)
        return (page, watch)
    }

    /// Some pages never stop loading. What is there after a while is enough.
    func waitUntilLoaded(_ tab: TabID, _ watch: PageWatch) async throws {
        let start = ContinuousClock.now
        while true {
            guard let model = host.model(tab)?.page else { throw BrowserError.TabIsClosed }
            switch model.engine.state.failure {
            case .couldNotLoad(_, let reason): throw BrowserError.CouldNotLoad(reason: reason)
            case .stopped: throw BrowserError.CouldNotLoad(reason: PageWarning.forAI)
            case .crashed: throw BrowserError.CouldNotLoad(reason: say("The page stopped working."))
            case nil: break
            }
            if !model.engine.state.isLoading || watch.isAsking { return }
            let time = ContinuousClock.now - start
            let isThere = (model.engine as? any PageActions)?.documentURL != nil
            if isThere, time > .seconds(6) { return }
            if time > .seconds(25) { throw BrowserError.CouldNotLoad(reason: say("It took too long.")) }
            try await Task.sleep(for: .milliseconds(40))
        }
    }

    func settle(_ page: any PageActions, quiet: Int = 200, limit: Int = 1200) async {
        _ = try? await page.run(PageScript.settle, ["quiet": quiet, "limit": limit])
    }

    func outcome(_ tab: TabID, _ watch: PageWatch, note: String? = nil) async throws -> Outcome {
        change(watch.chat) { $0.lastAction = .now }
        let notes = [note, watch.takeMessages()].compactMap { $0 }.joined(separator: " ")
        return Outcome(tab: try await tabFacts(tab), note: notes.isEmpty ? nil : notes)
    }

    /// AI may read in the reader view. What it does, it does on the page itself.
    func leaveReader(_ tab: TabID) { host.shell(of: tab)?.store.closeReader(tab) }

    /// The site the person allowed is not the one that is there now.
    func compare(_ expected: Facts, _ url: String) throws {
        guard let old = expected.tab.flatMap({ URL(string: $0.url) }) else { return }
        if let now = URL(string: url), now.siteName == old.siteName || old.absoluteString == "about:blank" { return }
        throw BrowserError.PageChanged
    }

    private func read(_ tab: TabID, _ expected: Facts, _ chat: String) async throws -> Outcome {
        let (page, watch) = try await enter(tab, chat)
        await settle(page)
        try await expectNoCheck(page)
        guard let json = try? await page.run(PageScript.read, [:]) else { throw BrowserError.PageChanged }
        var said = try await PageReader.page(json)
        let paper = try await PaperReader.read(page)
        try compare(expected, said.url)
        if paper == nil {
            said = await readFrames(of: said, in: tab, page)
            if let check = await pageCheck(page) { said.parts.append(Self.words(about: check)) }
        }
        try check(chat, tab)
        change(chat) { $0.lastAction = .now }
        guard let paper else {
            var facts = try await tabFacts(tab, said)
            // What a frame shows may be as private as a page of its site.
            for address in said.otherSites where !facts.signedIn {
                facts.signedIn = await isSignedIn(URL(string: address), near: tab.text)
            }
            return Outcome(tab: facts, page: said.parts, offers: await offers(of: page), note: watch.takeMessages())
        }
        let parts = await PaperReader.parts(paper)
        return Outcome(tab: try await tabFacts(tab, said), page: parts, note: PaperReader.note(paper))
    }

    private func takePicture(_ tab: TabID, _ expected: Facts, _ chat: String) async throws -> Outcome {
        let (page, watch) = try await enter(tab, chat)
        await settle(page)
        try await expectNoCheck(page)
        guard let image = try await covered(tab, page), let data = await Picture.jpeg(image, width: 1280) else {
            throw BrowserError.NotPossible(reason: "This page cannot be shown as a picture.")
        }
        try mayLook(tab)
        var outcome = try await outcome(tab, watch)
        try compare(expected, outcome.tab?.url ?? "")
        outcome.picture = data
        return outcome
    }

    private func find(_ text: String, _ tab: TabID, _ expected: Facts, _ chat: String) async throws -> Outcome {
        let (page, watch) = try await enter(tab, chat)
        if let paper = try await PaperReader.read(page) {
            let found = await PaperReader.find(text, in: paper)
            if let number = found.page { (page as? any PaperPage)?.showPaper(page: number) }
            return try await finding(text, found.count, found.near, in: tab, expected, watch)
        }
        let isCalm = !isInView(tab) || host.motion.effects == .reduced
        let json = try? await page.run(PageScript.find, ["text": text, "isCalm": isCalm])
        guard let found = PageReader.decode(PageReader.Found.self, json) else { throw BrowserError.PageChanged }
        if let box = found.box.flatMap(PageReader.rect), isInView(tab) { chats?.point(at: box.scaled(by: page.zoom), in: tab) }
        return try await finding(text, found.count, found.near, in: tab, expected, watch)
    }

    private func finding(
        _ text: String, _ count: Int, _ near: [String], in tab: TabID, _ expected: Facts, _ watch: PageWatch
    ) async throws -> Outcome {
        let note =
            count == 0 ? say("“\(text)” is not on this page.") : "Found \(count) times. Near it: " + near.joined(separator: " … ")
        let outcome = try await outcome(tab, watch, note: note)
        try compare(expected, outcome.tab?.url ?? "")
        return outcome
    }

    private func scroll(_ tab: TabID, _ to: ScrollTo, _ expected: Facts, _ chat: String) async throws -> Outcome {
        let (page, watch) = try await enter(tab, chat)
        if let paper = try await PaperReader.read(page, withText: false), let viewer = page as? any PaperPage {
            let last = max(1, paper.pages.count)
            let number =
                switch to {
                case .up: max(1, paper.now - 1)
                case .down: min(last, paper.now + 1)
                case .top: 1
                case .bottom: last
                case .element: throw BrowserError.PageChanged
                }
            viewer.showPaper(page: number)
            await settle(page, quiet: 120, limit: 600)
            return try await outcome(tab, watch, note: "Page \(number) of \(last) is in view.")
        }
        let isCalm = !isInView(tab) || host.motion.effects == .reduced
        let place: String
        switch to {
        case .up: place = "up"
        case .down: place = "down"
        case .top: place = "top"
        case .bottom: place = "bottom"
        case .element(let element):
            guard let box = await reveal(element, in: tab, page, isCalm: isCalm) else { throw BrowserError.PageChanged }
            if isInView(tab) { chats?.point(at: box, in: tab) }
            return try await outcome(tab, watch)
        }
        func turn() async -> PageReader.Scrolled? {
            PageReader.decode(PageReader.Scrolled.self, try? await page.run(PageScript.scroll, ["to": place, "isCalm": isCalm]))
        }
        guard let now = await turn() else { throw BrowserError.PageChanged }
        let percent = Int(now.percent ?? 0)
        if now.wheel != 0, let input = page as? any PageInput { try? await input.turnWheel(by: now.wheel) }
        await settle(page, quiet: 120, limit: 600)
        return try await outcome(tab, watch, note: "The page is scrolled to \(percent) percent.")
    }

    // MARK: Opening

    private func open(_ url: URL, in given: TabID?, _ expected: Facts, _ chat: String) async throws -> Outcome {
        try check(chat)
        guard Self.isForAI(url) else { throw BrowserError.NotPossible(reason: "Only the person can open this page.") }
        let tab: TabID
        if let given {
            tab = given
            let now = try await tabFacts(given)
            guard now.url == expected.tab?.url else { throw BrowserError.PageChanged }
            try await keepPace(.page, on: url) { try check(chat, given) }
            leaveReader(given)
            let page = try page(given)
            watch(given, page, for: chat).allowed = [url]
            page.load(url)
        } else {
            try await keepPace(.page, on: url) { try check(chat) }
            tab = openTab(url, for: chat, in: try place(of: chat).store)
            begin(tab, .reading, chat)
        }
        defer { if given == nil { end(tab, chat) } }
        // The engine says that it is loading a moment later.
        try await Task.sleep(for: .milliseconds(60))
        let (page, watch) = try await enter(tab, chat)
        // What slides into view is not empty.
        chats?.follow(chat, to: tab)
        await settle(page, quiet: 150, limit: 800)
        let outcome = try await outcome(tab, watch, note: watch.isAsking ? "The page waits for the person's answer." : nil)
        return watch.isAsking ? outcome : await lookAround(page, outcome, isNew: true)
    }

    /// What came of a step: a test whether a person is there, or a server that does not want this visit.
    func lookAround(_ page: any PageActions & PageEngine, _ outcome: Outcome, isNew: Bool) async -> Outcome {
        var outcome = outcome
        outcome.personCheck = await openCheck(page)?.maker
        if outcome.personCheck == nil, let word = hear(page, isNew: isNew) {
            outcome.note = [outcome.note, word].compactMap { $0 }.joined(separator: " ")
        }
        return outcome
    }

    /// The person started something that needs this page. What goes wrong with it, AI finds out when it reads it.
    func openPage(_ url: URL, for chat: String) async throws -> TabID {
        let tab = openTab(url, for: chat, in: try place(of: chat).store)
        // The engine says that it is loading a moment later.
        try await Task.sleep(for: .milliseconds(60))
        if let page = try? page(tab) { try? await waitUntilLoaded(tab, watch(tab, page, for: chat)) }
        return tab
    }

    /// The first page of a chat that fills its tab opens beside it. All others open behind, and are listed in the task.
    private func openTab(_ url: URL, for chat: String, in store: BrowserStore) -> TabID {
        change(chat) { _ in }
        let guarded: (TabID, any PageEngine) -> Void = { [self] tab, engine in
            guard let page = engine as? any PageActions else { return }
            watch(tab, page, for: chat).allowed = [url]
        }
        if let home = works[chat]?.home, let model = store.models[home], model.place.isFromChat, model.page == nil {
            store.load(url, in: home, prepare: { guarded(home, $0) })
            model.place.addPage()
            change(chat) { $0.touched.insert(home) }
            host.shell(of: home)?.didAddPage(to: home)
            return home
        }
        let from = works[chat]?.current ?? works[chat]?.home
        let tab = store.open(
            url, activate: false, opener: from.flatMap { store.tabs[$0] == nil ? nil : $0 }, task: chat, from: .pointer,
            prepare: guarded)
        join(tab, chat)
        return tab
    }

    /// The tab belongs to the task from now on.
    func join(_ tab: TabID, _ chat: String) {
        change(chat) {
            $0.opened.append(tab)
            $0.touched.insert(tab)
        }
        chats?.attach(tab, toCore: chat)
        guard let store = host.shell(of: tab)?.store else { return }
        store.models[tab]?.isPanelOpen = true
        if chats?.isRunOfRoutine(chat) == true { rememberTabs() }
        // A page opened it, and did not know for whom.
        if store.tabs[tab]?.task == nil { store.arrange { $0.setAside([tab], for: chat) } }
    }

    /// A page of AI opened a new tab by itself. It stays behind.
    func pageOpened(_ tab: TabID, from opener: TabID) {
        guard let (chat, _) = works.first(where: { $0.value.watches[opener] != nil && holds(opener, for: $0.key) }) else {
            return
        }
        join(tab, chat)
        news[opener] = tab
        if let page = host.model(tab)?.page?.engine as? any PageActions { _ = watch(tab, page, for: chat) }
        wake(tab)
    }
    /// New tabs that pages opened, by the page they came from.
    private var news: [TabID: TabID] = [:]

    private func goBack(_ tab: TabID, _ expected: Facts, _ chat: String) async throws -> Outcome {
        leaveReader(tab)
        let (page, watch) = try await enter(tab, chat)
        guard let back = page.previousURL, back.absoluteString == expected.targetUrl else { throw BrowserError.PageChanged }
        watch.allowed = [back]
        page.goBack()
        try await Task.sleep(for: .milliseconds(120))
        try await waitUntilLoaded(tab, watch)
        await settle(page, quiet: 150, limit: 800)
        return try await outcome(tab, watch)
    }

    // MARK: Pressing and typing

    /// Shows where AI acts, but only to someone who looks.
    private func aim(at element: UInt64, in tab: TabID, _ chat: String, presses: Bool = false) async throws {
        let (page, _) = try await enter(tab, chat)
        guard isInView(tab) else { return }
        let isCalm = host.motion.effects == .reduced
        guard let box = await reveal(element, in: tab, page, isCalm: isCalm) else { return }
        await chats?.aim(at: box, in: tab, presses: presses)
        try check(chat, tab)
    }

    /// - Parameter step: The same step for a hand. Nil when only a script can do it.
    private func act(
        _ step: Step?, _ script: String, elements: [UInt64], _ values: [String: any Sendable] = [:], in tab: TabID,
        _ expected: Facts,
        _ chat: String
    ) async throws -> Outcome {
        try check(chat, tab)
        leaveReader(tab)
        let page = try page(tab)
        let watch = watch(tab, page, for: chat)
        watch.allowed = expected.elements.flatMap { [$0.href, $0.form?.actionUrl] }.compactMap { $0 }.compactMap(
            URL.init(string:))
        news[tab] = nil
        var values = values
        values["ids"] = PageReader.list(elements)
        let spot = try spot(of: elements, in: tab, page)
        values["expected"] = try await PageReader.expected(
            expected, in: spot.place == nil ? nil : expected.elements.first?.frameUrl)
        try check(chat, tab)

        let before = page.documentURL
        try await keepPace(.action, on: before) { try check(chat, tab) }
        // A form with a test in it goes out only once the person has done that.
        let sends = if case .type(_, submits: true)? = step { true } else { expected.elements.first?.submits == true }
        waitsFor[tab] = nil
        if step != nil, let first = elements.first, let found = await pageCheck(page, before: sends ? first : nil),
            found.blocks || sends
        {
            if sends, !found.blocks { waitsFor[tab] = first }
            throw BrowserError.PersonCheck(maker: found.maker)
        }
        let answer =
            if let step, let input = page as? any PageInput {
                try await PageHand.doByHand(step, elements, values, on: spot, input, watch) { try check(chat, tab) }
            } else { try await run(script, values, on: spot, watch) }
        switch answer {
        case "changed": throw BrowserError.PageChanged
        case "disabled":
            throw BrowserError.NotPossible(reason: say("This cannot be used right now. The page may want something else first."))
        case "no option": throw BrowserError.NotFound(what: "that option")
        default: break
        }
        chats?.didPress(in: tab)
        // What a page does because of it begins a moment later.
        try await Task.sleep(for: .milliseconds(130))
        try await waitUntilLoaded(tab, watch)
        if !watch.isAsking { await settle(page) }
        var outcome = try await outcome(tab, watch, note: watch.isAsking ? "The page waits for the person's answer." : nil)
        if let opened = news.removeValue(forKey: tab), host.tab(opened) != nil {
            if let watch = works[chat]?.watches[opened] { try? await waitUntilLoaded(opened, watch) }
            outcome.opened = try? await tabFacts(opened)
            change(chat) { $0.current = opened }
            chats?.follow(chat, to: opened)
        }
        if !watch.isAsking { outcome = await lookAround(page, outcome, isNew: page.documentURL != before) }
        return outcome
    }

    /// Ends when the script is done, when the page went on to another one, or when the page waits for the person.
    func run(_ script: String, _ values: [String: any Sendable], on page: any PageActions, _ watch: PageWatch) async throws
        -> String?
    {
        try await run(on: page, watch) { try await page.run(script, values) }
    }

    func run(on page: any PageActions, _ watch: PageWatch, _ body: @escaping () async throws -> String?) async throws -> String? {
        try await PageHand.run(on: page, watch, body)
    }

    /// Brings an element into view.
    /// - Returns: Where it is in the window's own measure.
    func reveal(_ element: UInt64, in tab: TabID, _ page: any PageActions & PageEngine, isCalm: Bool) async -> CGRect? {
        guard let spot = try? spot(of: [element], in: tab, page),
            let box = PageReader.box(try? await spot.run(PageScript.reveal, ["id": Int(element), "isCalm": isCalm])),
            let corner = await PageHand.point(box.minX, box.minY, of: spot, isFree: false)
        else { return nil }
        return CGRect(origin: corner, size: box.size).scaled(by: page.zoom)
    }

    // MARK: Undo

    func keepUndo(_ body: @escaping () -> Bool) -> String {
        let token = UUID().uuidString
        undos[token] = body
        undoOrder.append(token)
        if undoOrder.count > 200 { undos[undoOrder.removeFirst()] = nil }
        return token
    }

    func undo(_ token: String) throws {
        guard let body = undos.removeValue(forKey: token), body() else {
            throw BrowserError.NotPossible(reason: say("This can no longer be undone."))
        }
    }
}

extension CGRect {
    func scaled(by factor: Double) -> CGRect {
        CGRect(x: minX * factor, y: minY * factor, width: width * factor, height: height * factor)
    }
}

extension Optional {
    /// `map` for work that waits.
    func async<Result>(_ body: (Wrapped) async throws -> Result) async rethrows -> Result? {
        guard let self else { return nil }
        return try await body(self)
    }
}
