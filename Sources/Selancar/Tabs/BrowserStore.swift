import AppKit
import SelancarCore
import SelancarEngine
import SwiftUI

/// What the interface shows about one page. Separate values, so progress redraws only the ring.
@Observable
final class PageModel {
    @ObservationIgnored let engine: any PageEngine
    /// Where the tab was in the other engine, before and after this page. It cannot go back there itself.
    fileprivate(set) var before: [Leaf] = []
    fileprivate(set) var after: [Leaf] = []
    /// The site protected playback was turned on for. Nil in our own engine.
    @ObservationIgnored var player: String?
    /// How closely it was looked whether it waits for protected playback.
    enum PlaybackLook { case asked, pressed }
    @ObservationIgnored var playbackLook: PlaybackLook?
    /// It wants to play something that needs protected playback.
    private(set) var wantsProtection = false
    private(set) var needsProtection = false
    private(set) var isPlaying = false
    /// The same for the mark on the tab, without the short silences between two words.
    private(set) var hasSound = false
    @ObservationIgnored private var silence: Task<Void, Never>?
    private(set) var url: URL?
    private(set) var title = ""
    /// The title, as long as it belongs to the site in `url`. Empty on the way to another page, so the title of one site
    /// never stands beside the address of the next.
    private(set) var heading = ""
    /// The address of the document that is there. Nil until the first one came.
    private(set) var document: URL?
    /// What the page says is behind everything on it, as a number that only shows when it changes.
    private(set) var groundHex: UInt32 = 0
    /// The color at its upper edge, and the document it was found on. No color when there is no clear one.
    struct Edge: Equatable {
        let document: URL?
        let color: Shade?
    }
    @ObservationIgnored var edge: Edge?
    /// The title of the page before. A page that has not said its own yet still has it.
    @ObservationIgnored private var lateTitle: String?
    private(set) var isLoading = false
    private(set) var progress = 0.0
    private(set) var canGoBack = false
    private(set) var canGoForward = false
    private(set) var favicon: NSImage?
    private(set) var unread: Unread?
    private(set) var failure: PageState.Failure?
    /// The failure the person wants to get past. It stays in view until the page has something to show, or fails again.
    fileprivate(set) var retried: PageState.Failure?
    /// What lies over the page instead of it.
    var trouble: PageState.Failure? { failure ?? retried }
    /// It is on its way since.
    @ObservationIgnored fileprivate var isTrying = false
    /// Unloaded by an engine that keeps the page.
    private(set) var isAsleep = false
    /// What it takes from the person right now.
    private(set) var use: PageUse?
    /// It does not answer.
    private(set) var isHanging = false
    /// What it wanted to open on top of a click.
    private(set) var held: [StoppedPage] = []
    /// An extension that controls it, or wants to again.
    private(set) var driver: PageDriver?
    /// Names for the field the person is in.
    var suggestions: PasswordSuggestions?
    /// Whether to save what they just signed in with.
    var passwordQuestion: PasswordQuestion?
    /// Whether to save an address or a card they just sent.
    var formQuestion: FormQuestion?
    /// The person chooses a part of it for a picture.
    var choosesPicture = false
    struct Sheet: Equatable, Identifiable {
        let id: UInt64
        let shown: PageSheet
    }
    /// Signing in with a passkey, or the choice of a device.
    var sheet: Sheet?
    /// What stands behind the suggestions, when they come from Apple Passwords.
    @ObservationIgnored var appleOffer: AppleOffer?

    /// The page this one shows the article of. It waits, as it was, until the reader is left.
    @ObservationIgnored let origin: PageModel?
    /// Whether the page is an article. Nil while nobody has looked.
    var isArticle: Bool?
    /// The address the person closed the reader on. It does not open there again by itself.
    @ObservationIgnored var closedReaderOn: URL?
    /// The address where somebody looked for an article.
    @ObservationIgnored var lookedAt: URL?
    @ObservationIgnored var isOpeningReader = false
    /// The language of its words. Nil while nobody has looked, or when it is not clear.
    var language: String?
    var translation: PageTranslation?
    /// The address where somebody looked for the language.
    @ObservationIgnored var languageAt: URL?
    /// The person translated a page of this site, so the next one is translated too.
    @ObservationIgnored var goesOn: (host: String, source: String)?
    /// The address the person wants to see as it is.
    @ObservationIgnored var keptOriginal: URL?
    /// Starts macros here by itself. Nil on nearly every page.
    @ObservationIgnored var macros: MacroWatcher?
    /// The page itself, for whatever is about where the tab is: its history, its state, its memory.
    var itself: PageModel { origin ?? self }

    init(engine: any PageEngine, origin: PageModel? = nil) {
        self.engine = engine
        self.origin = origin
        refresh()
    }

    func refresh() {
        // The reader is no other place. It has the name, the icon and the address of its page.
        if let origin {
            (url, title, heading, favicon) = (origin.url, origin.title, origin.heading, origin.favicon)
            (canGoBack, progress) = (true, 1)
            return
        }
        let state = engine.state
        if url != state.url { url = state.url }
        let heading = heading(of: state)
        if self.heading != heading { self.heading = heading }
        if title != state.title { title = state.title }
        if isLoading != state.isLoading { isLoading = state.isLoading }
        if progress != state.progress { progress = state.progress }
        let canGoBack = state.canGoBack || !before.isEmpty, canGoForward = state.canGoForward || !after.isEmpty
        if self.canGoBack != canGoBack { self.canGoBack = canGoBack }
        if self.canGoForward != canGoForward { self.canGoForward = canGoForward }
        if wantsProtection != state.wantsProtection { wantsProtection = state.wantsProtection }
        if needsProtection != state.needsProtection { needsProtection = state.needsProtection }
        if isPlaying != state.isPlaying { isPlaying = state.isPlaying }
        hear(state.isPlaying || (engine as? any PageMediaSource)?.media?.isPlaying == true)
        if favicon !== state.favicon { favicon = state.favicon }
        let unread = Unread(title: state.title, icon: state.faviconURL)
        if self.unread != unread { self.unread = unread }
        if failure != state.failure { failure = state.failure }
        if retried != nil {
            if state.failure == nil, state.isLoading { isTrying = true }
            if isTrying, state.failure != nil || !state.isLoading || state.progress > 0.2 { (retried, isTrying) = (nil, false) }
        }
        if isAsleep != state.isAsleep { isAsleep = state.isAsleep }
        let use = PageUse(state)
        if self.use != use { self.use = use }
        if isHanging != state.isHanging { isHanging = state.isHanging }
        if held != state.held { held = state.held }
        if driver != state.driver { driver = state.driver }
        let ground = engine.ground.map { ThemeColor($0).shade(.selancar, Side(isDark: false)).hex } ?? 0
        if groundHex != ground { groundHex = ground }
    }

    /// A link to another part of the same page keeps its title.
    private static func document(_ url: URL) -> Substring { url.absoluteString.prefix { $0 != "#" } }

    private func heading(of state: PageState) -> String {
        // The document that is there. An address that is still asked for has none yet.
        let there = (engine as? any PageActions)?.documentURL ?? (state.isLoading ? nil : state.url)
        if there.map(Self.document) != document.map(Self.document), state.isLoading, state.title == title { lateTitle = title }
        if document != there { document = there }
        if lateTitle != state.title || !state.isLoading { lateTitle = nil }
        guard lateTitle == nil, state.failure == nil, let there, there.siteName == state.url?.siteName else { return "" }
        return state.title
    }

    /// For pictures of a page that failed, without waiting for one to do so.
    func pretend(_ failure: PageState.Failure) { self.failure = failure }

    private func hear(_ isHeard: Bool) {
        if isHeard {
            silence?.cancel()
            silence = nil
            if !hasSound { hasSound = true }
        } else if hasSound, silence == nil {
            silence = Task { [weak self] in
                try? await Task.sleep(for: .seconds(1.5))
                guard !Task.isCancelled else { return }
                self?.silence = nil
                self?.hasSound = false
            }
        }
    }

    /// One place a tab was at, with the history before it.
    struct Leaf {
        let url: URL
        let state: Data?
        let isProtected: Bool
        let player: String?
    }

    fileprivate var leaf: Leaf? {
        // An address that never arrived is no place to go back to.
        let arrived = (engine as? any PageActions).map(\.documentURL) ?? engine.state.url
        return arrived.map {
            Leaf(url: $0, state: engine.savedState(), isProtected: engine.playsProtected, player: player)
        }
    }

    var displayTitle: String { title.isEmpty ? (url?.siteName ?? say("Untitled")) : title }
}

/// A page that sees or hears the person. The one that matters most, because there is room for one mark.
enum PageUse {
    case screen, camera, microphone

    init?(_ state: PageState) {
        guard state.sharesScreen || state.usesCamera || state.usesMicrophone else { return nil }
        self = state.sharesScreen ? .screen : state.usesCamera ? .camera : .microphone
    }

    var symbol: String {
        switch self {
        case .screen: "rectangle.inset.filled.and.person.filled"
        case .camera: "video.fill"
        case .microphone: "mic.fill"
        }
    }

    var label: String {
        switch self {
        case .screen: say("Sees your screen")
        case .camera: say("Uses your camera")
        case .microphone: say("Uses your microphone")
        }
    }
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
    /// Selancar's own panel is in front of the one an extension has for this tab.
    var isExtensionBehind = false
    /// What the person chose. Without it only the tabs AI opened are silent.
    fileprivate(set) var isMutedByHand: Bool?
    let input: InputModel
    /// The page gave its memory back. How much that was, when the engine knows.
    fileprivate(set) var saved: Int?
    /// Which engine opens this is being found out.
    @ObservationIgnored fileprivate var goingTo: URL?
    /// Protected playback opened this site for the first time, and nobody was told yet.
    @ObservationIgnored var playbackNote: String?
    /// A picture of the page is waiting for it to come back.
    @ObservationIgnored var hasPicture = false
    /// Its place is in the list, but its page is not in memory.
    var isAsleep: Bool { page?.isAsleep ?? true && place.view == .page }

    init(id: TabID, place: TabPlace, page: PageModel? = nil, input: InputModel = InputModel()) {
        self.id = id
        self.input = input
        self.place = place
        self.page = page
    }
}

/// Open tabs and their pages. State changes at once; the animation only shows it.
@Observable
final class BrowserStore {
    /// The whole list. A view that only needs to know what is in view asks for `activeID` or `panes` instead: the list
    /// also changes with every title, every move and every new order.
    private(set) var tabs: TabList {
        get {
            access(keyPath: \.tabs)
            return list
        }
        _modify {
            access(keyPath: \.tabs)
            _$observationRegistrar.willSet(self, keyPath: \.tabs)
            defer {
                _$observationRegistrar.didSet(self, keyPath: \.tabs)
                listChanged()
            }
            yield &list
        }
    }
    @ObservationIgnored private var list = TabList()
    /// The tab in view.
    private(set) var activeID: TabID?
    /// The pages side by side in view, the active one among them. Empty when there is only one.
    private(set) var panes: [TabID] = []
    /// Those that are not folded.
    private(set) var openPanes: [TabID] = []
    private(set) var peek: Peek?
    /// All pages the person sees now, the one they look at first.
    var idsInView: [TabID] {
        // A folded page is a strip.
        let below = panes.isEmpty ? [activeID].compactMap { $0 } : openPanes
        return peek.map { isInView($0.id) ? [$0.id] : [] }.map { $0 + below } ?? below
    }

    /// The profile or the private window these tabs belong to.
    let space: Space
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

    /// The tabs that were in view, newest first.
    @ObservationIgnored private(set) var recentIDs: [TabID] = []

    /// The tab under the pointer. SwiftUI has no middle click, so the window asks for this.
    @ObservationIgnored private(set) var hoveredID: TabID?
    /// Another tab came into view, or the one in view has a different page.
    @ObservationIgnored var viewChanged: () -> Void = {}
    /// A page stopped answering, or answers again.
    @ObservationIgnored var didHang: () -> Void = {}
    /// A page wanted to open another one that the person did not click.
    @ObservationIgnored var didHold: (TabID) -> Void = { _ in }
    /// Something about protected playback can be said or offered now.
    @ObservationIgnored var playbackChanged: () -> Void = {}
    @ObservationIgnored var didClose: (TabID) -> Void = { _ in }
    /// This window has no list for the pages its page opens. Another one takes them.
    @ObservationIgnored var sendsOut: ((TabID, LinkPlacement) -> Void)?
    /// It came from somewhere else and is lit for a moment, so that it can be found in the list.
    private(set) var litID: TabID?
    func light(_ id: TabID) {
        guard tabs[id] != nil else { return }
        litID = id
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(0.7))
            guard let self, litID == id else { return }
            withAnimation(.easeOut(duration: 0.4)) { self.litID = nil }
        }
    }
    /// Whether this window can show one, and that another one is there or none.
    @ObservationIgnored var mayPeek: () -> Bool = { false }
    @ObservationIgnored var peekChanged: (ActionOrigin) -> Void = { _ in }
    /// The person closed it. The page is there until the interface calls back.
    @ObservationIgnored var peekEnded: (ActionOrigin, @escaping () -> Void) -> Void = { $1() }
    /// It went to another window, and is not closed.
    @ObservationIgnored var didGiveAway: (TabID) -> Void = { _ in }
    /// Settings, the Gallery or a Replay, which are no websites and need the window they are in.
    @ObservationIgnored var makeOwnPage: (URL) -> (any PageEngine)? = { _ in nil }
    /// One of them came along from another window.
    @ObservationIgnored var tookOwnPage: (OwnTab) -> Void = { _ in }
    /// The tab of the person that shows Settings, also when the Gallery is open in it.
    var settingsTab: TabID? { tabs.tabs.first { $0.url?.isSettings == true || $0.url?.isGallery == true }?.id }
    /// Chromium's page for the rare settings. There is only one in a window.
    var engineSettingsTab: TabID? { tabs.tabs.first { $0.url?.isEngineSettings == true && $0.task == nil }?.id }
    /// Anything that the next start should know.
    @ObservationIgnored var didChange: () -> Void = {}
    /// A site wants something. The window asks the person.
    @ObservationIgnored var askPermission: (TabID, [SitePermission], String) async -> Bool? = { _, _, _ in nil }
    /// Something about signing in on a page.
    @ObservationIgnored var passwordEvent: (PageModel, PasswordEvent) -> Void = { _, _ in }
    /// AI works in this tab, or something else needs its page.
    @ObservationIgnored var needsPage: (TabID) -> Bool = { _ in false }
    /// Something about a page changed: where it is, or whether it is loading.
    @ObservationIgnored var pageMoved: (TabID, PageModel) -> Void = { _, _ in }
    /// The same tab is in view, but other pages are beside it.
    @ObservationIgnored var splitChanged: (ActionOrigin) -> Void = { _ in }
    /// AI works in the tab that opens another one. The new one then stays behind.
    @ObservationIgnored var selectionMenu: () -> [NSMenuItem] = { [] }
    @ObservationIgnored var pageMenu: () -> [NSMenuItem] = { [] }
    /// A page has another address or title. The last one says whether it is another page.
    @ObservationIgnored var arrived: (TabID, PageModel, Bool) -> Void = { _, _, _ in }
    /// A page is there, for a Quick Link that waits for it.
    @ObservationIgnored var finished: (TabID, PageModel) -> Void = { _, _ in }
    /// Something plays in this tab, stopped, or is something else now.
    @ObservationIgnored var askToShare: (TabID, ShareQuestion) -> Void = { $1.answer(.no) }
    @ObservationIgnored var mediaChanged: (TabID) -> Void = { _ in }
    @ObservationIgnored var deviceLost: (TabID, _ gone: String, _ now: String) -> Void = { _, _, _ in }
    @ObservationIgnored var keepsBehind: (TabID) -> Bool = { _ in false }
    /// A site can belong to another profile.
    @ObservationIgnored var takesElsewhere: (TabID, URL) -> Bool = { _, _ in false }
    @ObservationIgnored var placesForLink: () -> [(title: String, open: (URL) -> Void)] = { [] }
    @ObservationIgnored var didOpen: (TabID, _ opener: TabID) -> Void = { _, _ in }
    /// A link asked for split view.
    @ObservationIgnored var openBeside: (TabID, _ page: TabID) -> Void = { _, _ in }
    @ObservationIgnored weak var linkCatcher: (any PageLinkCatcher)? {
        didSet { for model in models.values { model.page?.engine.linkCatcher = linkCatcher } }
    }
    @ObservationIgnored var suggests = true { didSet { refreshSuggestion() } }
    @ObservationIgnored private var suggester = Preferences.load("suggester", TabSuggester())

    private var engine: any BrowserEngine { space.engine }
    @ObservationIgnored let motion: MotionSettings
    /// Where sleeping pages were, to go back there.
    @ObservationIgnored private var states: [TabID: Data] = [:]
    /// Pages whose file is still on its way.
    @ObservationIgnored private var downloads: [TabID: UUID] = [:]
    /// Pages with news that the interface has not taken over yet.
    @ObservationIgnored private var changed: Set<TabID> = []

    init(space: Space, motion: MotionSettings) {
        self.space = space
        self.motion = motion
        engine.delegate = self
    }

    /// For tests: nothing is kept.
    convenience init(engine: any BrowserEngine, motion: MotionSettings) {
        self.init(space: .temporary(engine: engine), motion: motion)
    }

    private func listChanged() {
        if activeID != list.activeID { activeID = list.activeID }
        let split = list.split(of: list.activeID)
        if panes != split?.panes ?? [] { panes = split?.panes ?? [] }
        if openPanes != split?.open ?? [] { openPanes = split?.open ?? [] }
        didChange()
    }

    /// The list as it is shown.
    var outline: TabOutline { tabs.outline(isEarlierOpen: isEarlierOpen) }

    var active: TabModel? { activeID.flatMap { models[$0] } }
    /// The page of the tab in view, also while a chat covers it.
    var activePage: PageModel? { active?.page }

    @ObservationIgnored private weak var window: NSWindow?

    /// Its window came to the front.
    func attach(to window: NSWindow) {
        let last = self.window
        self.window = window
        engine.delegate = self
        engine.attach(to: window)
        tellEngine()
        // Its pages went along to this one.
        if let last, last !== window { engine.detach(from: last) }
    }

    /// The active tab, and the ones beside it in a split view that are not folded.
    func isInView(_ id: TabID) -> Bool {
        guard let active = tabs.activeID else { return false }
        if let peek, peek.id == id { return isInView(peek.opener) }
        return id == active || tabs.split(of: active)?.open.contains(id) == true
    }

    private func didChangeView() {
        if let last = recentIDs.first, last != tabs.activeID { rememberState(of: last) }
        if !selection.isEmpty { selection.clear() }
        if let id = tabs.activeID, recentIDs.first != id {
            recentIDs.removeAll { $0 == id || tabs[$0] == nil }
            recentIDs.insert(id, at: 0)
        }
        for (id, model) in models where isInView(id) { if let page = model.page, page.origin == nil { lookForArticle(id, page) } }
        viewChanged()
    }

    /// Also for a tab without a page: the icon its site had last.
    func icon(of id: TabID) -> NSImage? { models[id]?.page?.favicon ?? tabs[id].flatMap(icon) }
    func icon(of tab: BrowserTab) -> NSImage? {
        models[tab.id]?.page?.favicon ?? tab.url.flatMap { space.icons[$0.siteName] }
    }

    // MARK: Opening

    /// - Parameter task: The chat AI opens it for.
    @discardableResult
    func open(
        _ url: URL, activate: Bool = true, opener: TabID? = nil, task: String? = nil, from origin: ActionOrigin,
        prepare: (TabID, any PageEngine) -> Void = { _, _ in }
    ) -> TabID {
        let page = makePage(for: url, isProtected: space.playback?.isProtected(url) == true)
        let id = add(page, url: url, opener: opener, task: task, activate: activate, from: origin)
        prepare(id, page)
        go(url, in: id)
        return id
    }

    /// Zoom is per site, and has to be right before the first drawing.
    private func didLoad(_ url: URL?, in id: TabID) {
        guard let page = models[id]?.page else { return }
        if !keepsZoom(page) { page.engine.zoom = space.sites.rules.zoom(of: url) }
        page.refresh()
    }

    private func keepsZoom(_ page: PageModel) -> Bool { engine.engine(of: page.engine).keepsZoom }

    /// Cmd+T. No page is made until there is something to show.
    @discardableResult
    func openNewTab(from origin: ActionOrigin) -> TabID {
        let opener = tabs.activeID
        let id = change(.neighbors, from: origin) {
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
        closeReader(id)
        if fresh { removePage(of: id) }
        if model.page == nil {
            put(makePage(for: url, isProtected: space.playback?.isProtected(url) == true), in: model)
            tellEngine()
        }
        guard let page = model.page else { return }
        prepare(page.engine)
        go(url, in: id)
    }

    // MARK: Two engines

    private func makePage(for url: URL, isProtected: Bool) -> any PageEngine {
        if url.isOwnPage, let page = makeOwnPage(url) { return page }
        return isProtected ? space.playback?.engines.makeProtectedPage() ?? engine.makePage() : engine.makePage()
    }

    private func put(_ page: any PageEngine, in model: TabModel) {
        page.delegate = self
        page.linkCatcher = linkCatcher
        model.page = PageModel(engine: page)
    }

    /// Sends the tab to an address, in the engine this address opens in. Nothing is asked for before that is known.
    private func go(_ url: URL, in id: TabID) {
        guard let model = models[id], let page = model.page else { return }
        if url.isOwnPage { return arrive(at: url, in: model, isProtected: false) }
        guard let playback = space.playback else {
            return arrive(at: url, in: model, isProtected: page.engine.playsProtected)
        }
        if let isProtected = playback.isProtected(url) { return arrive(at: url, in: model, isProtected: isProtected) }
        guard model.goingTo != url else { return }
        model.goingTo = url
        Task {
            let isProtected = await playback.decide(url)
            // Meanwhile the tab closed, or the person went elsewhere.
            guard models[id] === model, model.goingTo == url else { return }
            arrive(at: url, in: model, isProtected: isProtected)
        }
    }

    /// A page of Selancar and a website never take each other's place in one engine.
    private func isElsewhere(_ engine: any PageEngine, _ url: URL) -> Bool {
        guard let own = engine as? OwnTab else { return url.isOwnPage }
        return !own.shows(url)
    }

    private func arrive(at url: URL, in model: TabModel, isProtected: Bool, keepsHistory: Bool = true) {
        model.goingTo = nil
        if let old = model.page,
            space.playback != nil && old.engine.playsProtected != isProtected || isElsewhere(old.engine, url)
        {
            changeEngine(of: model, for: url, isProtected: isProtected, keepsHistory: keepsHistory)
        }
        guard let page = model.page else { return }
        page.after = []
        if isProtected, space.playback != nil {
            page.player = url.playbackHost
            // What AI opens is nothing the person has seen.
            if !needsPage(model.id), tabs[model.id]?.task == nil, space.playback?.isFirstVisit(url) == true {
                model.playbackNote = url.playbackHost
                playbackChanged()
            }
        }
        if let state = states.removeValue(forKey: model.id), page.url == nil, url == tabs[model.id]?.url {
            page.engine.restore(state, url: url)
        } else {
            page.engine.load(url)
        }
        model.saved = nil
        didLoad(url, in: model.id)
    }

    /// The tab, its place and its chat stay. Whoever watches over the page watches over the next one.
    private func changeEngine(of model: TabModel, for url: URL, isProtected: Bool, keepsHistory: Bool) {
        guard let old = model.page else { return }
        let next = makePage(for: url, isProtected: isProtected)
        (next as? any PageActions)?.guardian = (old.engine as? any PageActions)?.guardian
        put(next, in: model)
        if keepsHistory { model.page?.before = old.before + [old.leaf].compactMap(\.self) }
        end(old)
        tellEngine()
        if isInView(model.id) { didChangeView() }
    }

    /// Goes on in the other engine, at the same address. Used after the person chose it.
    func reopen(_ id: TabID, isProtected: Bool) async {
        guard let model = models[id], let page = model.page, let url = page.url, page.engine.playsProtected != isProtected else {
            return
        }
        // The old picture stays until the new page has something to show.
        if isInView(id), let picture = await page.engine.snapshot() {
            await space.archive.keep(picture: picture, of: id)
            model.hasPicture = true
        }
        guard models[id] === model, model.page === page else { return }
        arrive(at: url, in: model, isProtected: isProtected)
    }

    func goBack(_ page: PageModel) { step(page, isBack: true) }
    func goForward(_ page: PageModel) { step(page, isBack: false) }

    private func step(_ page: PageModel, isBack: Bool) {
        page.engine.personLeads()
        if page.origin != nil, let id = id(of: page.engine) { return closeReader(id, byHand: true) }
        if isBack ? page.engine.state.canGoBack : page.engine.state.canGoForward {
            return isBack ? page.engine.goBack() : page.engine.goForward()
        }
        guard let model = models.values.first(where: { $0.page === page }),
            let leaf = isBack ? page.before.last : page.after.first
        else { return }
        let here = [page.leaf].compactMap(\.self)
        put(makePage(for: leaf.url, isProtected: leaf.isProtected), in: model)
        guard let next = model.page else { return }
        next.player = leaf.player
        next.before = isBack ? page.before.dropLast() : page.before + here
        next.after = isBack ? here + page.after : Array(page.after.dropFirst())
        (next.engine as? any PageActions)?.guardian = (page.engine as? any PageActions)?.guardian
        end(page)
        tellEngine()
        if let state = leaf.state { next.engine.restore(state, url: leaf.url) } else { next.engine.load(leaf.url) }
        didLoad(leaf.url, in: model.id)
        if isInView(model.id) { didChangeView() }
    }

    /// Some page that is open.
    var anyPage: (any PageEngine)? { (activePage ?? models.values.lazy.compactMap(\.page).first)?.engine }

    /// A pinned site that loads when it is first looked at.
    func addSleeping(_ url: URL, title: String, asApp: Bool = true) {
        guard !tabs.tabs.contains(where: { $0.url == url }) else { return }
        change(.neighbors, from: .pointer) {
            let id = tabs.open(url: url, title: title, activate: false)
            if asApp { tabs.setHome(url, id) }
            models[id] = TabModel(id: id, place: .page)
        }
    }

    /// The tabs an action on this one is about, in the order of the list.
    func targets(for id: TabID) -> [TabID] { inOrder(selection.targets(for: id, in: outline)) }
    func inOrder(_ ids: some Collection<TabID>) -> [TabID] { tabs.all.map(\.id).filter(ids.contains) }

    /// What comes into view has an address and no page yet. That is every page of a split view.
    func wakeActive() {
        guard let id = tabs.activeID else { return }
        for id in tabs.split(of: id)?.open ?? [id] {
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

    /// The tabs that were open last time. Nothing loads until it is looked at.
    func restore(_ window: SavedWindow, states: [TabID: Data]) {
        tabs = window.tabs
        self.states = states
        for tab in tabs.all {
            let model = TabModel(id: tab.id, place: tab.url == nil ? .newTab : .page)
            model.hasPicture = states[tab.id] != nil
            if let draft = window.drafts[tab.id] { model.input.text = draft }
            if let input = window.inputs?[tab.id] {
                model.input.sharedTabs = input.tabs.filter { tabs[$0] != nil }
                model.input.returnsTo = input.chat
            }
            // Beside a page the message is in the side panel, so that is open again.
            if tab.url != nil, !model.input.text.isEmpty || window.inputs?[tab.id]?.files.isEmpty == false {
                model.isPanelOpen = true
            }
            models[tab.id] = model
        }
        if tabs.activeID == nil, let first = tabs.tabs.first { tabs.select(first.id) }
    }

    /// The window is closing for good.
    func shutDown() {
        models.values.compactMap(\.page).forEach(end)
        for model in models.values { model.page = nil }
        if let window { engine.detach(from: window) }
    }

    // MARK: Reader view

    /// Puts the reader in the place of its page, or the page back in its own. Nothing is loaded for that.
    func change(_ model: TabModel, to page: PageModel, ends old: (any PageEngine)? = nil) {
        page.engine.delegate = self
        page.engine.linkCatcher = linkCatcher
        model.page = page
        page.refresh()
        if let old {
            old.delegate = nil
            old.close()
        }
        tellEngine()
        if isInView(model.id) { didChangeView() }
    }

    private func end(_ page: PageModel) {
        page.engine.delegate = nil
        page.engine.close()
        if let origin = page.origin { end(origin) }
    }

    private func add(
        _ page: any PageEngine, url: URL?, opener: TabID?, source: TabOrigin? = nil, task: String? = nil, activate: Bool,
        from origin: ActionOrigin
    ) -> TabID {
        page.delegate = self
        page.linkCatcher = linkCatcher
        let model = PageModel(engine: page)
        let id = change(.neighbors, from: origin) {
            let id = tabs.open(url: url, title: model.title, opener: opener, origin: source, task: task, activate: activate)
            models[id] = TabModel(id: id, place: .page, page: model)
            return id
        }
        if activate { didChangeView() }
        refreshSuggestion()
        return id
    }

    // MARK: Other windows

    /// Tabs on their way to another window. Their pages stay alive, so a video plays on and typed text stays. So does their
    /// chat, with what waits in its input.
    struct Moving {
        fileprivate var tabs: [BrowserTab] = []
        fileprivate var split: SplitLayout?
        fileprivate var models: [TabID: TabModel] = [:]
        fileprivate var states: [TabID: Data] = [:]
        fileprivate var downloads: [TabID: UUID] = [:]
    }

    func giveAway(_ ids: [TabID]) -> Moving {
        var moving = Moving()
        moving.tabs = inOrder(ids).compactMap { tabs[$0] }
        moving.split = ids.first.flatMap { tabs.split(of: $0) }.flatMap { Set($0.panes) == Set(ids) ? $0 : nil }
        let before = tabs.activeID
        for id in ids {
            moving.states[id] = states.removeValue(forKey: id)
            moving.downloads[id] = downloads.removeValue(forKey: id)
            models[id]?.page?.engine.delegate = nil
        }
        change(.neighbors, from: .keyboard) {
            tabs.close(ids, remembers: false)
            for id in ids { moving.models[id] = models.removeValue(forKey: id) }
            if tabs.tabs.isEmpty {
                let next = tabs.open(url: nil)
                models[next] = TabModel(id: next, place: .newTab)
            }
        }
        ids.forEach(didGiveAway)
        leavePeek(of: ids)
        selection.keep(Set(tabs.tabs.map(\.id)), in: outline)
        if tabs.activeID != before { didChangeView() }
        refreshSuggestion()
        return moving
    }

    /// The first one comes into view.
    /// - Parameter activates: Otherwise they come in behind, at the end of the list.
    /// - Parameter keepsTasks: The tasks of these tabs move along. Otherwise the person has them now.
    func take(_ moving: Moving, activates: Bool = true, keepsTasks: Bool = false) {
        let before = tabs.activeID
        change(.neighbors, from: .keyboard) {
            tabs.take(moving.tabs, split: moving.split, activates: activates, keepsTasks: keepsTasks)
            for (id, old) in moving.models {
                // A new one, so that nothing of the old window holds on to the page.
                let model = TabModel(id: id, place: old.place, page: old.page, input: old.input)
                model.input.sharedTabs.removeAll { tabs[$0] == nil }
                model.isPanelOpen = old.isPanelOpen
                model.saved = old.saved
                model.hasPicture = old.hasPicture
                old.page = nil
                model.page?.engine.delegate = self
                model.page?.engine.linkCatcher = linkCatcher
                if let page = model.page?.engine as? OwnTab { tookOwnPage(page) }
                model.page?.refresh()
                models[id] = model
            }
        }
        states.merge(moving.states) { $1 }
        downloads.merge(moving.downloads) { $1 }
        if tabs.activeID != before { didChangeView() }
        refreshSuggestion()
    }

    // MARK: A look at a link

    /// A page the person only looks at. It lies over the page it was opened from, and has a model but no place in the list.
    /// There is one at a time.
    struct Peek {
        let id: TabID
        let opener: TabID
        let origin: TabOrigin
        fileprivate(set) var url: URL?
        fileprivate(set) var title = ""
    }

    private func beginPeek(_ page: any PageEngine, over opener: TabID, _ origin: TabOrigin) {
        leavePeek()
        page.delegate = self
        page.linkCatcher = linkCatcher
        let id = TabID()
        models[id] = TabModel(id: id, place: .page, page: PageModel(engine: page))
        peek = Peek(id: id, opener: opener, origin: origin, url: nil)
        peekChanged(.pointer)
    }

    /// Without a click, for example after a firm press on a link.
    func peekAt(_ url: URL, from page: any PageEngine) -> Bool {
        guard let opener = id(of: page), !keepsBehind(opener), isInView(opener), mayPeek() else { return false }
        let new = engine.makePage()
        self.page(page, didOpen: new, placement: .peek)
        new.load(url)
        return true
    }

    /// It is a tab from now on, beside the one it was opened from. Its page is the same one.
    func keepPeek(activates: Bool = true, from origin: ActionOrigin) {
        guard let peek, models[peek.id]?.page != nil else { return }
        self.peek = nil
        keep(peek, activates: activates, from: origin)
    }

    private func keep(_ peek: Peek, activates: Bool, from origin: ActionOrigin) {
        change(.neighbors, from: origin) {
            _ = tabs.open(
                peek.id, url: peek.url, title: peek.title, opener: tabs[peek.opener] == nil ? nil : peek.opener,
                origin: peek.origin, activate: activates)
        }
        if activates { didChangeView() } else { peekChanged(origin) }
        refreshSuggestion()
    }

    func endPeek(from origin: ActionOrigin) {
        guard let peek else { return }
        self.peek = nil
        didClose(peek.id)
        guard let page = models.removeValue(forKey: peek.id)?.page else { return peekChanged(origin) }
        page.engine.delegate = nil
        page.engine.isMuted = true
        // It stays until it cannot be seen any more.
        peekEnded(origin) { page.engine.close() }
    }

    /// Another one comes, or the tab below goes. Text that was typed and not sent is not lost: the page becomes a tab.
    private func leavePeek(of openers: [TabID]? = nil) {
        guard let peek, openers?.contains(peek.opener) != false, let page = models[peek.id]?.page else { return }
        self.peek = nil
        peekChanged(.keyboard)
        Task { [weak self] in
            let isTyped = await page.engine.activity().hasUnsentText
            guard let self, models[peek.id]?.page === page, tabs[peek.id] == nil else { return }
            if isTyped { return keep(peek, activates: false, from: .keyboard) }
            didClose(peek.id)
            models[peek.id] = nil
            end(page)
        }
    }

    // MARK: Closing

    func close(_ id: TabID, from origin: ActionOrigin) { close([id], from: origin) }

    /// There is always a tab: closing the last one leaves an empty one. An App only lets go of its page and stays.
    /// - Parameter remembers: They can be brought back.
    func close(_ ids: [TabID], from origin: ActionOrigin, remembers: Bool = true) {
        if let peek, ids == [peek.id] { return endPeek(from: origin) }
        let ids = ids.filter { models[$0] != nil }
        let apps = ids.filter { tabs[$0]?.isApp == true }, gone = ids.filter { tabs[$0]?.isApp != true }
        guard !ids.isEmpty else { return }
        let before = tabs.activeID
        // A new tab that was never used does not come back.
        let used = gone.filter { models[$0]?.page != nil || tabs[$0]?.url != nil }
        let pages = ids.compactMap { models[$0]?.page }, leaving = gone.compactMap { models[$0] }
        change(.neighbors, from: origin) {
            for id in apps {
                tabs.leave(id)
                models[id]?.page = nil
                if let tab = tabs[id] { tabs.update(id, url: tab.home, title: tab.title) }
            }
            tabs.close(gone.filter { !used.contains($0) }, remembers: false)
            tabs.close(used, remembers: remembers)
            for id in gone { (models[id], arrivals[id]) = (nil, nil) }
            if tabs.tabs.isEmpty || tabs.activeID.map(apps.contains) ?? false {
                let next = tabs.open(url: nil)
                models[next] = TabModel(id: next, place: .newTab)
            }
        }
        pages.forEach(end)
        // SwiftUI keeps the row that left last until the list changes again. A big page must not wait for that.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { for model in leaving { model.page = nil } }
        // Reopening one begins with its address. What it held is gone with it.
        for id in ids { states[id] = nil }
        Task { await space.archive.forget(ids) }
        gone.forEach(didClose)
        leavePeek(of: ids)
        selection.keep(Set(tabs.tabs.map(\.id)), in: outline)
        if tabs.activeID != before { didChangeView() }
        refreshSuggestion()
    }

    /// Brings back what was closed last, also when that were several.
    func reopen(from origin: ActionOrigin) {
        guard tabs.canReopen else { return }
        let before = tabs.activeID
        let ids = change(.neighbors, from: origin) {
            let ids = tabs.reopen()
            for id in ids { models[id] = TabModel(id: id, place: .page) }
            return ids
        }
        // The others load when they are looked at.
        if tabs.activeID != before || ids.contains(where: { $0 == tabs.activeID }) { didChangeView() }
    }

    /// Undoes one closing, also when more was closed since. The tab in view stays.
    func reopen(_ ids: Set<TabID>) -> Bool {
        let back = change(.neighbors, from: .pointer) {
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
        let before = tabs.activeID, order = outline.rows
        var next = tabs
        body(&next)
        // Only the background changes, at once. An earlier tab still makes its way back into the list.
        if origin == .keyboard || next.outline(isEarlierOpen: isEarlierOpen).rows == order {
            body(&tabs)
            tellEngine()
        } else {
            change(.neighbors, from: origin) { body(&tabs) }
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
        change(token, from: origin) { body(&tabs) }
        refreshSuggestion()
    }

    func setPinned(_ isPinned: Bool, _ ids: [TabID], from origin: ActionOrigin) {
        arrange(from: origin) { $0.setPinned(isPinned, ids) }
    }

    /// Without animation: the pages move with Core Animation, and the list looks the same. So nobody is told either: a line
    /// that is dragged would draw the whole window again on every frame.
    func setLayout(_ layout: SplitLayout) {
        list.setLayout(layout)
        listChanged()
    }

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
        _ token: MotionToken, from origin: ActionOrigin, _ body: () -> Result
    ) -> Result {
        let id = tabs.activeID, split = tabs.split(of: id)
        let result = withAnimation(motion.move(token, from: origin), body)
        tellEngine()
        if tabs.activeID == id, tabs.split(of: id)?.panes != split?.panes { splitChanged(origin) }
        return result
    }

    private func tellEngine() {
        for tab in tabs.all { mute(tab) }
        guard let window else { return }
        // Settings and the Gallery are no pages of the engine, so nobody there hears of them.
        func pages(_ tabs: [BrowserTab]) -> [any PageEngine] {
            tabs.compactMap { models[$0.id]?.page?.engine }.filter { !($0 is OwnTab) }
        }
        let active = activePage?.engine
        engine.setGroups(
            tabs.groups.map { group in
                EngineTabGroup(
                    id: group.id.number, name: group.name, color: group.color.engineNumber, isFolded: group.isFolded,
                    pages: pages(tabs.tabs.filter { $0.groupID == group.id }))
            }, in: window)
        engine.arrange(
            pages(tabs.all), pinnedCount: pages(tabs.pinned).count, active: active is OwnTab ? nil : active, in: window)
    }

    // MARK: Sound

    /// A tab AI opened begins without sound, so nothing plays in a page nobody looks at.
    func isMuted(_ id: TabID) -> Bool { tabs[id].map(isMuted) ?? false }
    func isMuted(_ tab: BrowserTab) -> Bool { models[tab.id]?.isMutedByHand ?? (tab.task != nil) }

    private func mute(_ tab: BrowserTab) {
        guard let engine = models[tab.id]?.page?.engine else { return }
        let isMuted = isMuted(tab)
        if engine.isMuted != isMuted { engine.isMuted = isMuted }
    }

    func setMuted(_ isMuted: Bool, _ id: TabID) {
        models[id]?.isMutedByHand = isMuted
        if let tab = tabs[id] { mute(tab) }
    }

    func holds(_ page: any PageEngine) -> Bool { id(of: page) != nil }
    private func id(of page: any PageEngine) -> TabID? { models.first { $0.value.page?.engine === page }?.key }

    // MARK: Sleeping

    /// Asks each page first, keeps where it was and a picture of it, and gives its memory back.
    /// - Returns: How many sleep now, and the memory that was freed as far as it is known.
    @discardableResult
    func sleep(_ ids: [TabID]) async -> (count: Int, memory: Int) {
        var count = 0, memory = 0
        for id in ids where mayRest(id) {
            closeReader(id)
            guard let page = models[id]?.page else { continue }
            let activity = await page.engine.activity()
            guard !activity.isBusy else { continue }
            if engine.engine(of: page.engine).hasMemorySaver {
                guard mayRest(id), await page.engine.sleep() == nil else { continue }
                count += 1
                memory += Int(page.engine.state.memorySaved)
                continue
            }
            let picture = await page.engine.snapshot()
            // All of this took a moment, and the person may have come back meanwhile.
            guard mayRest(id), models[id]?.page === page, let model = models[id], let url = page.url else { continue }
            let use = page.engine.memoryUse()
            let state = page.engine.savedState()
            states[id] = state
            model.hasPicture = picture != nil
            tabs.update(id, url: url, title: page.title)
            model.page = nil
            model.saved = use ?? 0
            end(page)
            count += 1
            memory += use ?? 0
            await space.archive.forget([id])
            if let state { await space.archive.keep(state: state, of: id) }
            if let picture { await space.archive.keep(picture: picture, of: id) }
        }
        return (count, memory)
    }

    /// Never the page in view, one AI works on, or one whose file is still coming.
    func mayRest(_ id: TabID) -> Bool {
        guard let page = models[id]?.page, page.url?.isOwnPage == false, page.failure == nil, models[id]?.place.view == .page
        else {
            return false
        }
        let inView = tabs.split(of: tabs.activeID)?.open ?? [tabs.activeID].compactMap { $0 }
        let isLoading = downloads[id].map { space.downloads.list[$0]?.isRunning == true } ?? false
        return !inView.contains(id) && !needsPage(id) && !isLoading
    }

    /// Settings and the Gallery need little and never sleep.
    var loaded: Set<TabID> {
        Set(models.filter { $0.value.page.map { !$0.isAsleep && $0.url?.isOwnPage != true } == true }.keys)
    }

    func sleepUnused(_ saving: MemorySaving, _ pressure: MemoryPressure = .normal, now: Date = .now) async {
        // The engine then has its own rules and its own clock.
        if engine.hasMemorySaver { engine.setMemorySaver(MemorySaver(saving)) }
        let loaded = loaded.filter { id in
            models[id]?.page.map { !engine.engine(of: $0.engine).hasMemorySaver } == true
        }
        guard !loaded.isEmpty else { return }
        let units = SleepPlan.tabs(
            in: tabs, loaded: loaded, saving: saving, rules: space.sites.rules, pressure: pressure, now: now,
            byChromium: engine.hasMemorySaver)
        for unit in units {
            // A split view sleeps as a whole, or not at all.
            var isBusy = false
            for id in unit { if let page = models[id]?.page { isBusy = await page.engine.activity().isBusy || isBusy } }
            if !isBusy { await sleep(unit) }
        }
    }

    /// Of a tab that just woke up, until its page has something to show.
    func picture(of id: TabID) async -> CGImage? {
        guard let model = models[id], model.hasPicture else { return nil }
        model.hasPicture = false
        return await space.archive.picture(of: id)
    }

    /// So a crash does not lose where someone was.
    func rememberState(of id: TabID) {
        guard !space.isPrivate, id != peek?.id, let page = models[id]?.page?.itself, page.failure == nil,
            let state = page.engine.savedState()
        else {
            return
        }
        Task { await space.archive.keep(state: state, of: id) }
    }

    /// Before Selancar quits.
    func rememberAllStates() async {
        guard !space.isPrivate else { return }
        for (id, model) in models where id != peek?.id {
            if let state = model.page?.itself.engine.savedState() { await space.archive.keep(state: state, of: id) }
        }
    }

    // MARK: Import

    func add(_ imported: ImportedData) -> Int {
        var count = 0
        change(.neighbors, from: .pointer) {
            let ids = tabs.add(imported)
            for id in ids { models[id] = TabModel(id: id, place: .page) }
            count = ids.count
        }
        refreshSuggestion()
        return count
    }

    // MARK: News from pages

    /// The page each tab came to last, and when.
    @ObservationIgnored private var arrivals: [TabID: Arrival] = [:]

    private func remember(_ page: PageModel, isNew: Bool) {
        guard let url = page.url, url.host() != nil, page.failure == nil else { return }
        // A site can put a password into its own address or title.
        guard SignInMemory.shared.isClean(page.title, url) else { return }
        space.library.visit(url, title: page.title, isNew: isNew)
    }

    /// Loading reports many small steps. They reach the interface at most once per frame.
    private func takeOverChanges() {
        let changed = changed
        self.changed = []
        for id in changed {
            guard let model = models[id], let page = model.page else { continue }
            if page.origin != nil {
                readerChanged(id, page)
                continue
            }
            let hadFailed = page.trouble != nil, wasHanging = page.isHanging
            page.refresh()
            if wasHanging != page.isHanging { didHang() }
            if space.quickLinks.isWaiting, !page.isLoading, page.failure == nil { finished(id, page) }
            if page.wantsProtection || page.url.map({ space.playback?.hasWord(about: $0) == true }) == true { playbackChanged() }
            if let icon = page.favicon, let site = page.url?.siteName { space.icons.keep(icon, for: site) }
            // A page that is only looked at is in no list.
            let isPeek = peek?.id == id
            let known = isPeek ? (url: peek?.url, title: peek?.title) : (url: tabs[id]?.url, title: tabs[id]?.title)
            if known.url != page.url || known.title != page.title {
                if let site = page.url?.siteName, site != known.url?.siteName, page.url?.host() != nil {
                    space.library.arrive(at: site)
                    if !keepsZoom(page) { page.engine.zoom = space.sites.rules.zoom(of: page.url) }
                }
                if known.url != page.url {
                    if let last = arrivals[id], last.wasPassed(to: page.url) { space.library.passed(last.url) }
                    arrivals[id] = page.url.map { Arrival(url: $0) }
                }
                remember(page, isNew: known.url != page.url)
                if isPeek {
                    peek?.url = page.url
                    peek?.title = page.title
                } else {
                    if page.failure == nil { arrived(id, page, known.url != page.url) }
                    tabs.update(id, url: page.url, title: page.title)
                }
            }
            if hadFailed != (page.trouble != nil), isInView(id) { isPeek ? peekChanged(.keyboard) : didChangeView() }
            if !isPeek {
                lookForArticle(id, page)
                lookForLanguage(id, page)
                pageMoved(id, page)
            }
        }
    }

    /// Everything that is loaded. What sleeps loads by itself when it is shown.
    func reloadAll() { for model in models.values { if let page = model.page, !page.isAsleep { page.engine.reload() } } }

    /// Once more, after it could not be shown.
    func tryAgain(_ id: TabID) { again(id) { $0.reload() } }

    /// Past a warning. Only for a press of the person.
    func openAnyway(_ id: TabID) {
        guard case .stopped(let url, let warning)? = models[id]?.page?.failure, warning.canOpen else { return }
        if warning.kind != .networkSignIn { space.passwords.opened(inSpiteOfWarning: url ?? models[id]?.page?.url) }
        // The network's own page opens beside this one.
        if warning.kind == .networkSignIn { models[id]?.page?.engine.openAnyway() } else { again(id) { $0.openAnyway() } }
    }

    private func again(_ id: TabID, _ load: (any PageEngine) -> Void) {
        guard let page = models[id]?.page, let failure = page.failure else { return }
        page.retried = failure
        load(page.engine)
        Task { [weak self, weak page] in
            // A page that never began to load would keep the old words forever.
            try? await Task.sleep(for: .seconds(1))
            guard let self, let page, page.retried != nil, !page.isTrying else { return }
            page.retried = nil
            if isInView(id) { didChangeView() }
        }
    }
}

extension BrowserStore: BrowserEngineDelegate {
    func engineDidOpen(_ page: any PageEngine, inBackground: Bool) {
        _ = add(page, url: page.state.url, opener: nil, activate: !inBackground, from: .pointer)
    }

    func engineDidStart(_ download: any PageDownload) { space.downloads.begin(download) }

    func engineDidGroup(_ groups: [EngineTabGroup]) {
        let known = tabs.tabs.filter { models[$0.id]?.page != nil }.map(\.id)
        let wishes = groups.map { group in
            GroupWish(
                id: TabGroup.ID(group.id), name: group.name, color: TabGroup.Color(engineNumber: group.color),
                isFolded: group.isFolded, tabs: group.pages.compactMap { id(of: $0) })
        }
        var next = tabs
        next.follow(wishes, of: Set(known))
        // Also when nothing changes here: the engine may have to hear that a split view stays together.
        guard next != tabs else { return tellEngine() }
        arrange { $0 = next }
    }
}

extension BrowserStore: PageEngineDelegate {
    func pageDidChange(_ page: any PageEngine) {
        guard let id = id(of: page) else { return }
        if changed.isEmpty {
            // A window that closes meanwhile takes the model with it that would hear of the change.
            Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(8), tolerance: .zero)
                self?.takeOverChanges()
            }
        }
        changed.insert(id)
    }

    func page(_ page: any PageEngine, didOpen newPage: any PageEngine, placement: LinkPlacement) {
        let looked = id(of: page).flatMap { $0 == peek?.id ? peek : nil }
        // What a page that is only looked at opens belongs beside the tab it lies over.
        let opener = looked?.opener ?? id(of: page)
        let source = opener.map { TabOrigin(tab: $0, url: page.state.url, title: page.state.title) }
        let isBehind = sendsOut != nil || opener.map(keepsBehind) ?? false
        if placement == .peek, !isBehind, let opener, let source, isInView(opener), mayPeek() {
            return beginPeek(newPage, over: opener, source)
        }
        let id = add(
            newPage, url: newPage.state.url, opener: opener, source: source,
            activate: (placement == .foreground || placement == .peek) && !isBehind, from: .pointer)
        didLoad(newPage.state.url, in: id)
        if let sendsOut { return sendsOut(id, placement) }
        if let opener { didOpen(id, opener) }
        if placement == .beside, !isBehind, let opener { openBeside(id, opener) }
    }

    /// An App keeps to its own site. A sign-in that already led elsewhere goes on where it is.
    func page(_ page: any PageEngine, goesBeside newPage: any PageEngine) {
        if let opener = id(of: page), let new = id(of: newPage), !keepsBehind(opener) { openBeside(new, opener) }
    }

    func page(_ page: any PageEngine, opensApart url: URL) -> Bool {
        guard let id = id(of: page), let tab = tabs[id], let here = page.state.url else { return false }
        // A pinned tab that is no App keeps to the site it shows.
        guard let home = tab.home ?? (tab.isPinned ? here : nil) else { return false }
        return url.host() != nil && here.isSameSite(as: home) && !url.isSameSite(as: home)
    }

    func page(_ page: any PageEngine, takesElsewhere url: URL) -> Bool {
        guard let id = id(of: page) else { return false }
        // The next page of an article, or any other link in it, is for the page itself, with its history.
        if models[id]?.page?.origin != nil {
            closeReader(id)
            models[id]?.page?.engine.load(url)
            return true
        }
        guard !needsPage(id) else { return false }
        if takesElsewhere(id, url) {
            // Nothing came here, so there is nothing to look at.
            if peek?.id == id, (page as? any PageActions)?.documentURL == nil { endPeek(from: .pointer) }
            return true
        }
        // A link to another site leaves protected playback, in the same tab.
        guard space.playback != nil, let player = models[id]?.page?.player,
            PlaybackPlan.leaves(url, from: page.state.url, player: player)
        else { return false }
        go(url, in: id)
        return true
    }

    func page(_ page: any PageEngine, changesEngineFor url: URL) async -> Bool {
        guard let playback = space.playback, !page.playsProtected, id(of: page) != nil,
            await playback.decide(url), let id = id(of: page), let model = models[id]
        else { return false }
        arrive(at: url, in: model, isProtected: true)
        return true
    }

    func placesForLink(in page: any PageEngine) -> [(title: String, open: (URL) -> Void)] { placesForLink() }

    func menuForPage(_ page: any PageEngine) -> [NSMenuItem] { id(of: page) == tabs.activeID ? pageMenu() : [] }

    func menuForSelection(in page: any PageEngine) -> [NSMenuItem] {
        id(of: page) == tabs.activeID ? selectionMenu() : []
    }

    func pageDidClose(_ page: any PageEngine) {
        if let id = id(of: page) { close(id, from: .pointer) }
    }

    func page(_ page: any PageEngine, asksFor permissions: [PagePermission], site: URL) async -> Bool? {
        let kinds = permissions.compactMap { SitePermission(rawValue: $0.rawValue) }
        guard let id = id(of: page), let origin = SiteRules.origin(site), !kinds.isEmpty else { return nil }
        if let answer = space.sites.answer(origin, kinds) { return answer }
        return await askPermission(id, kinds, origin)
    }

    func page(_ page: any PageEngine, didStart download: any PageDownload) {
        space.downloads.begin(download)
        if let id = id(of: page) { downloads[id] = space.downloads.list.all.first?.id }
    }

    func page(_ page: any PageEngine, _ event: PasswordEvent) {
        if let id = id(of: page), let model = models[id]?.page { passwordEvent(model, event) }
    }

    func page(_ page: any PageEngine, lostDevice gone: String, usesNow now: String) {
        if let id = id(of: page) { deviceLost(id, gone, now) }
    }

    func page(_ page: any PageEngine, asksToSee question: ShareQuestion) {
        guard let id = id(of: page) else { return question.answer(.no) }
        askToShare(id, question)
    }

    func page(_ page: any PageEngine, sees share: PageShare) { space.sharing.began(share) }

    func pageDidHold(_ page: any PageEngine) {
        guard let id = id(of: page) else { return }
        models[id]?.page?.refresh()
        didHold(id)
    }

    func pageMediaDidChange(_ page: any PageEngine) {
        guard let id = id(of: page) else { return }
        models[id]?.page?.refresh()
        mediaChanged(id)
    }

    func pageDidActivate(_ page: any PageEngine) {
        if let id = id(of: page) { select(id, from: .pointer) }
    }

    func page(_ page: any PageEngine, didMoveTo index: Int, isPinned: Bool) {
        guard let id = id(of: page) else { return }
        // The engine counts only tabs that have a page.
        let others = tabs.tabs.filter { $0.id != id }
        let places = others.indices.filter { models[others[$0].id]?.page != nil } + [others.count]
        let place = places[min(index, places.count - 1)]
        change(.neighbors, from: .pointer) { tabs.move(id, toIndex: place, isPinned: isPinned) }
    }
}

extension MemorySaver {
    init(_ saving: MemorySaving) {
        self =
            switch saving {
            case .off: .off
            case .light: .light
            case .balanced: .balanced
            case .maximum: .maximum
            }
    }
}
