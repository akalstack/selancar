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
    /// The list beside the input just opened.
    func showPicker()
    /// Takes "@" and what follows it out of the input: the tab it found is a card now.
    func removeMention()
    /// At the end of what is typed, as if the person had typed it.
    func insert(_ text: String)
    /// Whether text in the transcript is selected, or being selected.
    var isSelectingTranscript: Bool { get }
    /// Someone could see the window.
    var isWindowVisible: Bool { get }

    /// Where the pages are, one or several.
    var pageArea: CGRect { get }
    /// Behind everything else. Pages that AI uses while nobody looks at them live here.
    var backstage: NSView { get }
    /// Only the pages move, for example while a line between two of them is dragged.
    func arrangePages(_ movement: PageHostView.Movement)
    /// Everything follows a hand that drags the edge of the sidebar.
    func followHand()
    func finishResizing()
    /// The tab list takes the arrow keys.
    func focusTabs()
    /// Something is held over the window.
    /// - Parameter point: In the coordinates of the window.
    /// - Returns: Whether letting go here would do something.
    @discardableResult
    func hold(_ item: HeldPage, lead: TabID?, at point: CGPoint) -> Bool
    @discardableResult
    func letGo(drops: Bool) -> Bool
    /// Nothing keeps a hidden sidebar out any more, unless the pointer is on it.
    func settlePeek()
}

/// What is open in the window, and the commands that change it.
@Observable
final class ShellModel {
    let store: BrowserStore
    var space: Space { store.space }
    /// Find in the page in view.
    let find = FindModel()
    /// Sites that wait for a yes or a no, the first one first.
    var questions: [SiteQuestion] = []
    /// The other windows and profiles. Nil in tests.
    @ObservationIgnored weak var windows: WindowCenter?
    @ObservationIgnored private var pressure: (any DispatchSourceMemoryPressure)?
    let motion: MotionSettings
    let ai: AISettings
    let look: LookSettings
    /// Scrolls the tab list.
    let list = ListScroller()
    let bar = CommandBarModel()
    /// The list of tabs or of AIs beside the input.
    let picker = PickerModel()
    let tidy = Tidy()

    /// The sidebar has its own place beside the page.
    var isSidebarOpen: Bool { !look.hidesSidebar }
    /// The hidden sidebar lies over the page right now.
    private(set) var isPeeking = false
    var notice: Notice?
    @ObservationIgnored var notices = 0
    var settingsPage = SettingsPage.general
    /// A tab or a page is held. Escape puts it back.
    @ObservationIgnored var cancelHold: (() -> Void)?
    /// Pages that come into view next glide to their places instead of being there at once.
    @ObservationIgnored var arrival: LayerSpring?
    @ObservationIgnored private var lastID: TabID?
    @ObservationIgnored private var usage = Preferences.load("usage", CommandUsage())
    /// Nil while AI chat is off: then nothing of it exists.
    private(set) var chats: ChatController?
    /// Chats outlive the switch, as plain values. Only the person deletes them.
    @ObservationIgnored private var keptChats = ChatBook()
    @ObservationIgnored private let makeAssistant: () -> any Assistant
    /// Nil when the demo answers, in development and tests.
    @ObservationIgnored private let aiHome: AICenter.Home?
    /// The real AI. Like the chats, it only exists while AI chat is on.
    private(set) var center: AICenter?
    let prompts = Prompts()

    /// Set by the stage. Tabs on top share this width.
    var windowWidth: CGFloat = 0
    var isFullScreen = false { didSet { if isFullScreen != oldValue { stage?.arrange(nil) } } }
    /// The transcript keeps clear of the input, which grows with its text.
    var inputHeight = ShellLayout.inputHeight

    @ObservationIgnored weak var stage: (any ShellStage)?
    @ObservationIgnored var showSettings: () -> Void = {}
    @ObservationIgnored var showSettingsQuietly: () -> Void = {}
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

    init(
        store: BrowserStore, motion: MotionSettings, ai: AISettings = AISettings(), look: LookSettings = LookSettings(),
        aiHome: AICenter.Home? = nil, makeAssistant: @escaping () -> any Assistant = { DemoAssistant() }
    ) {
        self.aiHome = aiHome
        self.store = store
        extensions = ExtensionsModel(engine: store.space.engine.extensions)
        self.motion = motion
        self.ai = ai
        self.look = look
        self.makeAssistant = makeAssistant
        if store.tabs.tabs.isEmpty { store.openNewTab(from: .keyboard) }
        lastID = store.tabs.activeID
        store.viewChanged = { [unowned self] in tabCameIntoView() }
        store.didClose = { [unowned self] in
            chats?.core?.didClose($0)
            chats?.detach($0)
            answerQuestions(of: $0, false)
        }
        store.selectionMenu = { [unowned self] in selectionMenu() }
        store.keepsBehind = { [unowned self] tab in center?.hands.chat(using: tab) != nil }
        store.didOpen = { [unowned self] in center?.hands.pageOpened($0, from: $1) }
        store.askPermission = { [unowned self] in await ask($0, $1, $2) }
        store.needsPage = { [unowned self] id in
            chats?.model(of: id)?.isRunning == true || chats?.presences[id] != nil || center?.hands.chat(using: id) != nil
        }
        space.downloads.began.listen(self) { [unowned self] in stage?.arrange(motion.layerSpring(.slide)) }
        space.downloads.ended.listen(self) { [unowned self] in downloadEnded() }
        store.openBeside = { [unowned self] in openBeside($0, $1) }
        store.splitChanged = { [unowned self] origin in
            // Without "self" it is the one given to init, and the store would hold itself for good.
            self.store.wakeActive()
            stage?.arrange(motion.layerSpring(.makeRoom, from: origin))
        }
        ai.didChange.listen(self) { [unowned self] in applyAI() }
        extensions.didChange = { [unowned self] in stage?.arrange(nil) }
        look.didChangeTabs.listen(self) { [unowned self] in
            isPeeking = false
            stage?.arrange(motion.layerSpring(.tabLayout))
        }
        look.glide = { [weak self] change in if let self { list.glide(self, change) } else { change() } }
        look.didChangeFrame.listen(self) { [unowned self] in
            if isSidebarOpen { isPeeking = false }
            stage?.arrange(motion.layerSpring(.tabLayout))
        }
        look.didChangeEarlier.listen(self) { [unowned self] in tidyUp() }
        tidyUp()
        startSleeping()
        applyAI()
    }

    /// The window closes. Nothing may keep a page or a question alive.
    func shutDown() {
        tidy.work?.cancel()
        tidying?.cancel()
        sleeping?.cancel()
        pressure?.cancel()
        for question in questions { question.answer(false) }
        questions = []
        endingAI = Task {
            await endAI()
            chats = nil
        }
        store.shutDown()
    }

    // MARK: The tab in view

    var tab: TabModel? { store.active }
    var view: TabPlace.View { tab?.place.view ?? .start }
    var isAssistantOpen: Bool { chats != nil && view == .page && tab?.isPanelOpen == true }
    /// The chat of the tab in view, in full or in the side panel.
    var chat: ChatModel? { chats?.model(of: store.activeID) }

    func layout(in window: CGSize) -> ShellLayout {
        ShellLayout(
            window: window, tabs: look.tabs, isSidebarOpen: isSidebarOpen, isSidebarPeeking: isPeeking, side: look.side,
            sidebarWidth: look.sidebarWidth, tabSize: look.tabSize, toolbarButtons: toolbarButtons.count + extraButtons,
            hasSidebarButton: look.toolbar.contains(.sidebar), isAssistantOpen: tab?.isPanelOpen ?? false,
            hasAssistant: ai.isOn(.chat), view: view, hasPage: tab?.page != nil, isFullScreen: isFullScreen,
            extensionCount: extensions.buttons.count)
    }

    /// The buttons before the address bar. The one for the sidebar has its own place.
    var toolbarButtons: [ToolbarButton] { ToolbarButton.allCases.filter { $0 != .sidebar && look.toolbar.contains($0) } }

    /// The profile before them, and downloads and updates after them, when there is something to show.
    var extraButtons: Int {
        [SpaceBadge.isShown(self), space.downloads.isUsed, windows?.updates.readyVersion != nil].count { $0 }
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
        if bar.isOpen { shutBar(from: .keyboard) }
        picker.close()
        if find.isOpen { closeFind(returnsKeyboard: false) }
        store.wakeActive()
        // Pages side by side share one side panel.
        if let lastID, let id = store.tabs.activeID, id != lastID, store.tabs.split(of: id)?.contains(lastID) == true {
            store.models[id]?.isPanelOpen = store.models[lastID]?.isPanelOpen ?? false
        }
        lastID = store.tabs.activeID
        chats?.viewChanged()
        stage?.arrange(arrival)
        center?.hands.viewChanged()
        // The view went along with AI. The keyboard stays with the person.
        if chats?.isFollowing != true { focusForView() }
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
        look.setHidesSidebar(isSidebarOpen)
        stage?.arrange(motion.layerSpring(.slide, from: origin))
    }

    /// The hidden sidebar comes out over the page, or goes back.
    func setPeeking(_ peeks: Bool, from origin: ActionOrigin) {
        guard peeks != isPeeking, !peeks || (look.tabs == .vertical && look.hidesSidebar && !isInSetup) else { return }
        isPeeking = peeks
        stage?.arrange(motion.layerSpring(.slide, from: origin))
    }

    func resizeSidebar(to width: CGFloat) {
        look.setSidebarWidth(width, saves: false)
        stage?.followHand()
    }

    /// Without a mouse: a step at a time.
    func stepSidebar(by distance: CGFloat) {
        let range = ShellLayout.sidebarWidths
        finishSidebar(at: min(max(look.sidebarWidth + distance, range.lowerBound), range.upperBound))
        announce("Sidebar \(Int(look.sidebarWidth)) points wide")
    }

    func finishSidebar(at width: CGFloat? = nil) {
        look.setSidebarWidth(width ?? look.sidebarWidth)
        if width == nil { stage?.finishResizing() } else { stage?.arrange(motion.layerSpring(.slide)) }
    }

    /// The core of an AI that was turned off comes to its end.
    @ObservationIgnored private(set) var closing: Task<Void, Never>?

    /// The window is closing for good, and its AI with it.
    @ObservationIgnored private(set) var endingAI: Task<Void, Never>?

    /// AI comes from another window. Only one core may have the chats at a time.
    func waitForAI(of other: ShellModel) {
        let before = closing, last = [other.closing, other.endingAI]
        closing = Task {
            await before?.value
            for task in last { await task?.value }
        }
    }

    /// Selancar quits. Chats are saved and AI programs end.
    func endAI() async {
        await closing?.value
        chats?.stopAll()
        await center?.close()
        center = nil
        if let aiHome, aiHome.isTemporary { try? FileManager.default.removeItem(at: aiHome.folder) }
    }

    // MARK: AI switches

    /// Follows the switches at once. Running tasks stop first, then everything of AI leaves the window.
    private func applyAI() {
        if ai.isOn(.chat), chats == nil {
            let center = aiHome.map { AICenter(home: $0, shell: self) }
            self.center = center
            let chats = ChatController(
                book: center == nil ? keptChats : ChatBook(), shell: self, center: center, makeAssistant: makeAssistant)
            withAnimation(motion.morph(.slide)) { self.chats = chats }
            // The window may close meanwhile, so whoever waits for the core keeps it.
            if let core = chats.core {
                Task {
                    defer { keep(self, chats) }
                    await core.load()
                }
            }
        } else if !ai.isOn(.chat), let chats {
            picker.close()
            chats.stopAll()
            for id in Array(store.models.keys) { chats.detach(id) }
            keptChats = chats.core == nil ? chats.book : ChatBook()
            if let center {
                self.center = nil
                closing = Task {
                    defer { keep(self, chats) }
                    await center.close()
                }
            }
            withAnimation(motion.morph(.slide)) {
                for model in store.models.values {
                    let wasChat = model.place.view == .chat
                    model.place.removeChat()
                    model.isPanelOpen = false
                    if wasChat { model.input.clear() }
                }
                self.chats = nil
            }
        }
        center?.featuresChanged()
        stage?.arrange(motion.layerSpring(.slide))
        bar.rowsAtRest = []
        didChangeAI()
    }

    // MARK: Side panel

    /// The button at the top right and Cmd+E. On a page it opens the panel, elsewhere the chat is already
    /// the main thing, so it only takes the keyboard there.
    func toggleAssistant(from origin: ActionOrigin) {
        guard chats != nil, let tab else { return }
        switch view {
        case .page:
            tab.isPanelOpen.toggle()
            stage?.arrange(motion.layerSpring(.slide, from: origin))
            if tab.isPanelOpen { stage?.focusInput(selectingAll: false) } else { stage?.focusPage() }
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
            hasDraft: !(tab?.input.text.isEmpty ?? true) || bar.isOpen,
            isSelectingText: stage?.isSelectingTranscript ?? false,
            isScrolledBack: view == .chat && chat?.isScrolledBack == true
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
            AccessibilityNotification.Announcement("Page ready").post()
        }
    }

    /// Only the icon of a button fits beside the name of the chat.
    var isChatNarrow: Bool { layout(in: CGSize(width: windowWidth, height: 0)).card.width < 560 }

    func showPage(from origin: ActionOrigin) {
        guard let tab, tab.page != nil, view == .chat else { return }
        tab.isPanelOpen = true
        move(to: .page, .page, from: origin)
    }

    func showFullChat(from origin: ActionOrigin) {
        guard chats != nil, chat != nil, view == .page, !isInSplit else { return }
        move(to: .chat, .page, from: origin)
        stage?.focusInput(selectingAll: false)
    }

    private func move(to view: TabPlace.View, _ token: MotionToken, from origin: ActionOrigin) {
        tab?.place.show(view)
        stage?.arrange(motion.layerSpring(token, from: origin))
    }

    /// Brings back an earlier chat, in this tab or in the one that still has it.
    func openChat(_ id: ChatID, from origin: ActionOrigin) {
        guard let chats, let tab else { return }
        if let other = store.tabs.tabs.first(where: { chats.owners[$0.id] == id }) {
            return store.select(other.id, from: origin)
        }
        chats.attach(tab.id, to: id)
        chats.core?.open(id)
        tab.input.clear()
        if view == .start { beginChat(in: tab) }
        stage?.focusInput(selectingAll: false)
    }

    /// After a restart, with what was typed there.
    func returnToChat(_ id: ChatID, in tab: TabModel) {
        chats?.attach(tab.id, to: id)
        chats?.core?.open(id)
        if tab.place.view == .start { tab.place.startChat() }
        stage?.arrange(nil)
    }

    private func beginChat(in tab: TabModel) {
        store.removePage(of: tab.id)
        tab.place.startChat()
        stage?.arrange(motion.layerSpring(.send))
    }

    /// A page the person picked in the chat opens beside it.
    func openFromChat(_ url: URL) {
        guard let chats, let tab, let chat else { return }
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

    func newChat() {
        guard let chats, let tab else { return }
        switch view {
        case .page:
            chats.detach(tab.id)
            if !tab.isPanelOpen { toggleAssistant(from: .keyboard) }
        case .chat where !tab.place.isFromChat: chats.detach(tab.id)
        case .start, .chat: store.openNewTab(from: .keyboard)
        }
        self.tab?.input.choose(.ask)
        stage?.focusInput(selectingAll: false)
    }

    // MARK: The input of a tab

    func destinations(for text: String) -> [Destination] {
        EnterRouting.destinations(for: text, frequentSites: space.library.frequentSites, allowsAI: ai.isOn(.chat))
    }

    /// Where Enter goes from the new tab right now. Nil while there is nothing to send.
    var inputDestination: Destination? {
        guard let input = tab?.input else { return nil }
        // Files can be sent without a word.
        if input.text.isEmpty, !input.drafts.isEmpty { return .ask("") }
        // Tabs and files go to AI only, so with one of them Return always asks.
        let isForAI = !input.sharedTabs.isEmpty || !input.drafts.isEmpty
        return InputModel.current(in: destinations(for: input.text), choice: isForAI ? .ask : input.choice)
    }

    /// Open tabs and commands that match, below the input of a new tab.
    var inputRows: [CommandBarItem] {
        guard view == .start, !picker.isOpen, let input = tab?.input, !input.text.isEmpty, input.sharedTabs.isEmpty,
            input.drafts.isEmpty
        else {
            return []
        }
        return items(for: input.text, mode: .address, destinations: []).prefix(4).map { $0 }
    }

    func submitInput() {
        guard let tab else { return }
        if view == .start {
            let rows = inputRows
            if let row = tab.input.row, rows.indices.contains(row) { return run(rows[row].action, from: .keyboard) }
            if let destination = inputDestination { go(to: destination, from: .keyboard) }
        } else {
            ask(tab.input.text)
        }
    }

    /// - Parameter tabs: What the question comes with, besides the tabs picked in the input.
    /// - Parameter waits: While AI works, the question waits until it is done.
    func ask(
        _ text: String, sharing tabs: [TabID] = [], with drafts: [Draft] = [], includesPage: Bool = true, waits: Bool = false,
        on sites: [String] = []
    ) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let chats, let tab, !text.isEmpty || !tab.input.drafts.isEmpty || !drafts.isEmpty else { return }
        picker.close()
        var picked = Set(tab.input.sharedTabs + tabs)
        if view == .page, includesPage, tab.input.includesPage, chats.core != nil { picked.insert(tab.id) }
        var question = Question(text: text, tabs: store.tabs.tabs.map(\.id).filter(picked.contains), waits: waits)
        question.drafts = tab.input.drafts + drafts
        question.ai = tab.input.ai
        question.mode = tab.input.mode
        question.fullAccess = tab.input.fullAccessSites
        question.connectors = tab.input.connectors
        question.sites = sites
        tab.input.clear()
        if view == .start {
            chats.detach(tab.id)
            chats.ask(question, in: tab.id)
            beginChat(in: tab)
        } else {
            chats.ask(question, in: tab.id)
        }
    }

    /// Escape steps back one thing at a time.
    func escapeInput() {
        guard let tab else { return }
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
        if !bar.isOpen { stage?.releaseFocus() }
        let address = view == .page ? store.activePage?.url?.absoluteString ?? "" : ""
        withAnimation(origin == .keyboard ? nil : motion.move(.commandBar)) {
            bar.prepare(mode, text: mode == .address ? address : "")
            bar.isOpen = true
        }
        withAnimation(origin == .keyboard ? nil : motion.morph(.commandBar)) { bar.progress = 1 }
    }

    /// The first rows of the bar, made while nothing else happens.
    func readyBar() {
        bar.becameReady = { [weak self] in self?.readyBar() }
        guard bar.isAtRest, view == .page else { return }
        bar.rowsAtRest = barItems
    }

    func closeBar(from origin: ActionOrigin) {
        guard bar.isOpen else { return }
        shutBar(from: origin)
        focusForView()
    }

    private func shutBar(from origin: ActionOrigin) {
        withAnimation(origin == .keyboard ? nil : motion.move(.commandBar)) { bar.isOpen = false }
        withAnimation(origin == .keyboard ? nil : motion.morph(.commandBar)) { bar.progress = 0 }
        bar.rest()
    }

    func items(for query: String, mode: CommandBarMode, destinations: [Destination]) -> [CommandBarItem] {
        let order = Dictionary(uniqueKeysWithValues: store.recentIDs.enumerated().map { ($1, $0) })
        let others = store.tabs.tabs.filter { $0.id != store.tabs.activeID && $0.url != nil }
        var sources = CommandBar.Sources()
        sources.tabs = others.sorted { order[$0.id, default: .max] < order[$1.id, default: .max] }
        let library = space.library, found = library.matches
        let isFound = found.query == query.trimmingCharacters(in: .whitespacesAndNewlines) || !query.isEmpty
        sources.pages = ((isFound ? found.pages : []) + library.recent).filter { $0.url != store.activePage?.url }
        sources.bookmarks = isFound ? found.bookmarks : []
        sources.profiles = windows?.otherProfiles(than: space) ?? []
        sources.commands = BrowserCommand.allCases.filter { $0 != .openCommands && isAvailable($0) }
        sources.groups = store.tabs.groups.filter { $0.id != store.tabs.active?.groupID }
        sources.settings = SettingsPlace.allCases.filter { $0 != .ai || !ai.features.isAllOff }
        sources.chats = chats?.recentChats.filter { $0.id != chat?.id }.map { ($0.id, $0.title) } ?? []
        sources.prompts = offeredPrompts
        sources.offersRoutines = hasRoutines
        sources.shortcuts = look.shortcuts
        sources.usage = usage
        return CommandBar.items(query: query, mode: mode, destinations: destinations, from: sources)
    }

    var barItems: [CommandBarItem] { items(for: bar.query, mode: bar.mode, destinations: barDestinations) }
    var barDestinations: [Destination] { destinations(for: bar.query) }
    var barDestination: Destination? { InputModel.current(in: destinations(for: bar.text), choice: bar.choice) }

    func submitBar(from origin: ActionOrigin) {
        let items = barItems
        if let index = bar.selection, items.indices.contains(index) {
            run(items[index].action, from: origin)
        } else if let destination = barDestination {
            go(to: destination, from: origin)
        }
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
        case .runPrompt(let prompt):
            closeBar(from: origin)
            run(prompt, from: origin)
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
        case .switchProfile(let id):
            closeBar(from: origin)
            windows?.show(id)
        }
    }

    private func go(to destination: Destination, from origin: ActionOrigin) {
        switch destination {
        case .open(let url), .search(_, let url): load(url, from: origin)
        case .ask(let question):
            closeBar(from: origin)
            if view == .page, tab?.isPanelOpen == false { toggleAssistant(from: .pointer) }
            ask(question)
        }
    }

    private func load(_ url: URL, from origin: ActionOrigin) {
        guard let tab else { return }
        let begins = view == .start
        if begins {
            chats?.detach(tab.id)
            tab.isPanelOpen = false
        }
        store.load(url, in: tab.id, fresh: begins)
        let wasChat = view == .chat
        if wasChat { tab.isPanelOpen = true; stage?.arrange(nil) }
        tab.place.openPage()
        tab.input.clear()
        stage?.arrange(wasChat ? motion.layerSpring(.page, from: origin) : nil)
        if bar.isOpen { shutBar(from: origin) }
        stage?.focusPage()
    }

    // MARK: Back and forward

    /// AI shows where a setting is. The window comes up, but the keyboard stays where it was.
    func pointToSettings(_ place: SettingsPlace?) {
        settingsPage = place.map(SettingsPage.init) ?? .general
        showSettingsQuietly()
    }

    func openSettings(_ place: SettingsPlace? = nil) {
        settingsPage = place.map(SettingsPage.init) ?? .general
        showSettings()
    }

    /// In a split view these are for the page alone. The others stay where they are.
    var canGoBack: Bool {
        guard !isInSplit, let tab, let back = tab.place.back else { return view == .page && store.activePage?.canGoBack == true }
        return back != .chat || chats != nil || tab.page?.canGoBack == true
    }

    var canGoForward: Bool {
        (view == .page && store.activePage?.canGoForward == true) || (!isInSplit && tab?.place.forward != nil)
    }

    private func goBack(from origin: ActionOrigin) {
        if view == .page, let page = store.activePage, page.canGoBack { return page.engine.goBack() }
        if !isInSplit, let place = tab?.place.back { step(to: place, from: origin) }
    }

    private func goForward(from origin: ActionOrigin) {
        if view == .page, let page = store.activePage, page.canGoForward { return page.engine.goForward() }
        if !isInSplit, let place = tab?.place.forward { step(to: place, from: origin) }
    }

    private func step(to next: TabPlace.View, from origin: ActionOrigin) {
        guard let tab else { return }
        let old = view
        if old == .chat, next == .page { tab.isPanelOpen = true }
        // Between the input and a page there is nothing to carry over, so it switches at once.
        let isInstant = Set([old, next]) == [.start, .page]
        let token: MotionToken = old == .start || next == .start ? .send : .page
        tab.place.show(next)
        stage?.arrange(isInstant ? nil : motion.layerSpring(token, from: origin))
        focusForView()
    }

    // MARK: Commands

    /// Setup covers the window. Browser shortcuts must not change what is behind it.
    @ObservationIgnored var isInSetup = false

    func isAvailable(_ command: BrowserCommand) -> Bool {
        if isInSetup { return command == .settings }
        if let feature = command.feature, !ai.isOn(feature) { return false }
        let page = view == .page ? store.activePage : nil
        return switch command {
        case .closeTab: tab != nil
        case .togglePin: tab?.page != nil
        case .reload: page != nil
        case .copyAddress: page?.url != nil
        case .back: canGoBack
        case .forward: canGoForward
        case .reopenTab: store.tabs.canReopen
        case .toggleSidebar: look.tabs == .vertical
        case .toggleFullChat: view == .chat ? tab?.page != nil : view == .page && chat != nil && !isInSplit
        case .stopAnswer: chat?.isRunning == true
        case .showRoutines, .newRoutine: hasRoutines
        case .routineFromChat: hasRoutines && canMakeRoutineOfChat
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
        case .find, .findNext, .findPrevious, .printPage: page != nil && page?.failure == nil
        case .zoomIn, .zoomOut, .actualSize, .clearSiteData: page?.url?.host() != nil
        case .toggleBookmark: page?.url.map(History.remembers) == true
        case .moveToNewWindow: windows?.canMove(chosenTabs, from: self) == true
        case .sleepTab: !sleepable.isEmpty
        case .sleepOtherTabs: !SleepPlan.others(in: store.tabs, loaded: store.loaded).isEmpty
        case .useAIHere: windows?.canMoveAI(to: self) == true
        case .newWindow, .newPrivateWindow: windows != nil
        case .checkUpdates: windows?.updates.isAvailable == true
        case .switchSidebarSide: look.tabs == .vertical
        case .widenSidebar: look.tabs == .vertical && isSidebarOpen && look.sidebarWidth < ShellLayout.sidebarWidths.upperBound
        case .narrowSidebar: look.tabs == .vertical && isSidebarOpen && look.sidebarWidth > ShellLayout.sidebarWidths.lowerBound
        case .closeWindow, .toggleFullScreen, .showBookmarks, .showHistory, .showDownloads, .clearData, .importData, .newTab,
            .openAddress, .openCommands, .focusTabs, .toggleTabLayout, .toggleTabSize, .settings, .setup,
            .toggleAssistant, .newChat:
            true
        }
    }

    func perform(_ command: BrowserCommand, from origin: ActionOrigin) {
        guard isAvailable(command) else { return }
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
        case .widenSidebar: stepSidebar(by: 20)
        case .narrowSidebar: stepSidebar(by: -20)
        case .switchSidebarSide: look.set(look.side == .left ? SidebarSide.right : .left)
        case .toggleTabLayout: look.set(look.tabs == .vertical ? TabLayout.horizontal : .vertical)
        case .toggleTabSize: look.set(look.tabSize == .comfortable ? TabSize.compact : .comfortable)
        case .back: goBack(from: origin)
        case .forward: goForward(from: origin)
        case .reload: store.activePage?.engine.reload()
        case .copyAddress:
            if let id = store.tabs.activeID { copyAddress(of: id) }
        case .toggleSidebar: toggleSidebar(from: origin)
        case .settings: openSettings()
        case .setup: openSetup()
        case .toggleAssistant: toggleAssistant(from: origin)
        case .toggleFullChat: view == .chat ? showPage(from: origin) : showFullChat(from: origin)
        case .find: openFind()
        case .findNext: findNext(forward: true)
        case .findPrevious: findNext(forward: false)
        case .zoomIn: zoom(1)
        case .zoomOut: zoom(-1)
        case .actualSize: zoom(0)
        case .printPage: store.activePage?.engine.printPage()
        case .toggleBookmark: toggleBookmark()
        case .showBookmarks: showLibrary(.bookmarks)
        case .showHistory: showLibrary(.history)
        case .showDownloads: showLibrary(.downloads)
        case .moveToNewWindow: windows?.move(chosenTabs, from: self)
        case .sleepTab: sleep(sleepable)
        case .sleepOtherTabs: sleep(SleepPlan.others(in: store.tabs, loaded: store.loaded))
        case .clearSiteData: clearSiteData()
        case .clearData: openSettings(.privacy)
        case .importData: openImport()
        case .checkUpdates:
            openSettings(.updates)
            windows?.updates.check()
        case .useAIHere: windows?.moveAI(to: self)
        case .newWindow: windows?.open(space.isPrivate ? nil : space.profile)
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
        }
    }

    /// One empty tab is enough: asking for another only takes the keyboard to it.
    private func openNewTab(from origin: ActionOrigin) {
        if bar.isOpen { shutBar(from: .keyboard) }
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
    /// Closed for a moment already: nothing of the last time is kept.
    fileprivate(set) var isAtRest = true { didSet { if isAtRest != oldValue { restChanged(isAtRest) } } }
    /// While it rests, the stage shows the address itself.
    @ObservationIgnored var restChanged: (Bool) -> Void = { _ in }
    /// Built and out of sight while it rests, so opening only has to change what is different.
    fileprivate(set) var rowsAtRest: [CommandBarItem] = []
    @ObservationIgnored fileprivate var becameReady: () -> Void = {}
    /// A list that opens under a pointer at rest was not pointed at.
    @ObservationIgnored private(set) var pointerAtOpening = CGPoint.zero
    @ObservationIgnored private var closings = 0
    private(set) var isEdited = false
    /// The row below the input. Nil means that Enter goes where the input says.
    var selection: Int?
    /// What the person picked with Tab.
    private(set) var choice: Destination.Kind?
    var text = "" {
        didSet {
            guard text != oldValue else { return }
            isEdited = true
            selection = mode == .commands ? 0 : nil
            if text.isEmpty { choice = nil }
        }
    }

    var query: String { isEdited ? text : "" }

    fileprivate func rest() {
        closings += 1
        Task { [closings] in
            try? await Task.sleep(for: .milliseconds(700))
            guard !isOpen, closings == self.closings else { return }
            prepare(.address, text: "")
            isAtRest = true
            becameReady()
        }
    }

    fileprivate func prepare(_ mode: CommandBarMode, text: String) {
        isAtRest = false
        pointerAtOpening = NSEvent.mouseLocation
        self.mode = mode
        self.text = text
        isEdited = false
        selection = mode == .commands ? 0 : nil
        choice = nil
    }

    func cycle(_ destinations: [Destination]) {
        guard let current = InputModel.current(in: destinations, choice: choice), let index = destinations.firstIndex(of: current)
        else { return }
        choice = destinations[(index + 1) % destinations.count].kind
        selection = nil
    }

    func moveSelection(by offset: Int, count: Int) {
        guard count > 0 else { return }
        guard let selection else { return self.selection = offset > 0 ? 0 : count - 1 }
        self.selection = (selection + offset + count) % count
    }
}

/// For `defer` in a task that waits: these stay until it ends, also when the window closes or AI is turned off
/// meanwhile. A capture alone does not do that, because Swift leaves out what a closure does not use.
func keep(_ parts: AnyObject...) { withExtendedLifetime(parts) {} }
