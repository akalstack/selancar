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
    private(set) var unread: Unread?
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
        let unread = Unread(title: state.title, icon: state.faviconURL)
        if self.unread != unread { self.unread = unread }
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
    /// Several tabs chosen at once. The page in view stays.
    var selection = TabSelection()
    /// The ring of the arrow keys. Someone who selects with the pointer does not need it.
    var showsCursor = false
    private(set) var isEarlierOpen = false
    /// The group that opens or folds right now. Its edge covers its tabs, while a closed tab just shrinks.
    /// Not observed: tabs on their way out are not told about changes anymore, so they look here in every frame.
    let folding = FoldingGroup()
    @ObservationIgnored private var folds = 0
    /// A link is held over the list. Letting go opens it in a new tab.
    var isLinkOverList = false
    /// The group whose name is being typed.
    var renamedGroup: TabGroup.ID?
    /// Tabs from one search or page that could be a group.
    private(set) var suggestion: TabSuggester.Suggestion?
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
    /// The same tab is in view, but other pages are beside it.
    @ObservationIgnored var splitChanged: (ActionOrigin) -> Void = { _ in }
    /// AI works in the tab that opens another one. The new one then stays behind.
    @ObservationIgnored var selectionMenu: () -> [NSMenuItem] = { [] }
    @ObservationIgnored var keepsBehind: (TabID) -> Bool = { _ in false }
    @ObservationIgnored var didOpen: (TabID, _ opener: TabID) -> Void = { _, _ in }
    /// A link asked for split view.
    @ObservationIgnored var openBeside: (TabID, _ page: TabID) -> Void = { _, _ in }
    @ObservationIgnored weak var linkCatcher: (any PageLinkCatcher)?
    @ObservationIgnored var suggests = true { didSet { refreshSuggestion() } }
    @ObservationIgnored private var suggester = Preferences.load("suggester", TabSuggester())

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

    /// The list as it is shown.
    var outline: TabOutline { tabs.outline(isEarlierOpen: isEarlierOpen) }

    var active: TabModel? { tabs.activeID.flatMap { models[$0] } }
    /// The page of the tab in view, also while a chat covers it.
    var activePage: PageModel? { active?.page }

    /// Sites opened at least three times in this run.
    var frequentSites: [String] {
        visits.filter { $0.value >= 3 }.sorted { ($1.value, $0.key) < ($0.value, $1.key) }.map(\.key)
    }

    private func didChangeView() {
        if !selection.isEmpty { selection.clear() }
        if let id = tabs.activeID, recentIDs.first != id {
            recentIDs.removeAll { $0 == id || tabs[$0] == nil }
            recentIDs.insert(id, at: 0)
        }
        viewChanged()
    }

    /// Also for a tab without a page: the icon its site had last.
    func icon(of id: TabID) -> NSImage? {
        models[id]?.page?.favicon ?? tabs[id]?.url.flatMap { siteIcons[$0.siteName] }
    }

    // MARK: Opening

    @discardableResult
    func open(
        _ url: URL, activate: Bool = true, opener: TabID? = nil, from origin: ActionOrigin,
        prepare: (TabID, any PageEngine) -> Void = { _, _ in }
    ) -> TabID {
        let page = engine.makePage()
        let id = add(page, url: url, opener: opener, activate: activate, from: origin)
        prepare(id, page)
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
    /// - Parameter prepare: Runs before the page loads.
    func load(_ url: URL, in id: TabID, fresh: Bool = false, prepare: (any PageEngine) -> Void = { _ in }) {
        guard let model = models[id] else { return }
        if fresh { removePage(of: id) }
        if model.page == nil {
            let page = engine.makePage()
            page.delegate = self
            page.linkCatcher = linkCatcher
            model.page = PageModel(engine: page)
        }
        if let engine = model.page?.engine { prepare(engine) }
        model.page?.engine.load(url)
    }

    /// Some page that is open.
    var anyPage: (any PageEngine)? { (activePage ?? models.values.lazy.compactMap(\.page).first)?.engine }

    /// A pinned site that loads when it is first looked at.
    func addSleeping(_ url: URL, title: String, asApp: Bool = true) {
        guard !tabs.tabs.contains(where: { $0.url == url }) else { return }
        change(.neighbors, from: .pointer, glides: false) {
            let id = tabs.open(url: url, title: title, activate: false)
            if asApp { tabs.setHome(url, id) }
            models[id] = TabModel(id: id, place: .page)
        }
    }

    /// The tabs an action on this one is about, in the order of the list.
    func targets(for id: TabID) -> [TabID] { inOrder(selection.targets(for: id, in: outline)) }
    func inOrder(_ ids: some Collection<TabID>) -> [TabID] { tabs.tabs.map(\.id).filter(ids.contains) }

    /// What comes into view has an address and no page yet. That is every page of a split view.
    func wakeActive() {
        guard let id = tabs.activeID else { return }
        for id in tabs.split(of: id)?.panes ?? [id] {
            guard let model = models[id], model.page == nil, model.place.view == .page, let url = tabs[id]?.url else { continue }
            load(url, in: id)
        }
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
        _ page: any PageEngine, url: URL?, opener: TabID?, source: TabOrigin? = nil, activate: Bool, from origin: ActionOrigin
    ) -> TabID {
        page.delegate = self
        page.linkCatcher = linkCatcher
        let model = PageModel(engine: page)
        let id = change(.neighbors, from: origin, glides: activate) {
            let id = tabs.open(url: url, title: model.title, opener: opener, origin: source, activate: activate)
            models[id] = TabModel(id: id, place: .page, page: model)
            return id
        }
        if activate { didChangeView() }
        refreshSuggestion()
        return id
    }

    // MARK: Closing

    func close(_ id: TabID, from origin: ActionOrigin) { close([id], from: origin) }

    /// There is always a tab: closing the last one leaves an empty one. An App only lets go of its page and stays.
    func close(_ ids: [TabID], from origin: ActionOrigin) {
        let ids = ids.filter { models[$0] != nil }
        let apps = ids.filter { tabs[$0]?.isApp == true }, gone = ids.filter { tabs[$0]?.isApp != true }
        guard !ids.isEmpty else { return }
        let before = tabs.activeID
        // A new tab that was never used does not come back.
        let used = gone.filter { models[$0]?.page != nil || tabs[$0]?.url != nil }
        let pages = ids.compactMap { models[$0]?.page }
        change(.neighbors, from: origin, glides: before.map(ids.contains) ?? false) {
            for id in apps {
                tabs.leave(id)
                models[id]?.page = nil
                if let tab = tabs[id] { tabs.update(id, url: tab.home, title: tab.title) }
            }
            tabs.close(gone.filter { !used.contains($0) }, remembers: false)
            tabs.close(used)
            for id in gone { models[id] = nil }
            if tabs.tabs.isEmpty || tabs.activeID.map(apps.contains) ?? false {
                let next = tabs.open(url: nil)
                models[next] = TabModel(id: next, place: .newTab)
            }
        }
        pages.forEach(end)
        gone.forEach(didClose)
        selection.keep(Set(tabs.tabs.map(\.id)), in: outline)
        if tabs.activeID != before { didChangeView() }
        refreshSuggestion()
    }

    /// Brings back what was closed last, also when that were several.
    func reopen(from origin: ActionOrigin) {
        guard tabs.canReopen else { return }
        let before = tabs.activeID
        let ids = change(.neighbors, from: origin, glides: true) {
            let ids = tabs.reopen()
            for id in ids { models[id] = TabModel(id: id, place: .page) }
            return ids
        }
        // The others load when they are looked at.
        if tabs.activeID != before || ids.contains(where: { $0 == tabs.activeID }) { didChangeView() }
    }

    /// Undoes one closing, also when more was closed since. The tab in view stays.
    func reopen(_ ids: Set<TabID>) -> Bool {
        let back = change(.neighbors, from: .pointer, glides: false) {
            let back = tabs.reopen(ids)
            for id in back { models[id] = TabModel(id: id, place: .page) }
            return back
        }
        return !back.isEmpty
    }

    // MARK: Selecting and moving

    /// From the keyboard the switch is instant.
    func select(_ id: TabID, from origin: ActionOrigin) {
        guard id != tabs.activeID else { return }
        select(from: origin) { $0.select(id) }
    }

    /// A page of the split view in view. The list shows it at once, and nothing moves.
    func activatePane(_ id: TabID) { if id != tabs.activeID { select(id, from: .keyboard) } }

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

    /// Every other change of the list: order, groups and split view. Neighbours make room, then settle.
    func arrange(
        _ token: MotionToken = .neighbors, from origin: ActionOrigin = .pointer, _ body: (inout TabList) -> Void
    ) {
        change(token, from: origin, glides: false) { body(&tabs) }
        refreshSuggestion()
    }

    func setPinned(_ isPinned: Bool, _ ids: [TabID], from origin: ActionOrigin) {
        arrange(from: origin) { $0.setPinned(isPinned, ids) }
    }

    /// Without animation: the pages move with Core Animation, and the list looks the same.
    func setLayout(_ layout: SplitLayout) { tabs.setLayout(layout) }

    func animate(_ token: MotionToken, _ body: () -> Void) { withAnimation(motion.morph(token), body) }

    // MARK: Suggestions

    private func refreshSuggestion() {
        let next = suggests ? suggester.suggestion(for: tabs) : nil
        guard next != suggestion else { return }
        withAnimation(motion.morph(.entry)) { suggestion = next }
    }

    func answerSuggestion(_ accepts: Bool) {
        guard let suggestion else { return }
        if accepts {
            suggester.accept(suggestion)
            arrange { $0.group(suggestion.tabs, name: suggestion.name) }
        } else {
            suggester.refuse(suggestion)
        }
        Preferences.save(suggester, "suggester")
        refreshSuggestion()
    }

    // MARK: Earlier

    /// Call it together with the change.
    func markFolding(_ id: TabGroup.ID) {
        folding.id = id
        folds += 1
        let fold = folds
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [weak self] in
            if let self, folds == fold { folding.id = nil }
        }
    }

    func toggleEarlier(from origin: ActionOrigin) {
        withAnimation(motion.move(.neighbors, from: origin)) { isEarlierOpen.toggle() }
    }

    /// Moves unused tabs to Earlier, after asking their pages whether they are busy.
    func sweep(days: Int, now: Date = .now) async {
        let age: TimeInterval? = days > 0 ? Double(days) * 86_400 : nil
        var busy: Set<TabID> = []
        if let age {
            for id in tabs.old(olderThan: age, now: now) {
                if let page = models[id]?.page, await page.engine.activity().isBusy { busy.insert(id) }
            }
        }
        var next = tabs
        next.sweep(olderThan: age, now: now, keeping: busy)
        if next != tabs { arrange { $0.sweep(olderThan: age, now: now, keeping: busy) } }
    }

    private func change<Result>(
        _ token: MotionToken, from origin: ActionOrigin, glides: Bool, _ body: () -> Result
    ) -> Result {
        highlightGlides = glides && origin == .pointer
        let id = tabs.activeID, split = tabs.split(of: id)
        let result = withAnimation(motion.move(token, from: origin), body)
        if tabs.activeID == id, tabs.split(of: id)?.panes != split?.panes { splitChanged(origin) }
        return result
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

    func page(_ page: any PageEngine, didOpen newPage: any PageEngine, placement: LinkPlacement) {
        let opener = id(of: page)
        let source = opener.map { TabOrigin(tab: $0, url: page.state.url, title: page.state.title) }
        let isBehind = opener.map(keepsBehind) ?? false
        let id = add(
            newPage, url: newPage.state.url, opener: opener, source: source, activate: placement == .foreground && !isBehind,
            from: .pointer)
        if let opener { didOpen(id, opener) }
        if placement == .beside, !isBehind, let opener { openBeside(id, opener) }
    }

    func menuForSelection(in page: any PageEngine) -> [NSMenuItem] {
        id(of: page) == tabs.activeID ? selectionMenu() : []
    }

    func pageDidClose(_ page: any PageEngine) {
        if let id = id(of: page) { close(id, from: .pointer) }
    }
}
