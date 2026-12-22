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

/// Open tabs and their pages. State changes at once; the animation only shows it.
@Observable
final class BrowserStore {
    private(set) var tabs = TabList()
    private(set) var pages: [TabID: PageModel] = [:]
    /// True when the last change was a click on another tab: the highlight travels on its own.
    /// False when the highlight belongs to a tab that moves: it stays with the tab.
    private(set) var highlightGlides = false

    /// The tab under the pointer. SwiftUI has no middle click, so the window asks for this.
    @ObservationIgnored private(set) var hoveredID: TabID?

    @ObservationIgnored private let engine: any BrowserEngine
    @ObservationIgnored private let motion: MotionSettings

    init(engine: any BrowserEngine, motion: MotionSettings) {
        self.engine = engine
        self.motion = motion
    }

    var activePage: PageModel? { tabs.activeID.flatMap { pages[$0] } }

    // MARK: Tabs

    @discardableResult
    func open(_ url: URL, activate: Bool = true, from origin: ActionOrigin) -> TabID {
        let page = engine.makePage()
        let id = add(page, url: url, opener: nil, activate: activate, from: origin)
        page.load(url)
        return id
    }

    private func add(
        _ page: any PageEngine, url: URL?, opener: TabID?, activate: Bool, from origin: ActionOrigin
    ) -> TabID {
        page.delegate = self
        let model = PageModel(engine: page)
        return change(.neighbors, from: origin, glides: activate) {
            let id = tabs.open(url: url, title: model.title, opener: opener, activate: activate)
            pages[id] = model
            return id
        }
    }

    func close(_ id: TabID, from origin: ActionOrigin) {
        guard let page = pages[id] else { return }
        change(.neighbors, from: origin, glides: id == tabs.activeID) {
            tabs.close(id)
            pages[id] = nil
        }
        page.engine.delegate = nil
        page.engine.close()
    }

    func reopen(from origin: ActionOrigin) {
        guard tabs.canReopen else { return }
        let page = engine.makePage()
        page.delegate = self
        let id = change(.neighbors, from: origin, glides: true) {
            let id = tabs.reopen()
            if let id { pages[id] = PageModel(engine: page) }
            return id
        }
        if let id, let url = tabs[id]?.url { page.load(url) }
    }

    /// From the keyboard the switch is instant.
    func select(_ id: TabID, from origin: ActionOrigin) {
        guard id != tabs.activeID else { return }
        select(from: origin) { $0.select(id) }
    }

    func select(shortcut number: Int) { select(from: .keyboard) { $0.select(shortcut: number) } }
    func selectNeighbor(offset: Int) { select(from: .keyboard) { $0.selectNeighbor(offset: offset) } }

    private func select(from origin: ActionOrigin, _ body: (inout TabList) -> Void) {
        if origin == .keyboard {
            highlightGlides = false
            body(&tabs)
        } else {
            change(.highlightLead, from: origin, glides: true) { body(&tabs) }
        }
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

    private func id(of page: any PageEngine) -> TabID? { pages.first { $0.value.engine === page }?.key }
}

extension BrowserStore: PageEngineDelegate {
    func pageDidChange(_ page: any PageEngine) {
        guard let id = id(of: page), let model = pages[id] else { return }
        model.refresh()
        if tabs[id]?.url != model.url || tabs[id]?.title != model.title {
            tabs.update(id, url: model.url, title: model.title)
        }
    }

    func page(_ page: any PageEngine, didOpen newPage: any PageEngine, inBackground: Bool) {
        _ = add(newPage, url: newPage.state.url, opener: id(of: page), activate: !inBackground, from: .pointer)
    }

    func pageDidClose(_ page: any PageEngine) {
        if let id = id(of: page) { close(id, from: .pointer) }
    }
}
