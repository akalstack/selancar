import AppKit
import SelancarAssistant
import SelancarCore
import SelancarEngine
import SwiftUI

/// The AppKit side of the window. It owns the large surfaces and moves them.
protocol ShellStage: AnyObject {
    /// Puts every surface where the state says it belongs.
    func arrange(_ spring: LayerSpring?)
    func focusInput(selectingAll: Bool)
    func focusPage()
    func releaseFocus()
    /// The address bar is under the pointer or not, whatever covered it until now.
    func lookForPointer()
    /// A diagram over the whole window. It grows out of its place in the chat.
    func showLarge(_ diagram: LargeDiagramModel, from place: NSView)
    /// The pages of a task beside each other, over the page in view. They go away when `allPages` is nil.
    func showAllPages()
    /// A page the person looks at came, waits or is a tab now.
    func showPeek(from origin: ActionOrigin)
    /// They closed it. Its page is needed until `end`.
    func endPeek(from origin: ActionOrigin, then end: @escaping () -> Void)
    /// It becomes a tab, and grows from where it is.
    func growPeek(_ change: () -> Void)
    /// A site's test for people, over the page in view. It goes away when none is open.
    func showCheck(_ checks: PersonChecks)
    /// The list beside the input just opened.
    func showPicker()
    /// Takes "@" and what follows it out of the input: the tab it found is a card now.
    func removeMention()
    /// At the end of what is typed, as if the person had typed it.
    func insert(_ text: String)
    /// Something new comes into the chat, and what is in view now glides away.
    func willSend()
    /// The words in the input are sent, and travel into the chat.
    func sendTyped(_ text: String)
    /// The words in the command window are sent, and travel into the chat.
    /// - Parameter words: Where the first letter stood, see `wordsInCommands`.
    func sendCommand(_ text: String, from words: CGPoint)
    var wordsInCommands: CGPoint? { get }
    /// The ground of the new tab in view stays until its page has something to show.
    func keepGround(until page: PageModel)
    /// The person chose this answer in a card.
    /// - Parameter place: Of its button, in the chat.
    func sendChosen(_ text: String, from place: CGRect, entry: Int)
    /// The person chose this in a card, and it travels to its own place below.
    func sendFromCard(_ text: String, from place: CGRect)
    /// Whether text in the transcript is selected, or being selected.
    var isSelectingTranscript: Bool { get }
    /// Someone could see the window.
    var isWindowVisible: Bool { get }

    /// Where the pages are, one or several.
    var pageArea: CGRect { get }
    var pageOnScreen: CGRect? { get }
    /// Behind everything else. Pages that AI uses while nobody looks at them live here.
    var backstage: NSView { get }
    /// Only the pages move, for example while a line between two of them is dragged.
    func arrangePages(_ movement: PageHostView.Movement)
    /// Everything follows a hand that drags the edge of the sidebar.
    func followHand()
    func finishResizing()
    /// The tab list takes the arrow keys.
    func focusTabs()
    /// The list of tasks takes the keyboard.
    func focusTasks()
    /// The keyboard is in the panel and not in the page.
    var isPanelFocused: Bool { get }
    /// Something is held over the window.
    /// - Parameter point: In the coordinates of the window.
    /// - Returns: Whether letting go here would do something.
    @discardableResult
    func hold(_ item: HeldPage, lead: TabID?, at point: CGPoint) -> Bool
    @discardableResult
    func letGo(drops: Bool) -> Bool
    /// The page in view has another color at its upper edge, or another page is there.
    func showTint()
    /// Nothing keeps a hidden sidebar out any more, unless the pointer is on it.
    func settlePeek()
    /// The player opens or closes below its button.
    func showPlayer(_ isOpen: Bool)
    func isInPlayer(_ event: NSEvent) -> Bool
    func focusPlayer()
}

/// What is open in the window, and the commands that change it.
@Observable
final class ShellModel {
    let store: BrowserStore
    var space: Space { store.space }
    /// Find in the page in view.
    let find = FindModel()
    let sitePanel = SitePanelModel()
    /// What plays in the other tabs of this window.
    @ObservationIgnored private(set) lazy var media = MediaPlayer(shell: self)
    /// Of what the pointer rests on.
    let labels = HoverLabels()
    /// The card beside a pinned tile.
    @ObservationIgnored private(set) lazy var glance = Glance(self)
    /// Pages that are held over others and would land like this. The whole window shows it already.
    var heldSplit: SplitLayout?
    /// The toolbar is divided between several pages. The stage says so.
    var isDivided = false
    /// Sites that wait for a yes or a no, the first one first.
    var questions: [SiteQuestion] = []
    var shareQuestions: [SiteShareQuestion] = []
    var playbackOffer: PlaybackOffer?
    /// The other windows and profiles. Nil in tests.
    @ObservationIgnored weak var windows: WindowCenter?
    @ObservationIgnored private var pressure: (any DispatchSourceMemoryPressure)?
    let motion: MotionSettings
    let ai: AISettings
    let look: LookSettings
    let customizer = Customizer()
    /// The one of this Mac. A test puts another one here.
    var defaultBrowser = DefaultBrowser.shared
    /// Scrolls the tab list.
    let list = ListScroller()
    let bar = CommandBarModel()
    /// The rows below the input of a new tab.
    let startSearch = RowSearch([])
    let suggestions = SearchSuggestions()
    /// What rows are made of, until something in it changes.
    @ObservationIgnored var rowsKnown: CommandBar.Sources?
    /// Where Return goes from the new tab, for what shows it. It follows the text a frame later.
    var inputKind: Destination.Kind?
    /// What it says, such as "Open PROJ-300 · Jira".
    var inputTitle = ""
    /// As many rows as the window has room for below the input.
    var startRoom = ShellModel.mostStartRows
    /// The list of tabs or of AIs beside the input.
    let picker = PickerModel()
    let tidy = Tidy()

    /// The sidebar has its own place beside the page.
    var isSidebarOpen: Bool { !sides.hidesSidebar }
    var isSidebarInView: Bool { look.tabs == .vertical && (isSidebarOpen || isPeeking) }

    /// How wide the parts of this window are. Everything in it reads this and never the setting, which another window may
    /// just have changed: tabs of one width must not stand in a sidebar of another.
    private(set) var sides: Sides

    struct Sides: Equatable {
        var sidebar: CGFloat, panel: CGFloat, hidesSidebar: Bool

        init(_ look: LookSettings) {
            (sidebar, panel, hidesSidebar) = (look.sidebarWidth, look.panelWidth, look.hidesSidebar)
        }
    }

    /// Of this window, before the others hear of it.
    func change(sides change: (inout Sides) -> Void) {
        var next = sides
        change(&next)
        if next != sides { sides = next }
    }
    /// The hidden sidebar lies over the page right now.
    private(set) var isPeeking = false {
        didSet { if isPeeking, !sidebarFloats { sidebarFloats = true } }
    }
    /// It looks like something over the page. On its way out it keeps the look it had, so nothing changes on the way.
    private(set) var sidebarFloats = false
    /// Tabs on top keep it while they are closed one after the other.
    var keptTabWidth: CGFloat?
    var notice: Notice?
    @ObservationIgnored var notices = 0
    var isReaderPanelOpen = false
    var isTranslationOpen = false
    let macroDesk = MacroDesk()
    var selectedTranslation: SelectedTranslation?
    var readerChoice = Preferences.reader
    /// A tab or a page is held. Escape puts it back.
    @ObservationIgnored var cancelHold: (() -> Void)?
    /// Pages that come into view next glide to their places instead of being there at once.
    @ObservationIgnored var arrival: LayerSpring?
    @ObservationIgnored private(set) var lastID: TabID?
    @ObservationIgnored var usage = Preferences.load("usage", CommandUsage())
    /// AI, which all windows of the profile share.
    let profile: ProfileAI
    /// Nobody else has it: a private window, or a test.
    @ObservationIgnored private let ownsProfile: Bool
    /// Nil while AI chat is off: then nothing of it exists.
    var chats: ChatController? { profile.chats }
    /// Nil when the demo answers, in development and tests.
    var center: AICenter? { profile.center }
    /// No window. Runs work here while the profile has none.
    @ObservationIgnored let isBehind: Bool
    /// A small window with one page and no tabs, see `WindowCenter.openLink`.
    @ObservationIgnored let isLinkWindow: Bool

    /// Set by the stage. Tabs on top share this width.
    var windowWidth: CGFloat = 0
    /// The gradient of a theme goes over all of it.
    var windowHeight: CGFloat = 0
    /// The toolbar has the color of the page in view. Nil as the theme has it. The stage knows when that page is seen.
    var toolbarTint: Shade?
    /// What the window has at both ends of the toolbar, such as the AI button. Side by side it stands on the page there.
    var toolbarEndTints = EndTints()
    struct EndTints: Equatable { var start, end: Shade? }
    var isFullScreen = false { didSet { if isFullScreen != oldValue { stage?.arrange(nil) } } }
    /// The transcript keeps clear of the input, which grows with its text.
    var inputHeight = ShellLayout.inputHeight

    @ObservationIgnored weak var stage: (any ShellStage)?
    @ObservationIgnored var openSetup: () -> Void = {}
    /// Only the step of setup that brings things.
    @ObservationIgnored var openImport: () -> Void = {}
    @ObservationIgnored var closeWindow: () -> Void = {}
    @ObservationIgnored var toggleFullScreen: () -> Void = {}
    @ObservationIgnored var showLibrary: (LibraryPage) -> Void = { _ in }
    @ObservationIgnored var showRoutines: () -> Void = {}
    /// The menu bar and the window title follow these.
    @ObservationIgnored var didChangeAI: () -> Void = {}

    let extensions: ExtensionsModel

    /// - Parameter profile: Nil for an AI of its own, which ends with the window.
    init(
        store: BrowserStore, motion: MotionSettings, ai: AISettings = AISettings(), look: LookSettings = LookSettings(),
        aiHome: AICenter.Home? = nil, profile: ProfileAI? = nil, isBehind: Bool = false,
        isLinkWindow: Bool = false,
        makeAssistant: @escaping () -> any Assistant = { DemoAssistant() }
    ) {
        let isPrivate = store.space.isPrivate
        sides = Sides(look)
        self.profile =
            profile
            ?? ProfileAI(
                shared: aiHome.map { AICore(home: $0, ai: ai, first: "only", hasRoutines: !isPrivate) }, ai: ai, motion: motion,
                isPrivate: isPrivate, makeAssistant: makeAssistant)
        ownsProfile = profile == nil
        self.isBehind = isBehind
        self.isLinkWindow = isLinkWindow
        self.store = store
        extensions = ExtensionsModel(engine: store.space.engine.extensions, all: store.space.extensions)
        self.motion = motion
        self.ai = ai
        self.look = look
        if store.tabs.tabs.isEmpty { store.openNewTab(from: .keyboard) }
        lastID = store.tabs.activeID
        // Weak: a page that still loads can keep the store for a moment longer than its window.
        store.viewChanged = { [weak self] in
            guard let self else { return }
            tabCameIntoView()
            media.viewChanged()
            pageMayHang()
            playbackMayTell()
        }
        store.makeOwnPage = { [weak self] url in
            guard let self else { return nil }
            return ReplayAddress.chat(in: url).map { ReplayTab(of: $0, in: self) } ?? SettingsTab(in: self)
        }
        store.tookOwnPage = { [weak self] in if let self { $0.move(to: self) } }
        store.playbackChanged = { [weak self] in self?.playbackMayTell() }
        store.didHold = { [weak self] in self?.tellHeld($0) }
        store.didHang = { [weak self] in self?.pageMayHang() }
        store.didClose = { [weak self] in
            guard let self else { return }
            chats?.core?.didClose($0)
            chats?.detach($0)
            endQuestions(of: $0)
            endOffer(for: $0)
            space.quickLinks.closed($0)
            media.forget($0)
            endMacros(of: $0)
        }
        store.mediaChanged = { [weak self] in self?.media.changed($0) }
        store.askToShare = { [weak self] in self?.ask($0, $1) }
        store.deviceLost = { [weak self] in self?.deviceLost($0, $1, now: $2) }
        store.didGiveAway = { [weak self] in
            guard let self else { return }
            media.forget($0)
            endQuestions(of: $0)
            endOffer(for: $0)
        }
        store.selectionMenu = { [weak self] in self.map { $0.selectionMenu() + $0.translationMenu() } ?? [] }
        store.pageMenu = { [weak self] in self.map { $0.pageMenu() + $0.macroMenu() } ?? [] }
        if isLinkWindow {
            store.sendsOut = { [weak self] in if let self { windows?.sendOut($0, of: self, $1) } }
        }
        store.keepsBehind = { [weak self] tab in self?.center?.hands.chat(using: tab) != nil }
        store.arrived = { [weak self] tab, page, isNew in
            guard let self, let url = page.url, center?.hands.chat(using: tab) == nil, !leadsToSettings(tab, url) else { return }
            space.quickLinks.arrived(url, title: page.title, in: tab, isNew: isNew, besides: space.search.engine)
        }
        store.finished = { [weak self] tab, page in
            if let self, let link = space.quickLinks.finished(page.url, in: tab) { checkQuickLink(link, page.engine) }
        }
        store.didOpen = { [weak self] in self?.center?.hands.pageOpened($0, from: $1) }
        store.takesElsewhere = { [weak self] tab, url in
            guard let self else { return false }
            return windows?.takesHome(
                url, from: self, page: self.store.tabs[tab]?.url,
                opensHere: { [weak self] in self?.store.open(url, opener: tab, from: .pointer) }) == true
        }
        store.placesForLink = { [weak self] in
            guard let self, let windows, !space.isPrivate else { return [] }
            return windows.otherProfiles(than: space).map { profile in
                (
                    say("Open Link in \(profile.displayName)"),
                    { [weak self] in if let self { windows.open($0, in: profile.id, from: self) } }
                )
            }
        }
        followPeek()
        followMacros()
        store.askPermission = { [weak self] in await self?.ask($0, $1, $2) }
        store.passwordEvent = { [weak self] in self?.take($1, of: $0) }
        store.needsPage = { [weak self] id in
            guard let self else { return false }
            return chats?.model(of: id)?.isRunning == true || chats?.presences[id] != nil || center?.hands.chat(using: id) != nil
                || macroDesk.runs.contains { $0.tab == id || $0.home == id }
        }
        space.downloads.began.listen(self) { [unowned self] in stage?.arrange(motion.panelSpring()) }
        space.downloads.ended.listen(self) { [unowned self] in downloadEnded() }
        space.downloads.asked.listen(self) { [unowned self] in downloadAsks() }
        store.openBeside = { [weak self] in self?.openBeside($0, $1) }
        store.splitChanged = { [weak self] origin in
            guard let self else { return }
            // Without "self" it is the one given to init, and the store would hold itself for good.
            self.store.wakeActive()
            media.viewChanged()
            stage?.arrange(motion.layerSpring(.makeRoom, from: origin))
        }
        extensions.didChange = { [weak self] in self?.stage?.arrange(nil) }
        extensions.panelChanged = { [weak self] in self?.extensionPanelChanged($0) }
        followExtensions()
        look.didChangeTabs.listen(self) { [unowned self] in
            isPeeking = false
            stage?.arrange(motion.layerSpring(.tabLayout))
        }
        look.glide = { [weak self] change in if let self { list.glide(self, change) } else { change() } }
        look.didChangeSides.listen(self) { [unowned self] in
            let next = Sides(look)
            guard next != sides else { return }
            sides = next
            if isSidebarOpen {
                isPeeking = false
                if sidebarFloats { sidebarFloats = false }
            }
            stage?.arrange(nil)
        }
        look.didChangeFrame.listen(self) { [unowned self] in
            if isSidebarOpen { isPeeking = false }
            stage?.arrange(motion.layerSpring(.tabLayout))
        }
        look.didChangeEarlier.listen(self) { [unowned self] in tidyUp() }
        guard !isBehind else { return }
        tidyUp()
        startSleeping()
        self.profile.join(self)
    }

    /// The window closes. Nothing may keep a page or a question alive.
    /// - Parameter keepsUnsent: What waits in the inputs goes back to its chats, unless it is kept elsewhere.
    func shutDown(keepsUnsent: Bool = true) {
        tidy.work?.cancel()
        tidying?.cancel()
        sleeping?.cancel()
        pressure?.cancel()
        for question in questions { question.answer(false) }
        questions = []
        for asked in shareQuestions { asked.question.answer(.no) }
        shareQuestions = []
        endMacros()
        if !isBehind { profile.leave(self, keepsUnsent: keepsUnsent) }
        if ownsProfile { endingAI = Task { await profile.end() } }
        media.shutDown()
        store.shutDown()
    }

    // MARK: The tab in view

    var tab: TabModel? { store.active }
    var view: TabPlace.View { tab?.place.view ?? .start }
    /// What the AI panel shows. Everything about it is in `ShellModel+Panel`.
    var panel = PanelContent.page
    /// The page of an extension is in the panel, and not AI. Everything about it is in `ShellModel+Extensions`.
    var isExtensionInFront = false
    /// What AI showed in the panel before an extension took its place.
    @ObservationIgnored var beneathExtension: PanelContent?
    /// What the list of tasks lies over.
    @ObservationIgnored var beneathList = PanelContent.page
    /// What is typed for tasks that have no tab of the person, and for a new one from the list.
    @ObservationIgnored var taskInputs: [ChatID: InputModel] = [:]
    @ObservationIgnored let listInput = InputModel(includesPage: false)
    let taskSearch = TaskSearch()
    /// Where the pointer was when it last chose a row, or when the keys did.
    @ObservationIgnored var pointerAtRest = CGPoint.zero
    /// Where the pointer is on the screen. A test has its own.
    @ObservationIgnored var pointerPlace: () -> CGPoint = { NSEvent.mouseLocation }
    /// The task in the list that the pointer rests on.
    var hoveredTask: ChatID?
    /// The task whose pages are shown beside each other.
    var allPages: ChatID?
    /// The page the person looks at has text that was not sent, and they want to close it.
    var peekAsks = false
    @ObservationIgnored private(set) lazy var presses = PressWatch(shell: self)
    /// The ones that are there. The page in view may be among them, and then it is not in its usual place.
    var pagesTogether: [TabID] = []

    /// What the transcript keeps clear of at its bottom: the input, the messages that wait and the live picture. Set by the stage.
    var bottomHeight: CGFloat = 0
    /// How each chat is read in this window.
    @ObservationIgnored private var readings: [ChatID: Reading] = [:]
    /// Messages on their way into the chat.
    let flights = Flights()

    func reading(of chat: ChatModel) -> Reading {
        if let known = readings[chat.id], known.chat === chat { return known }
        let new = Reading(chat: chat, motion: motion)
        readings[chat.id] = new
        return new
    }
    func forgetReading(of chat: ChatID?) { if let chat { readings[chat] = nil } else { readings = [:] } }

    func layout(in window: CGSize) -> ShellLayout {
        if isLinkWindow {
            var layout = ShellLayout(
                window: window, isSidebarOpen: false, toolbarButtons: 0, hasSidebarButton: false, isAssistantOpen: false,
                hasAssistant: false, view: view, hasPage: tab?.page != nil, isFullScreen: isFullScreen)
            layout.tailWidth = LinkWindowTail.width(self)
            return layout
        }
        var layout = ShellLayout(
            window: window, tabs: look.tabs, isSidebarOpen: isSidebarOpen, isSidebarPeeking: isPeeking, side: look.side,
            sidebarWidth: sides.sidebar, tabSize: look.tabSize, toolbarButtons: toolbarButtons.count + letters,
            hasSidebarButton: look.toolbar.contains(.sidebar), isAssistantOpen: isAssistantOpen, isListOpen: isListOpen,
            assistantWidth: sides.panel,
            signWidth: sign.width, hasAssistant: ai.isOn(.chat), view: view, hasPage: tab?.page != nil,
            isFullScreen: isFullScreen,
            extensionCount: extensions.places, isExtensionOpen: isExtensionOpen, hasProfileRow: hasProfileRow)
        layout.isCustomizing = customizer.isOpen && view == .start
        layout.hasCards = heldSplit != nil || splitInView(in: layout.page.size) != nil
        layout.split = view == .page ? heldSplit ?? splitInView(in: layout.page.size) : nil
        if layout.split != nil {
            // Each page has its own.
            layout.paneButtons = pageButtons
            layout.toolbarButtons = windowButtons.count + letters
            layout.activePane = store.tabs.activeID
        }
        layout.playerHeight = layout.isSidebarShown && !media.isPanelOpen ? media.closedHeight : 0
        layout.endButtons = endButtons
        layout.tabBadgeWidth = tabBadgeWidth
        layout.hasMediaButton = !media.rows.isEmpty && !layout.isSidebarOpen
        return layout
    }

    /// The buttons before the address bar. The one for the sidebar has its own place.
    var toolbarButtons: [ToolbarButton] { ToolbarButton.allCases.filter { $0 != .sidebar && look.toolbar.contains($0) } }
    /// Those that belong to one page. Side by side each page has them in its own bar.
    var pageButtons: [ToolbarButton] { toolbarButtons.filter(PaneBar.ofPage.contains) }
    var windowButtons: [ToolbarButton] { toolbarButtons.filter { !PaneBar.ofPage.contains($0) } }

    /// Downloads and updates, when there is something to show.
    var endButtons: Int {
        [space.downloads.isUsed, windows?.updates.readyVersion != nil].count { $0 }
    }

    /// How many places the profiles take there, or the sign of a private window, which has a word too.
    var letters: Int {
        look.tabs == .horizontal ? 0 : space.isPrivate ? SpaceBadge.privatePlaces : toolbarProfiles.count
    }

    /// A download or an update shows its button at any time, also when nothing else moves.
    func makeRoomForButtons() { stage?.arrange(motion.layerSpring(.makeRoom)) }

    // MARK: Earlier

    /// Unused tabs go to Earlier at the start, once an hour, and when the choice in Settings changes.
    private func tidyUp() {
        store.suggests = look.suggestsGroups
        Task { await store.sweep(days: look.earlierDays) }
        tidying?.cancel()
        tidying = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(3600), tolerance: .seconds(300))
                guard !Task.isCancelled, let self else { return }
                await store.sweep(days: look.earlierDays)
            }
        }
    }
    @ObservationIgnored private var tidying: Task<Void, Never>?
    @ObservationIgnored private var sleeping: Task<Void, Never>?

    /// Looks once a minute for tabs that may sleep, and at once when macOS runs out of memory.
    private func startSleeping() {
        // An engine with a clock of its own has to know before the first minute is over.
        Task { await store.sleepUnused(look.memorySaving) }
        sleeping = Task { [weak self] in
            while !Task.isCancelled {
                // On a battery that has to last, less often and together with whatever else wakes the Mac.
                let isSaving = ProcessInfo.processInfo.isLowPowerModeEnabled
                try? await Task.sleep(for: .seconds(isSaving ? 300 : 60), tolerance: .seconds(isSaving ? 120 : 20))
                guard !Task.isCancelled, let self else { return }
                await store.sleepUnused(look.memorySaving)
                tidyNewTabs()
                await center?.memory.tidyIfDue()
                if let id = store.tabs.activeID { store.rememberState(of: id) }
            }
        }
        let source = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                guard let self, let event = self.pressure?.data else { return }
                Task { await self.store.sleepUnused(self.look.memorySaving, event.contains(.critical) ? .critical : .short) }
            }
        }
        source.activate()
        pressure = source
    }

    /// Switching tabs is instant, also halfway through a movement. The keyboard goes where the person works next.
    private func tabCameIntoView() {
        rowsKnown = nil
        if bar.isOpen { shutBar(with: nil) }
        picker.close()
        closeSitePanel(returnsKeyboard: false)
        if find.isOpen { closeFind(returnsKeyboard: false) }
        store.wakeActive()
        // Pages side by side share one side panel.
        if let lastID, let id = store.tabs.activeID, id != lastID, store.tabs.split(of: id)?.contains(lastID) == true {
            store.models[id]?.isPanelOpen = store.models[lastID]?.isPanelOpen ?? false
        }
        lastID = store.tabs.activeID
        settlePanel(arrives: true)
        markOpenTask()
        chats?.viewChanged(in: self)
        stage?.arrange(arrival)
        center?.hands.viewChanged()
        // The view went along with AI. The keyboard stays with the person.
        if chats?.isFollowing != true, !taskSearch.isBrowsing { focusForView() }
    }

    /// Another profile comes into view in this window. Everything that is only open for a moment closes.
    func leaveView() {
        cancelHold?()
        if bar.isOpen { shutBar(with: nil) }
        picker.close()
        closeSitePanel(returnsKeyboard: false)
        isPeeking = false
    }

    func focusForView() {
        switch view {
        case .start, .chat: stage?.focusInput(selectingAll: false)
        case .page: stage?.focusPage()
        }
    }

    // MARK: Sidebar

    func toggleSidebar(from origin: ActionOrigin) {
        guard look.tabs == .vertical else { return }
        isPeeking = false
        let hides = isSidebarOpen
        change(sides: { $0.hidesSidebar = hides })
        look.setHidesSidebar(hides)
        stage?.arrange(motion.panelSpring(from: origin))
    }

    /// The hidden sidebar comes out over the page, or goes back.
    func setPeeking(_ peeks: Bool, from origin: ActionOrigin) {
        guard peeks != isPeeking, !peeks || (look.tabs == .vertical && look.hidesSidebar && !isInSetup) else { return }
        isPeeking = peeks
        stage?.arrange(motion.panelSpring(from: origin))
    }

    func resizeSidebar(to width: CGFloat) {
        // The other windows follow once the hand lets go.
        change(sides: { $0.sidebar = width })
        look.setSidebarWidth(width, saves: false)
        stage?.followHand()
    }

    /// Without a mouse: a step at a time.
    func stepSidebar(by distance: CGFloat) {
        let range = ShellLayout.sidebarWidths
        finishSidebar(at: min(max(sides.sidebar + distance, range.lowerBound), range.upperBound))
        announce(say("Sidebar \(Int(sides.sidebar)) points wide"))
    }

    func finishSidebar(at width: CGFloat? = nil) {
        let next = width ?? sides.sidebar
        change(sides: { $0.sidebar = next })
        look.setSidebarWidth(next)
        if width == nil { stage?.finishResizing() } else { stage?.arrange(motion.panelSpring()) }
    }

    /// The window is closing for good, and an AI that only it had with it.
    @ObservationIgnored private(set) var endingAI: Task<Void, Never>?

    // MARK: AI switches

    /// AI was turned on or off, or one of its parts.
    func aiChanged() {
        stage?.arrange(motion.panelSpring())
        bar.rowsAtRest = [:]
        rowsKnown = nil
        lookAgain()
        didChangeAI()
    }

    /// AI chat was turned off, so nothing of it stays in the window.
    func removeChats() {
        for model in store.models.values {
            let wasChat = model.place.view == .chat
            model.place.removeChat()
            model.isPanelOpen = false
            if wasChat { model.input.clear() }
        }
        forgetPanel()
    }

    // MARK: Side panel

    /// The button at the top right and Cmd+E. On a page it opens the panel, elsewhere the chat is already
    /// the main thing, so it only takes the keyboard there.
    func toggleAssistant(from origin: ActionOrigin) {
        guard chats != nil, let tab else { return }
        switch view {
        case .page: isAssistantOpen ? closePanel(from: origin) : openPanel(from: origin)
        case .chat where isListOpen, .start where isListOpen: closePanel(from: origin)
        case .chat:
            if tab.page != nil { showPage(from: origin) } else { stage?.focusInput(selectingAll: false) }
        case .start:
            tab.input.choose(tab.input.choice == .ask ? .search : .ask)
            stage?.focusInput(selectingAll: false)
        }
    }

    // MARK: Chat and page

    var isWindowVisible: Bool { stage?.isWindowVisible ?? false }

    var allowsSwitch: Bool {
        AttentionGuard(
            hasDraft: !(input?.text.isEmpty ?? true) || bar.isOpen,
            isSelectingText: stage?.isSelectingTranscript ?? false,
            isScrolledBack: view == .chat && chat.map { reading(of: $0).isScrolledBack } == true
        ).allowsSwitch
    }

    /// A page is loading behind the transcript.
    func didAddPage(to id: TabID) {
        if id == store.tabs.activeID { stage?.arrange(nil) }
    }

    /// AI wants to show its page. It never takes the transcript away from someone who is using it: then the
    /// Show page button is there instead.
    func showPageForAI(in id: TabID) {
        guard let model = store.models[id], model.page != nil else { return }
        if id != store.tabs.activeID {
            model.place.show(.page)
            model.isPanelOpen = true
        } else if allowsSwitch {
            showPage(from: .pointer)
        } else if !model.isPageWaiting {
            model.isPageWaiting = true
            AccessibilityNotification.Announcement(say("Page ready")).post()
        }
    }

    /// Only the icon of a button fits beside the name of the chat.
    var isChatNarrow: Bool { layout(in: CGSize(width: windowWidth, height: 0)).card.width < 560 }

    func showPage(from origin: ActionOrigin) {
        guard let tab, tab.page != nil, view == .chat else { return }
        tab.isPanelOpen = true
        bringAIForward()
        show(.page, from: origin)
    }

    func showFullChat(from origin: ActionOrigin) {
        guard canShowFullChat else { return }
        guard panel == .page, !isShowingTask else { return openInFull(from: origin) }
        show(.chat, from: origin)
        stage?.focusInput(selectingAll: false)
    }

    private func show(_ view: TabPlace.View, from origin: ActionOrigin) {
        tab?.place.show(view)
        stage?.arrange(motion.edgeSpring(from: origin))
    }

    /// Brings back an earlier chat, in this tab or in the one that still has it.
    /// - Parameter here: It goes on with the page in view. Otherwise a page of the person stays as it is, and the chat
    ///   only comes beside it.
    func openChat(_ id: ChatID, here: Bool = false, from origin: ActionOrigin) {
        guard let chats, let tab else { return }
        if view == .page, !here { return openTask(id, from: origin) }
        if view != .page { return openInFull(id, from: origin) }
        // The page in view goes on with it.
        chats.attach(tab.id, to: id)
        chats.core?.open(id)
        tab.input.clear()
        chats.returnUnsent(of: id, to: tab.input)
        stage?.arrange(motion.panelSpring(from: origin))
        stage?.focusInput(selectingAll: false)
    }

    /// After a restart, with what was typed there.
    func returnToChat(_ id: ChatID, in tab: TabModel) {
        chats?.attach(tab.id, to: id)
        chats?.core?.open(id)
        if tab.place.view == .start { tab.place.startChat() }
        stage?.arrange(nil)
    }

    func beginChat(in tab: TabModel) {
        store.removePage(of: tab.id)
        tab.place.startChat()
        stage?.arrange(motion.layerSpring(.send))
    }

    /// A page the person picked in the chat opens beside it.
    func openFromChat(_ url: URL) {
        guard let chats, let tab, let chat else { return }
        if showInPaper(url) { return }
        if tab.place.isFromChat, tab.page == nil {
            store.load(url, in: tab.id)
            tab.place.addPage()
            stage?.arrange(nil)
            // One turn later, so the page's place beside the chat is where the movement begins.
            Task { showPage(from: .pointer) }
        } else {
            let id = store.open(url, activate: false, opener: tab.id, from: .pointer)
            store.models[id]?.isPanelOpen = true
            chats.attach(id, to: chat.id)
            store.select(id, from: .pointer)
        }
    }

    /// An answer about a PDF leads to its page in the tab where it is open already.
    private func showInPaper(_ url: URL) -> Bool {
        let ids = [store.activeID].compactMap { $0 } + store.tabs.tabs.map(\.id)
        for id in ids {
            guard let page = store.models[id]?.page?.engine as? any PaperPage & PageActions, let document = page.documentURL,
                let number = PaperReader.page(in: url, of: document)
            else { continue }
            page.showPaper(page: number)
            if id != store.activeID { store.select(id, from: .pointer) } else if view != .page { showPage(from: .pointer) }
            return true
        }
        return false
    }

    func newChat() {
        guard let chats, let tab else { return }
        switch view {
        case .page:
            if isShowingTask {
                // A chat of the person's own never begins beside the page of a task.
                guard ownPage != nil else { return beginInNewTab() }
                showOwnPage(keepsPanel: false, from: .keyboard)
            }
            if view == .page, let id = store.activeID { chats.release(id) }
            showPagePanel(from: .keyboard)
            arrangePanel(from: .keyboard)
        case .chat where !tab.place.isFromChat: chats.detach(tab.id)
        case .start, .chat: return beginInNewTab()
        }
        beginToAsk()
    }

    private func beginInNewTab() {
        store.openNewTab(from: .keyboard)
        beginToAsk()
    }

    private func beginToAsk() {
        tab?.input.choose(.ask)
        stage?.focusInput(selectingAll: false)
    }

    // MARK: The input of a tab

    func links(for text: String) -> [QuickLinkMatch] {
        space.quickLinks.book.matches(text, on: view == .page ? store.activePage?.url : nil)
    }

    func destinations(for text: String) -> [Destination] {
        EnterRouting.destinations(
            for: text, frequentSites: space.library.frequentSites, allowsAI: ai.isOn(.chat), engine: space.search.engine,
            link: links(for: text).first { $0.isSure })
    }

    /// Where Enter goes from the new tab right now. Nil while there is nothing to send.
    var inputDestination: Destination? {
        guard let input else { return nil }
        // Files and a skill can be sent without a word.
        if input.text.isEmpty, !input.drafts.isEmpty || input.skill != nil { return .ask("") }
        // Tabs, files and skills go to AI only, so with one of them Return always asks.
        let isForAI = !input.sharedTabs.isEmpty || !input.drafts.isEmpty || input.skill != nil
        return InputModel.current(in: destinations(for: input.text), choice: isForAI ? .ask : input.choice)
    }

    /// - Parameter inOtherWay: While AI works, not as Return does it but the other way: now, or when AI is done.
    func submitInput(inOtherWay isOther: Bool = false) {
        guard let tab else { return }
        if view == .start {
            // Without a chosen row, Return is about the text alone and waits for nothing.
            if tab.input.row != nil || startSearch.hasKeysWaiting, !startSearch.isReady {
                return startSearch.whenReady { [weak self] in self?.submitInput() }
            }
            if let row = markedRow, startSearch.isReady { return run(row.action, from: .keyboard) }
            if let destination = inputDestination { take(destination, from: .keyboard) }
        } else {
            // What is typed while AI asks something is the answer, unless it is to wait.
            let waits = chat?.needsAnswer == true ? isOther && !look.sendsWhenDone : isOther != look.sendsWhenDone
            ask(input?.text ?? "", waits: waits && chat?.isRunning == true)
        }
    }

    /// - Parameter tabs: What the question comes with, besides the tabs picked in the input.
    /// - Parameter waits: While AI works, the question waits until it is done.
    func ask(
        _ text: String, sharing tabs: [TabID] = [], with drafts: [Draft] = [], includesPage: Bool = true, waits: Bool = false,
        about page: URL? = nil,
        following skill: SkillItem? = nil, from words: CGPoint? = nil
    ) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let chats, let tab, let input else { return }
        if input.editing != nil { return saveMessage() }
        let skill = skill ?? input.skill
        guard !text.isEmpty || skill != nil || !input.drafts.isEmpty || !drafts.isEmpty else { return }
        picker.close()
        let place = skill.flatMap(place(of:))
        if let skill, case .unclear(let services) = place {
            return findPlace(of: skill, among: services) { [weak self] in
                self?.ask(
                    text, sharing: tabs, with: drafts, includesPage: includesPage, waits: waits, about: page, following: skill,
                    from: words)
            }
        }
        if let skill, case .asks(let need) = place {
            return findPlace(of: skill, among: need.services, for: need) { [weak self] in
                self?.ask(
                    text, sharing: tabs, with: drafts, includesPage: includesPage, waits: waits, about: page, following: skill,
                    from: words)
            }
        }
        if case .missing(let names) = place {
            return notify(
                Notice(text: say("This skill needs \(say(all: names)). You can set that up in the Gallery")))
        }
        var picked = Set(input.sharedTabs + tabs)
        if pageIsForAI, includesPage, input.includesPage, chats.core != nil { picked.insert(tab.id) }
        // One that is for a site works there, and the page in view has no part in it.
        if place != nil, !input.sharedTabs.contains(tab.id) { picked.remove(tab.id) }
        var question = Question(text: text, waits: waits)
        switch place {
        case .tab(let id):
            picked.remove(id)
            // The task begins with the first one.
            question.tabs = [id]
        case .opens(let url): question.opens = url
        case .all(let ids, let url):
            picked.subtract(ids)
            (question.tabs, question.opens) = (ids, url)
        case .uses(let routes):
            picked.subtract(routes.tabs)
            (question.tabs, question.opens, question.routes) = (routes.tabs, routes.opens, routes)
        case .unclear, .closed, .asks, .missing: break
        case nil: question.opens = page
        }
        question.tabs += store.tabs.all.map(\.id).filter(picked.contains)
        if let skill { skills?.used(skill.id, in: profile.id) }
        question.drafts = input.drafts + drafts
        question.ai = input.ai
        question.mode = input.mode
        question.fullAccess = input.fullAccessSites
        question.connectors = input.connectors ?? usualConnectors
        question.skill = skill
        // What was typed goes into the chat as one thing. What a button asks only appears there.
        stage?.willSend()
        if input.text.trimmingCharacters(in: .whitespacesAndNewlines) == text {
            stage?.sendTyped(text)
        } else if let words {
            stage?.sendCommand(text, from: words)
        }
        input.clear()
        if view == .page, isListOpen, !isShowingTask { return askNew(question, beside: tab) }
        if view == .page, panel != .page { return askTask(question) }
        if view == .start {
            chats.detach(tab.id)
            chats.ask(question, in: tab.id)
            beginChat(in: tab)
        } else {
            chats.ask(question, in: tab.id)
        }
    }

    /// What the person takes from a card becomes their message. It is no answer to anything Selancar asks, so it waits then.
    func choose(_ answer: String, in card: AnswerCard, of id: ChatID, from place: CGRect) {
        guard let core = chats?.core else { return }
        let isWorking = chats?.models[id]?.isRunning == true
        stage?.willSend()
        if !isWorking { stage?.sendFromCard(answer, from: place) }
        core.ask(
            Question(text: answer, waits: isWorking, card: card.id), in: tab.flatMap { chats?.owners[$0.id] == id ? $0.id : nil },
            of: id, from: self)
    }

    /// A button of a card that was put together. It is an answer to AI and nothing else.
    func press(_ button: Int, in card: ComposedCard, of id: ChatID, seen changes: Int, entered: [String: [String]]) async -> Bool
    {
        guard let core = chats?.core else { return false }
        stage?.willSend()
        let place = tab.flatMap { chats?.owners[$0.id] == id ? $0.id : nil }
        guard let problem = await core.press(button, in: card.id, of: id, seen: changes, entered: entered, tab: place, self)
        else {
            return true
        }
        notify(Notice(text: problem))
        return false
    }

    /// Escape steps back one thing at a time.
    func escapeInput() {
        guard let tab else { return }
        if isListOpen, view != .chat || !listStays { return closeList(from: .keyboard) }
        if let input, input.editing != nil {
            input.endEditing()
            stage?.focusInput(selectingAll: false)
            return
        }
        if input?.placeQuestion != nil { return answerPlace(nil) }
        if let chat, chat.isRunning, view != .start { return stopAnswer() }
        switch view {
        case .start:
            if !tab.input.text.isEmpty {
                tab.input.clear()
            } else if store.tabs.tabs.count > 1, tab.place.forward == nil {
                store.cancelNewTab(tab.id)
            }
        case .chat: break
        case .page: toggleAssistant(from: .keyboard)
        }
    }

    func stopAnswer() { if let chat { chats?.stop(chat.id) } }

    // MARK: Command bar

    func openBar(_ mode: CommandBarMode, from origin: ActionOrigin) {
        // The same shortcut again closes it, a different one changes what it is for.
        if bar.isOpen, bar.mode == mode { return closeBar(from: origin) }
        if mode == .address, view == .start { stage?.focusInput(selectingAll: true); return }
        closeSitePanel(returnsKeyboard: false)
        if !bar.isOpen { stage?.releaseFocus() }
        let address = ShownAddress(view == .page && mode == .address ? store.activePage?.url : nil)
        // From rest it changes places with `AddressBarView` in one step, before anything moves.
        bar.prepare(mode, address: address)
        bar.search.show(bar.rowsAtRest[mode] ?? [])
        bar.isOpen = true
        bar.handOver()
        bar.edited = { [weak self] in self?.barEdited() }
        rowsKnown = nil
        lookForBar()
        bar.show(barDestination)
        withAnimation(origin == .keyboard ? nil : motion.morph(.commandBar)) { bar.progress = 1 }
    }

    func closeBar(from origin: ActionOrigin) {
        guard bar.isOpen else { return }
        shutBar(with: origin == .keyboard ? nil : motion.morph(.commandBar))
        focusForView()
    }

    private func shutBar(with animation: Animation?) {
        bar.search.stop()
        suggestions.stop()
        // The name of the site is back in one step and glides to its place, while the surface becomes small.
        bar.isOpen = false
        bar.handOver()
        withAnimation(animation) { bar.progress = 0 }
        bar.rest()
        stage?.lookForPointer()
    }

    /// The text of the bar is another one.
    private func barEdited() {
        bar.show(barDestination)
        lookForBar()
    }

    /// Arrow keys are about the rows for what is typed now. Tab is not, but it keeps its place among them.
    func pressInBar(_ key: KeyEquivalent) {
        pointerAtRest = pointerPlace()
        let isTab = key == .tab || key == .backTab, step = key == .backTab ? -1 : 1
        if isTab, !bar.search.hasKeysWaiting { return bar.cycle(destinations(for: bar.whole), by: step) }
        bar.search.whenReady { [weak self] in
            guard let self else { return }
            switch key {
            case .tab, .backTab: bar.cycle(destinations(for: bar.whole), by: step)
            case .upArrow: bar.moveSelection(by: -1, count: barItems.count, from: barItems.home(bar.kind))
            default: bar.moveSelection(by: 1, count: barItems.count, from: barItems.home(bar.kind))
            }
        }
    }

    var barDestination: Destination? { InputModel.current(in: destinations(for: bar.whole), choice: bar.choice) }

    func submitBar(from origin: ActionOrigin) {
        // Without a chosen row, Return is about the text alone and waits for nothing.
        if bar.selection != nil || bar.search.hasKeysWaiting, !bar.search.isReady {
            return bar.search.whenReady { [weak self] in self?.submitBar(from: origin) }
        }
        if let row = markedRow, bar.search.isReady {
            run(row.action, from: origin)
        } else if let destination = barDestination {
            take(destination, from: origin)
        }
    }

    /// What the first row says, also before the rows are found: an address that is open in a tab leads to that tab.
    private func take(_ destination: Destination, from origin: ActionOrigin) {
        if case .open(let url) = destination,
            let open = CommandBar.tab(
                showing: url, in: store.tabs.tabs, active: store.tabs.activeID, recent: store.recentIDs)
        {
            return run(.switchTo(open.id), from: origin)
        }
        go(to: destination, from: origin)
    }

    /// The row that Return opens, in the list that is open: the one the arrow keys or the pointer chose, or else the one for
    /// what the button says. The list marks it, and Return asks here too, so the mark is never wrong. Nil when Return does
    /// something that is no row.
    var markedIndex: Int? {
        let rows = bar.isOpen ? barItems : inputRows
        let chosen = bar.isOpen ? bar.selection : input?.row
        if let chosen, rows.indices.contains(chosen) { return chosen }
        return rows.home(bar.isOpen ? bar.kind : inputKind)
    }

    private var markedRow: CommandBarItem? {
        markedIndex.map { (bar.isOpen ? barItems : inputRows)[$0] }
    }

    /// The pointer moved onto a row or away from it. The mark goes along, and Return with it: there is only one.
    func point(at item: CommandBarItem, isInside: Bool) {
        let isBar = bar.isOpen, rows = isBar ? barItems : inputRows
        guard let index = rows.firstIndex(where: { $0.id == item.id }) else { return }
        let now = isBar ? bar.selection : tab?.input.row
        // The first row of the command window is chosen without anything else.
        let rest = isBar && bar.mode == .commands ? 0 : nil
        let next = isInside ? index : now == index ? rest : now
        guard now != next else { return }
        if isBar { bar.pointed(at: next) } else { tab?.input.row = next }
    }

    func run(_ action: CommandBarItem.Action, from origin: ActionOrigin) {
        switch action {
        case .go(let destination): go(to: destination, from: origin)
        case .openPage(let url): load(url, from: origin)
        case .switchTo(let id):
            closeBar(from: origin)
            // The new tab was only used to find the other one.
            let used = view == .start && tab?.page == nil ? tab?.id : nil
            store.select(id, from: origin)
            if let used { store.close(used, from: origin) }
        case .useSkill(let skill):
            closeBar(from: origin)
            use(skill, from: origin)
        case .pressExtension(let id):
            closeBar(from: origin)
            extensions.press(id)
        case .runMacro(let id):
            closeBar(from: origin)
            if let macro = macros[id] { runMacro(macro) }
        case .makeRoutine(let text):
            closeBar(from: origin)
            if view == .start { tab?.input.clear() }
            makeRoutine(from: text)
        case .openChat(let id):
            closeBar(from: origin)
            openChat(id, from: origin)
        case .run(let command):
            // A command that opens the bar again must not find it open.
            closeBar(from: origin)
            if view == .start { tab?.input.clear() }
            usage.use(command)
            if !space.isPrivate { Preferences.save(usage, "usage") }
            perform(command, from: origin)
        case .moveToGroup(let id):
            closeBar(from: origin)
            let ids = chosenTabs
            store.arrange(from: origin) { $0.add(ids, to: id) }
        case .openSettings(let place):
            closeBar(from: origin)
            openSettings(place)
        case .addQuickLink(let link):
            closeBar(from: origin)
            answerQuickLink(link, adds: true)
        case .askAbout(let match, let question):
            closeBar(from: origin)
            tab?.input.clear()
            if view == .page { showPagePanel(from: .pointer) }
            ask(question, includesPage: false, about: match.url)
        case .searchWith(let engine):
            closeBar(from: origin)
            useSearchEngine(engine.id)
        case .switchProfile(let id):
            closeBar(from: origin)
            windows?.show(id, from: origin)
        }
    }

    private func go(to destination: Destination, from origin: ActionOrigin) {
        switch destination {
        case .open(let url):
            if let id = tab?.id { space.quickLinks.wasTyped(url, in: id) }
            load(url, from: origin)
        case .search(_, let url): load(url, from: origin)
        case .link(let match):
            if let id = tab?.id { space.quickLinks.isOpening(match, in: id) }
            load(match.url, from: origin)
        case .ask(let question):
            // The words leave the box and become the bubble, and the box fades around them.
            let words = bar.isOpen && bar.mode == .commands ? stage?.wordsInCommands : nil
            if words != nil {
                bar.hasSent = true
                shutBar(with: motion.fade)
                focusForView()
                announce(say("Sent to AI"))
            } else {
                closeBar(from: origin)
            }
            if view == .page { showPagePanel(from: .pointer) }
            ask(question, from: words)
        }
    }

    /// A site of the new tab.
    func openSite(_ url: URL) { load(url, from: .pointer) }

    /// - Parameter staysHere: The person said so, although the site has another profile.
    private func load(_ url: URL, staysHere: Bool = false, from origin: ActionOrigin) {
        guard let tab else { return }
        let page = view == .page ? tab.page?.url : nil
        if !staysHere, let windows,
            windows.takesHome(
                url, from: self, page: page,
                opensHere: { [weak self] in self?.load(url, staysHere: true, from: .pointer) })
        {
            return tab.input.clear()
        }
        let begins = view == .start
        let isCommand = bar.isOpen && bar.mode == .commands
        if begins {
            chats?.detach(tab.id)
            tab.isPanelOpen = false
        }
        tab.page?.engine.personLeads()
        store.load(url, in: tab.id, fresh: begins)
        if view == .chat { tab.isPanelOpen = true }
        tab.place.openPage()
        tab.input.clear()
        // Nothing travels: the box is gone, and the address bar says where it goes, in the same picture.
        if begins, let page = tab.page { stage?.keepGround(until: page) }
        stage?.arrange(nil)
        // An address is typed where it is shown, and that box becomes the bar again.
        if bar.isOpen { shutBar(with: isCommand || origin == .keyboard ? nil : motion.morph(.commandBar)) }
        if isCommand { announce(say("Opening \(url.siteName)")) }
        stage?.focusPage()
    }

    // MARK: Back and forward

    /// In a split view these are for the page alone. The others stay where they are.
    var canGoBack: Bool {
        guard !isInSplit, let tab, let back = tab.place.back else { return view == .page && store.activePage?.canGoBack == true }
        return back != .chat || chats != nil || tab.page?.canGoBack == true
    }

    var canGoForward: Bool {
        (view == .page && store.activePage?.canGoForward == true) || (!isInSplit && tab?.place.forward != nil)
    }

    private func goBack(from origin: ActionOrigin) {
        if view == .page, let page = store.activePage, page.canGoBack { return store.goBack(page) }
        if !isInSplit, let place = tab?.place.back { step(to: place, from: origin) }
    }

    private func goForward(from origin: ActionOrigin) {
        if view == .page, let page = store.activePage, page.canGoForward { return store.goForward(page) }
        if !isInSplit, let place = tab?.place.forward { step(to: place, from: origin) }
    }

    private func step(to next: TabPlace.View, from origin: ActionOrigin) {
        guard let tab else { return }
        let old = view
        if old == .chat, next == .page {
            tab.isPanelOpen = true
            bringAIForward()
        }
        tab.place.show(next)
        // Between the input and a page there is nothing to carry over, so it switches at once.
        let spring: LayerSpring? =
            switch Set([old, next]) {
            case [.start, .page]: nil
            case [.page, .chat]: motion.edgeSpring(from: origin)
            default: motion.layerSpring(.send, from: origin)
            }
        stage?.arrange(spring)
        focusForView()
    }

    // MARK: Commands

    /// Setup covers the window. Browser shortcuts must not change what is behind it.
    @ObservationIgnored var isInSetup = false

    /// The shortcut the person has for it, as macOS writes it.
    func keys(_ command: BrowserCommand) -> String? { look.shortcuts[command]?.label }

    func isAvailable(_ command: BrowserCommand) -> Bool {
        if isInSetup { return command == .settings }
        // Themes and macros need no AI, and a routine that only runs a macro has nothing to do with it either.
        let staysWithoutAI = command == .showGallery || [.showRoutines, .newRoutine].contains(command) && hasRoutines
        if let feature = command.feature, !ai.isOn(feature), !staysWithoutAI { return false }
        if let isAvailable = isAvailableForLink(command) { return isAvailable }
        if let isAvailable = isAvailableInPeek(command) { return isAvailable }
        let page = view == .page ? store.activePage : nil
        // It has a search of its own, and is no page that can be copied, printed or kept.
        if page?.url?.isOwnPage == true {
            switch command {
            case .find: return page?.url?.isReplay == false
            case .reload, .copyAddress, .toggleApp, .findNext, .findPrevious, .printPage, .sharePage, .takePicture, .showSite:
                return false
            default: break
            }
        }
        return switch command {
        case .closeTab: tab != nil
        case .togglePin: tab?.page != nil
        case .reload: page != nil
        case .copyAddress: page?.url != nil
        case .makeQuickLink: canMakeQuickLink
        case .showMacros: canUseMacros
        case .recordMacro: canRecord
        case .newMacro: !space.isPrivate
        case .back: canGoBack
        case .forward: canGoForward
        case .reopenTab: store.tabs.canReopen
        case .toggleSidebar: look.tabs == .vertical
        case .toggleFullChat: view == .chat ? fullChatPage != nil : canShowFullChat
        case .stopAnswer: chat?.isRunning == true
        case .showRoutines, .newRoutine: hasRoutines
        case .routineFromChat: hasRoutines && canMakeRoutineOfChat
        case .showSkills, .newSkill: skills != nil
        case .customize: !space.look.isFixed
        case .standardLook: !space.look.isFixed && !space.look.isOriginal
        case .skillFromChat: canMakeSkillOfChat
        case .showGallery: true
        case .showPlayer: !media.rows.isEmpty
        case .readerView: canRead
        case .translatePage: canTranslate
        case .explainSelection, .rewriteSelection: canUseSelection
        case .closeOtherTabs: !otherTabs.isEmpty
        case .nextTab, .previousTab: store.tabs.tabs.count > 1
        case .toggleApp: tab?.page?.url != nil
        case .moveTabUp, .moveTabDown: !chosenTabs.isEmpty
        case .groupTabs: chosenTabs.contains { store.tabs[$0]?.url != nil }
        case .ungroupTabs, .nameGroup, .foldGroup: chosenGroup != nil
        case .tidyTabs: canTidy
        case .splitView: pagesForSplit.count > 1
        case .separatePages: isInSplit
        case .movePageLeft: movedPage(.left) != nil
        case .movePageRight: movedPage(.right) != nil
        case .movePageUp: movedPage(.top) != nil
        case .movePageDown: movedPage(.bottom) != nil
        case .widenPage, .narrowPage, .equalPages: split != nil
        case .foldPage: store.tabs.activeID.map { split?.canFold($0) == true } ?? false
        case .unfoldPages: split?.folded.isEmpty == false
        case .sharePage: page?.url?.host() != nil
        case .find, .findNext, .findPrevious, .printPage, .takePicture: page != nil && page?.failure == nil
        case .developerTools, .openConsole, .chooseElement, .toolsRight, .toolsBottom, .toolsLeft, .toolsWindow:
            page?.engine.hasDeveloperTools == true
        case .pageSource: page?.engine.hasDeveloperTools == true && page?.failure == nil && page?.url?.host() != nil
        case .zoomIn, .zoomOut, .actualSize, .clearSiteData, .pageProblems: page?.url?.host() != nil
        case .showSite: page?.url != nil
        case .toggleBookmark: page?.url.map(History.remembers) == true
        case .moveToNewWindow: windows?.canMove(chosenTabs, from: self) == true
        case .sleepTab: !sleepable.isEmpty
        case .sleepOtherTabs: !SleepPlan.others(in: store.tabs, loaded: store.loaded).isEmpty
        case .newWindow, .newPrivateWindow: windows != nil
        case .checkUpdates: windows?.updates.isAvailable == true
        case .profile1, .profile2, .profile3, .profile4, .profile5, .profile6, .profile7, .profile8, .profile9:
            windows.map { $0.hasSeveralProfiles && $0.profiles.all.indices.contains(command.profileNumber!) } ?? false
        case .switchSidebarSide: look.tabs == .vertical
        case .widenSidebar: look.tabs == .vertical && isSidebarOpen && sides.sidebar < ShellLayout.sidebarWidths.upperBound
        case .narrowSidebar: look.tabs == .vertical && isSidebarOpen && sides.sidebar > ShellLayout.sidebarWidths.lowerBound
        case .closeWindow, .toggleFullScreen, .showBookmarks, .showHistory, .showDownloads, .clearData, .importData, .newTab,
            .openAddress, .openCommands, .focusTabs, .toggleTabLayout, .toggleTabSize, .settings, .setup,
            .toggleAssistant, .showTasks, .newChat:
            true
        case .widenPanel: (hasPanel || isExtensionOpen) && sides.panel < ShellLayout.assistantWidths.upperBound
        case .narrowPanel: (hasPanel || isExtensionOpen) && sides.panel > ShellLayout.assistantWidths.lowerBound
        }
    }

    func perform(_ command: BrowserCommand, from origin: ActionOrigin) {
        guard isAvailable(command), !performInPeek(command, from: origin), !performForLink(command, from: origin) else { return }
        switch command {
        case .newTab: openNewTab(from: origin)
        case .closeTab:
            // Nothing is left to close but the window.
            if store.tabs.tabs.count == 1, view == .start, tab?.input.text.isEmpty == true { return closeWindow() }
            if store.selection.isEmpty, let id = store.tabs.activeID {
                closeTabs([id], from: origin)
            } else {
                closeTabs(chosenTabs, from: origin)
            }
        case .closeOtherTabs: closeTabs(otherTabs, from: origin)
        case .reopenTab: store.reopen(from: origin)
        case .openAddress: openBar(.address, from: origin)
        case .openCommands: openBar(.commands, from: origin)
        case .nextTab: store.selectNeighbor(offset: 1)
        case .previousTab: store.selectNeighbor(offset: -1)
        case .focusTabs: focusTabs()
        case .togglePin:
            let ids = chosenTabs
            store.setPinned(!ids.allSatisfy { store.tabs[$0]?.isPinned == true }, ids, from: origin)
        case .toggleApp: if let id = store.tabs.activeID { toggleApp(id, from: origin) }
        case .moveTabUp, .moveTabDown:
            let ids = chosenTabs
            store.arrange(from: origin) { $0.shift(ids, by: command == .moveTabUp ? -1 : 1) }
        case .groupTabs: group(chosenTabs, from: origin)
        case .tidyTabs: tidyTabs()
        case .ungroupTabs: if let id = chosenGroup { store.arrange(from: origin) { $0.ungroup(id) } }
        case .nameGroup:
            showSidebarForKeyboard()
            store.renamedGroup = chosenGroup
        case .foldGroup: if let id = chosenGroup { toggleFold(id, from: origin) }
        case .splitView: openSideBySide(pagesForSplit, from: origin)
        case .separatePages: separate(from: origin)
        case .movePageLeft: movePage(.left, from: origin)
        case .movePageRight: movePage(.right, from: origin)
        case .movePageUp: movePage(.top, from: origin)
        case .movePageDown: movePage(.bottom, from: origin)
        case .widenPage: resizePage(by: 40)
        case .narrowPage: resizePage(by: -40)
        case .equalPages: equalizeAll(from: origin)
        case .foldPage: if let id = store.tabs.activeID { foldPage(id, from: origin) }
        case .unfoldPages: unfoldPages(from: origin)
        case .widenSidebar: stepSidebar(by: 20)
        case .narrowSidebar: stepSidebar(by: -20)
        case .switchSidebarSide: look.set(look.side == .left ? SidebarSide.right : .left)
        case .toggleTabLayout: look.set(look.tabs == .vertical ? TabLayout.horizontal : .vertical)
        case .toggleTabSize: look.set(look.tabSize == .comfortable ? TabSize.compact : .comfortable)
        case .back: goBack(from: origin)
        case .forward: goForward(from: origin)
        case .reload: store.activePage?.engine.reload()
        case .makeQuickLink: makeQuickLink()
        case .showMacros: openMacros(!macroDesk.isOpen)
        case .recordMacro: startRecording()
        case .newMacro: newMacro()
        case .copyAddress:
            if let id = store.tabs.activeID { copyAddress(of: id) }
        case .toggleSidebar: toggleSidebar(from: origin)
        case .settings: openSettings()
        case .customize: customize(from: origin)
        case .standardLook: space.look.goBackToOriginal()
        case .setup: openSetup()
        case .toggleAssistant: toggleAssistant(from: origin)
        case .showTasks: toggleList(from: origin)
        case .widenPanel: stepPanel(by: 40)
        case .narrowPanel: stepPanel(by: -40)
        case .toggleFullChat: view == .chat ? showPageOfFullChat(from: origin) : showFullChat(from: origin)
        case .find:
            if isListOpen, view != .page || stage?.isPanelFocused == true {
                searchTasks()
            } else if let ownTab {
                ownTab.search()
            } else {
                openFind()
            }
        case .findNext: findNext(forward: true)
        case .findPrevious: findNext(forward: false)
        case .zoomIn: zoom(1)
        case .zoomOut: zoom(-1)
        case .actualSize: zoom(0)
        case .developerTools: store.activePage?.engine.openTools(.toggle)
        case .openConsole: store.activePage?.engine.openTools(.console)
        case .chooseElement: store.activePage?.engine.openTools(.element)
        case .toolsRight: store.activePage?.engine.placeTools(.right)
        case .toolsBottom: store.activePage?.engine.placeTools(.bottom)
        case .toolsLeft: store.activePage?.engine.placeTools(.left)
        case .toolsWindow: store.activePage?.engine.placeTools(.window)
        case .pageSource: store.activePage?.engine.showSource()
        case .sharePage: share()
        case .takePicture: beginPicture()
        case .printPage: store.activePage?.engine.printPage()
        case .toggleBookmark: toggleBookmark()
        case .showBookmarks: showLibrary(.bookmarks)
        case .showHistory: showLibrary(.history)
        case .showDownloads: showLibrary(.downloads)
        case .moveToNewWindow: windows?.move(chosenTabs, from: self)
        case .sleepTab: sleep(sleepable)
        case .sleepOtherTabs: sleep(SleepPlan.others(in: store.tabs, loaded: store.loaded))
        case .showSite: toggleSitePanel(from: .keyboard)
        case .clearSiteData: clearSiteData()
        case .pageProblems: showPageProblems()
        case .clearData: openSettings(.privacy)
        case .importData: openImport()
        case .checkUpdates:
            openSettings(.updates)
            windows?.updates.check()
        case .newWindow: windows?.open(space.isPrivate ? nil : space.profile)
        case .profile1, .profile2, .profile3, .profile4, .profile5, .profile6, .profile7, .profile8, .profile9:
            if let windows { windows.show(windows.profiles.all[command.profileNumber!].id, from: origin) }
        case .newPrivateWindow: windows?.openPrivate(from: space)
        case .closeWindow: closeWindow()
        case .toggleFullScreen: toggleFullScreen()
        case .newChat: newChat()
        case .stopAnswer: stopAnswer()
        case .explainSelection: explainSelection()
        case .rewriteSelection: rewriteSelection(.clearer)
        case .showRoutines: showRoutines()
        case .newRoutine: makeRoutine(from: "")
        case .routineFromChat: makeRoutineOfChat()
        case .showSkills: openGallery(.part(.added))
        case .newSkill: makeSkill()
        case .skillFromChat: makeSkillOfChat()
        case .showGallery: openGallery()
        case .showPlayer: media.focus()
        case .readerView: toggleReader()
        case .translatePage: toggleTranslation()
        }
    }

    /// One empty tab is enough: asking for another only takes the keyboard to it.
    private func openNewTab(from origin: ActionOrigin) {
        if bar.isOpen { shutBar(with: nil) }
        if view == .start, let tab, tab.input.text.isEmpty, tab.place.forward == nil {
            stage?.focusInput(selectingAll: false)
        } else {
            store.openNewTab(from: origin)
        }
    }
}

@Observable
final class CommandBarModel {
    fileprivate(set) var isOpen = false
    fileprivate(set) var progress: CGFloat = 0
    fileprivate(set) var mode = CommandBarMode.address
    /// Its words are on their way into the chat, so they are not in the box any more.
    fileprivate(set) var hasSent = false
    /// Closed for a moment already: nothing of the last time is kept.
    fileprivate(set) var isAtRest = true
    /// While it rests, the stage shows the address itself. Called when one of them takes over from the other.
    @ObservationIgnored var handOver: () -> Void = {}
    /// The pointer is over the address bar, whichever of the two shows it.
    var isPointedAt = false
    /// What the text was when it opened.
    @ObservationIgnored private(set) var address = ShownAddress(nil)
    /// The person typed something else over it. What was hidden does not come back.
    private(set) var isReplaced = false
    /// What is typed, with what is not shown of the address.
    var whole: String { whole(of: text) }
    /// - Parameter part: From the start of the text.
    func whole(of part: String) -> String { isReplaced ? part : address.whole(of: part) }
    /// Built and out of sight while it rests, so opening only has to change what is different.
    @ObservationIgnored var rowsAtRest: [CommandBarMode: [CommandBarItem]] = [:]
    let search = ShellModel.RowSearch([])
    /// Where Return goes, for what shows it.
    private(set) var kind: Destination.Kind?
    private(set) var title = ""
    /// The person changed the text.
    @ObservationIgnored fileprivate var edited: () -> Void = {}
    @ObservationIgnored private var isPreparing = false
    @ObservationIgnored var becameReady: () -> Void = {}
    /// A list that opens under a pointer at rest was not pointed at.
    @ObservationIgnored private(set) var pointerAtOpening = CGPoint.zero
    @ObservationIgnored private var closings = 0
    private(set) var isEdited = false
    /// The row below the input. Nil means that Enter goes where the input says.
    var selection: Int? { didSet { isPointed = false } }
    /// The pointer chose it, so the list stays where it is.
    @ObservationIgnored private(set) var isPointed = false

    func pointed(at row: Int?) {
        selection = row
        isPointed = true
    }
    /// What the person picked with Tab.
    private(set) var choice: Destination.Kind?
    @ObservationIgnored private(set) var typed = TypedText()
    var text = "" {
        didSet {
            if text.isEmpty == hasText { hasText.toggle() }
            guard text != oldValue, !isPreparing else { return }
            typed.change(from: oldValue, to: text, by: .now)
            if !isEdited { isEdited = true }
            if !isReplaced, !address.isKept(in: text) { isReplaced = true }
            let first = mode == .commands ? 0 : nil
            if selection != first { selection = first }
            if text.isEmpty, choice != nil { choice = nil }
            edited()
        }
    }

    /// For what only shows that there is none, so not every letter builds it.
    private(set) var hasText = false

    var query: String { isEdited ? text : "" }

    fileprivate func show(_ next: Destination?) {
        if kind != next?.kind { kind = next?.kind }
        if let words = next?.title, title != words { title = words }
    }

    fileprivate func rest() {
        closings += 1
        Task { [closings] in
            try? await Task.sleep(for: .milliseconds(700))
            if closings == self.closings { restNow() }
        }
    }

    /// Somebody already presses what the closing bar lies on.
    func restNow() {
        guard !isOpen, !isAtRest else { return }
        prepare(.address, address: ShownAddress(nil))
        search.show(rowsAtRest[.address] ?? [])
        isAtRest = true
        handOver()
        becameReady()
    }

    fileprivate func prepare(_ mode: CommandBarMode, address: ShownAddress) {
        isAtRest = false
        hasSent = false
        pointerAtOpening = NSEvent.mouseLocation
        self.mode = mode
        isPreparing = true
        self.address = address
        isReplaced = false
        text = address.text
        typed = TypedText()
        isPreparing = false
        isEdited = false
        selection = mode == .commands ? 0 : nil
        choice = nil
    }

    func cycle(_ destinations: [Destination], by step: Int = 1) {
        guard let current = InputModel.current(in: destinations, choice: choice), let index = destinations.firstIndex(of: current)
        else { return }
        let next = destinations[(index + step + destinations.count) % destinations.count]
        choice = next.kind
        show(next)
        selection = nil
    }

    /// - Parameter home: The row that says where the text goes. It is chosen as long as no other one is.
    func moveSelection(by offset: Int, count: Int, from home: Int? = nil) {
        guard count > 0 else { return }
        guard let selection = selection ?? home else { return self.selection = offset > 0 ? 0 : count - 1 }
        self.selection = (selection + offset + count) % count
    }
}

extension KeyEquivalent {
    /// What macOS sends for Shift-Tab.
    static let backTab = KeyEquivalent("\u{19}")
}

/// For `defer` in a task that waits: these stay until it ends, also when the window closes or AI is turned off
/// meanwhile. A capture alone does not do that, because Swift leaves out what a closure does not use.
func keep(_ parts: AnyObject...) { withExtendedLifetime(parts) {} }
