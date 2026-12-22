import AppKit
import SelancarCore
import SelancarEngine
import SwiftUI

/// What the interface shows about one page. Separate values, so progress redraws only the ring.
@Observable
final class PageModel {
    @ObservationIgnored let engine: any PageEngine
    private(set) var url: URL?
    private(set) var title = ""
    private(set) var isLoading = false
    private(set) var progress = 0.0
    private(set) var canGoBack = false
    private(set) var canGoForward = false
    private(set) var favicon: NSImage?
    private(set) var failure: PageState.Failure?

    init(engine: any PageEngine) {
        self.engine = engine
        refresh()
    }

    func refresh() {
        let state = engine.state
        if url != state.url { url = state.url }
        if title != state.title { title = state.title }
        if isLoading != state.isLoading { isLoading = state.isLoading }
        if progress != state.progress { progress = state.progress }
        if canGoBack != state.canGoBack { canGoBack = state.canGoBack }
        if canGoForward != state.canGoForward { canGoForward = state.canGoForward }
        if favicon !== state.favicon { favicon = state.favicon }
        if failure != state.failure { failure = state.failure }
    }

    var displayTitle: String { title.isEmpty ? (url?.siteName ?? "Untitled") : title }
}

/// One tab: what it shows, its page if it has one, and what is typed in its input.
@Observable
final class TabModel {
    let id: TabID
    var place: TabPlace { didSet { if place.view == .page { isPageWaiting = false } } }
    var page: PageModel? { didSet { if page == nil { isPageWaiting = false } } }
    /// AI opened the page while the person was busy in the chat, so it stayed behind it.
    var isPageWaiting = false
    var isPanelOpen = false
    let input = InputModel()

    init(id: TabID, place: TabPlace, page: PageModel? = nil) {
        self.id = id
        self.place = place
        self.page = page
    }
}

/// Open tabs and their pages. State changes at once; the animation only shows it.
@Observable
final class BrowserStore {
    private(set) var tabs = TabList()
    private(set) var models: [TabID: TabModel] = [:]
    /// The icons of sites opened in this run. The steps of a chat show them. Nothing is fetched for that.
    private(set) var siteIcons: [String: NSImage] = [:]
    /// True when the last change was a click on another tab: the highlight travels on its own.
    /// False when the highlight belongs to a tab that moves: it stays with the tab.
    private(set) var highlightGlides = false

    /// The tabs that were in view, newest first.
    @ObservationIgnored private(set) var recentIDs: [TabID] = []

    /// The tab under the pointer. SwiftUI has no middle click, so the window asks for this.
    @ObservationIgnored private(set) var hoveredID: TabID?
    /// Another tab came into view, or the one in view has a different page.
    @ObservationIgnored var viewChanged: () -> Void = {}
    @ObservationIgnored var didClose: (TabID) -> Void = { _ in }

    @ObservationIgnored private let engine: any BrowserEngine
    @ObservationIgnored private let motion: MotionSettings
    @ObservationIgnored private var visits: [String: Int] = [:]
    /// Pages opened in this run, newest first. Nothing is written to the disk yet.
    @ObservationIgnored private(set) var recentPages: [RecentPage] = []
    /// Pages with news that the interface has not taken over yet.
    @ObservationIgnored private var changed: Set<TabID> = []

    init(engine: any BrowserEngine, motion: MotionSettings) {
        self.engine = engine
        self.motion = motion
    }

    var active: TabModel? { tabs.activeID.flatMap { models[$0] } }
    /// The page of the tab in view, also while a chat covers it.
    var activePage: PageModel? { active?.page }

    /// Sites opened at least three times in this run.
    var frequentSites: [String] {
        visits.filter { $0.value >= 3 }.sorted { ($1.value, $0.key) < ($0.value, $1.key) }.map(\.key)
    }

    private func didChangeView() {
        if let id = tabs.activeID, recentIDs.first != id {
            recentIDs.removeAll { $0 == id || tabs[$0] == nil }
            recentIDs.insert(id, at: 0)
        }
        viewChanged()
    }

    // MARK: Opening

    @discardableResult
    func open(
        _ url: URL, activate: Bool = true, opener: TabID? = nil, from origin: ActionOrigin
    ) -> TabID {
        let page = engine.makePage()
        let id = add(page, url: url, opener: opener, activate: activate, from: origin)
        page.load(url)
        return id
    }

    /// Cmd+T. No page is made until there is something to show.
    @discardableResult
    func openNewTab(from origin: ActionOrigin) -> TabID {
        let opener = tabs.activeID
        let id = change(.neighbors, from: origin, glides: true) {
            let id = tabs.open(url: nil)
            models[id] = TabModel(id: id, place: .newTab)
            return id
        }
        lastBeforeNewTab = opener
        didChangeView()
        return id
    }
    @ObservationIgnored private var lastBeforeNewTab: TabID?

    /// Escape in an empty new tab: as if it had never been opened.
    func cancelNewTab(_ id: TabID) {
        let previous = lastBeforeNewTab.flatMap { tabs[$0] == nil ? nil : $0 }
        close(id, from: .keyboard)
        if let previous { select(previous, from: .keyboard) }
    }

    /// Gives a tab a page. A tab that begins again gets a new one, without the old page's history.
    func load(_ url: URL, in id: TabID, fresh: Bool = false) {
        guard let model = models[id] else { return }
        if fresh { removePage(of: id) }
        if model.page == nil {
            let page = engine.makePage()
            page.delegate = self
            model.page = PageModel(engine: page)
        }
        model.page?.engine.load(url)
    }

    /// A pinned tab that loads when it is first looked at.
    func addSleeping(_ url: URL, title: String) {
        guard !tabs.tabs.contains(where: { $0.url == url }) else { return }
        change(.neighbors, from: .pointer, glides: false) {
            let id = tabs.open(url: url, title: title, activate: false)
            tabs.setPinned(true, id)
            models[id] = TabModel(id: id, place: .page)
        }
    }

    /// The tab in view has an address and no page yet.
    func wakeActive() {
        guard let model = active, model.page == nil, model.place.view == .page, let url = tabs[model.id]?.url else { return }
        load(url, in: model.id)
    }

    func removePage(of id: TabID) {
        guard let model = models[id], let page = model.page else { return }
        model.page = nil
        end(page)
        tabs.update(id, url: nil, title: "")
    }

    private func end(_ page: PageModel) {
        page.engine.delegate = nil
        page.engine.close()
    }

    private func add(
        _ page: any PageEngine, url: URL?, opener: TabID?, activate: Bool, from origin: ActionOrigin
    ) -> TabID {
        page.delegate = self
        let model = PageModel(engine: page)
        let id = change(.neighbors, from: origin, glides: activate) {
            let id = tabs.open(url: url, title: model.title, opener: opener, activate: activate)
            models[id] = TabModel(id: id, place: .page, page: model)
            return id
        }
        if activate { didChangeView() }
        return id
    }

    // MARK: Closing

    /// There is always a tab: closing the last one leaves an empty one.
    func close(_ id: TabID, from origin: ActionOrigin) {
        guard let model = models[id] else { return }
        let wasInView = id == tabs.activeID
        change(.neighbors, from: origin, glides: wasInView) {
            tabs.close(id, remembers: model.page != nil)
            models[id] = nil
            if tabs.tabs.isEmpty {
                let next = tabs.open(url: nil)
                models[next] = TabModel(id: next, place: .newTab)
            }
        }
        if let page = model.page { end(page) }
        didClose(id)
        if wasInView { didChangeView() }
    }

    func reopen(from origin: ActionOrigin) {
        guard tabs.canReopen else { return }
        let id = change(.neighbors, from: origin, glides: true) {
            let id = tabs.reopen()
            if let id { models[id] = TabModel(id: id, place: .page) }
            return id
        }
        if let id, let url = tabs[id]?.url { load(url, in: id) }
        didChangeView()
    }

    // MARK: Selecting and moving

    /// From the keyboard the switch is instant.
    func select(_ id: TabID, from origin: ActionOrigin) {
        guard id != tabs.activeID else { return }
        select(from: origin) { $0.select(id) }
    }

    func select(shortcut number: Int) { select(from: .keyboard) { $0.select(shortcut: number) } }
    func selectNeighbor(offset: Int) { select(from: .keyboard) { $0.selectNeighbor(offset: offset) } }

    private func select(from origin: ActionOrigin, _ body: (inout TabList) -> Void) {
        let before = tabs.activeID
        if origin == .keyboard {
            highlightGlides = false
            body(&tabs)
        } else {
            change(.highlightLead, from: origin, glides: true) { body(&tabs) }
        }
        if tabs.activeID != before { didChangeView() }
    }

    func hover(_ id: TabID, _ isInside: Bool) {
        if isInside { hoveredID = id } else if hoveredID == id { hoveredID = nil }
    }

    func move(_ id: TabID, to slot: TabSlot) {
        guard tabs.slot(of: id) != slot else { return }
        change(.neighbors, from: .pointer, glides: false) { tabs.move(id, to: slot) }
    }

    func setPinned(_ isPinned: Bool, _ id: TabID, from origin: ActionOrigin) {
        change(.neighbors, from: origin, glides: false) { tabs.setPinned(isPinned, id) }
    }

    private func change<Result>(
        _ token: MotionToken, from origin: ActionOrigin, glides: Bool, _ body: () -> Result
    ) -> Result {
        highlightGlides = glides && origin == .pointer
        return withAnimation(motion.move(token, from: origin), body)
    }

    private func id(of page: any PageEngine) -> TabID? { models.first { $0.value.page?.engine === page }?.key }

    // MARK: News from pages

    private func remember(_ page: PageModel, isNew: Bool) {
        guard let url = page.url, url.host() != nil, page.failure == nil else { return }
        let known = recentPages.firstIndex { $0.url == url }
        if !isNew, let known { return recentPages[known].title = page.title }
        let visits = known.map { recentPages.remove(at: $0).visits } ?? 0
        recentPages.insert(RecentPage(url: url, title: page.title, visits: visits + 1), at: 0)
        if recentPages.count > 200 { recentPages.removeLast() }
    }

    /// Loading reports many small steps. They reach the interface at most once per frame.
    private func takeOverChanges() {
        let changed = changed
        self.changed = []
        for id in changed {
            guard let model = models[id], let page = model.page else { continue }
            let hadFailed = page.failure != nil
            page.refresh()
            if let icon = page.favicon, let site = page.url?.siteName, siteIcons[site] !== icon { siteIcons[site] = icon }
            if tabs[id]?.url != page.url || tabs[id]?.title != page.title {
                if let site = page.url?.siteName, site != tabs[id]?.url?.siteName, page.url?.host() != nil {
                    visits[site, default: 0] += 1
                }
                remember(page, isNew: tabs[id]?.url != page.url)
                tabs.update(id, url: page.url, title: page.title)
            }
            if hadFailed != (page.failure != nil), id == tabs.activeID { didChangeView() }
        }
    }
}

extension BrowserStore: PageEngineDelegate {
    func pageDidChange(_ page: any PageEngine) {
        guard let id = id(of: page) else { return }
        if changed.isEmpty {
            Task {
                try? await Task.sleep(for: .milliseconds(8), tolerance: .zero)
                takeOverChanges()
            }
        }
        changed.insert(id)
    }

    func page(_ page: any PageEngine, didOpen newPage: any PageEngine, inBackground: Bool) {
        _ = add(newPage, url: newPage.state.url, opener: id(of: page), activate: !inBackground, from: .pointer)
    }

    func pageDidClose(_ page: any PageEngine) {
        if let id = id(of: page) { close(id, from: .pointer) }
    }
}
