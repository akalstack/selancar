import AppKit
import SelancarCore
import SwiftUI

/// The window's content: a few large surfaces, each with SwiftUI inside.
///
/// The surfaces get their final frame once, and Core Animation moves their layers there. A movement that has
/// started keeps going while the main thread is busy, for example with Chromium.
final class StageView: NSView, ShellStage {
    let shell: ShellModel
    private let motion: MotionSettings
    private(set) var layout: ShellLayout

    private let background: NSView
    private let dragArea = WindowDragView()
    let backstage = NSView()
    let sidebar: NSView
    /// Whose window this is: at the top of the sidebar, or behind the letters in the bar.
    let profileGlow: ProfileGlow
    let barGlow: ProfileGlow
    private let barPicture: PictureGround
    private let figure: HostView<AnyView>
    let sidebarEdge: SurfaceEdge
    let tabs: TabListView
    private let sidebarButton: NSView
    private let navigation: HostView<AnyView>
    private var tail: HostView<AnyView>?
    /// Only with tabs on top.
    private let tabBar: TabBarView
    private let tabBadge: HostView<AnyView>
    let address: AddressBarView
    let addressHead: AddressHead
    private let extensions: NSView
    let sidePanel: ExtensionPanelView
    /// Below the toolbar and the page. It is all there is behind a new tab and a chat without a page.
    private let sheet = SheetView()
    /// The upper part of that sheet, in the color of the page below it.
    private let tint = TintView(radius: Theme.sheetRadius)
    /// With tabs on top one line goes around the open tab and the toolbar, also when the page gives them its color.
    private let rim = SurfaceView(border: Theme.sheetEdge, radius: Theme.sheetRadius)
    /// That sheet and all that stands in the toolbar. They change as one picture between a page and the full chat.
    private let toolbar: StillView
    /// The same for the tabs, which stand there when they are on top.
    private let tabPlace: StillView
    /// The colors of the theme behind everything, behind that sheet and behind the sidebar.
    private let frameGround = WindowGround(nil)
    private let sheetGround = SurfaceView(radius: Theme.sheetRadius, ground: .pageLayer)
    private let sidebarGround = SurfaceView(radius: Theme.sheetRadius, ground: .panelLayer)
    /// Seen only while the sidebar or the panel slides in beside a page, see `arrangeOldSheet`.
    let oldSheet = OldSheetView()
    private let start: NSView
    let pages: PagesView
    let ghost: GhostView
    private let notice: HostView<AnyView>
    /// Which extension controls the pages in view.
    private let driven: HostView<AnyView>
    private let tools: HostView<AnyView>
    let profiles: HostView<AnyView>
    let player: HostView<AnyView>
    private let mediaButton: NSView
    private let keptButtons: NSView
    private var lettersBefore = 0
    private lazy var holder = PageHolder(shell: shell, stage: self)
    private lazy var peek = PeekWatch(shell: shell, stage: self)
    let input: InputBarView
    private let glow = GlowView()
    private let backdrop: StartBackdrop
    let customizing: CustomizePanel
    private let bar: HostView<AnyView>
    private let veil: VeilView
    private let picker: HostView<AnyView>
    private let sitePanel: HostView<AnyView>
    private let labelArea: HostView<AnyView>
    private let glanceArea: HostView<AnyView>
    var labels: HoverLabels { shell.labels }
    /// Both exist only while AI chat is on.
    private(set) var chat: ChatSurface?
    private(set) var assistantButton: NSView?
    private(set) var list: TaskListSurface?
    private(set) var picture: LivePicture?
    private(set) var pageIcons: HostView<AnyView>?
    private(set) var panelEdge: SurfaceEdge?
    /// Under a panel that lies over the page.
    private let panelShadow = PanelShadow(fill: Theme.surface, border: Theme.sheetEdge, radius: Theme.sheetRadius)
    /// The page that was in view before this one.
    private var pageBefore: TabID?

    /// Goes up with every movement, so what comes after one can tell that another has begun.
    private var warming: Task<Void, Never>?
    private var generation = 0

    init(shell: ShellModel) {
        self.shell = shell
        let motion = shell.motion
        self.motion = motion
        layout = shell.layout(in: .zero)

        func host(
            _ view: some View, isCalm: Bool = false, on place: @escaping () -> PicturePlace? = { nil },
            tint: @escaping () -> Shade? = { nil }
        ) -> HostView<AnyView> {
            .of(view, motion, shell.space.look, isCalm: isCalm, on: place, tint: tint)
        }
        let atStart: () -> Shade? = { [unowned shell] in shell.toolbarEndTints.start }
        let atEnd: () -> Shade? = { [unowned shell] in shell.toolbarEndTints.end }
        background = host(ChromeBackground())
        sidebar = host(SidebarSurface(look: shell.space.look, isBeside: { [unowned shell] in !shell.sidebarFloats }))
        figure = host(SidebarFigure(shell: shell), isCalm: true)
        barPicture = PictureGround(shell.space.look, .bar, radius: nil)
        profileGlow = ProfileGlow(.sidebar, shell: shell)
        barGlow = ProfileGlow(.bar, shell: shell)
        sidebarEdge = SurfaceEdge(of: .sidebar, shell: shell)
        tabs = TabListView(shell: shell)
        profiles = host(ProfileRowView(shell: shell), isCalm: true) { .sidebar }
        ghost = GhostView(shell: shell)
        notice = host(NoticeArea(shell: shell))
        driven = host(DrivenLines(shell: shell))
        tools = host(PageTools(shell: shell))
        sidebarButton = host(
            IconButton(symbol: "sidebar.left", label: say("Show or hide sidebar"), keys: shell.keys(.toggleSidebar)) {
                shell.toggleSidebar(from: .pointer)
            }, on: { [unowned shell] in shell.sidebarButtonPlace },
            tint: { [unowned shell] in shell.isSidebarBesideButton ? nil : shell.toolbarEndTints.start })
        navigation = host(NavigationButtons(shell: shell), isCalm: true, tint: atStart)
        tabBar = TabBarView(shell: shell)
        tabBadge = host(SpaceBadge(shell: shell), isCalm: true) { .bar }
        tabBadge.movesWindow = false
        player = host(MediaPlayerView(shell: shell), isCalm: true)
        mediaButton = host(MediaButton(shell: shell), tint: atEnd)
        keptButtons = host(KeptButtons(shell: shell), isCalm: true, tint: atEnd)
        address = AddressBarView(shell: shell)
        addressHead = AddressHead(shell: shell)
        extensions = host(ExtensionButtons(shell: shell), isCalm: true, tint: atEnd)
        sidePanel = ExtensionPanelView(shell: shell)
        backdrop = StartBackdrop(shell.space.look)
        customizing = CustomizePanel(shell: shell)
        start = host(StartView(shell: shell), isCalm: true)
        pages = PagesView(shell: shell)
        input = InputBarView(shell: shell)
        bar = host(CommandBarView(shell: shell))
        veil = VeilView(frame: .zero)
        picker = host(PickerView(shell: shell))
        sitePanel = host(SitePanelView(shell: shell).keepingPeopleSafe())
        labelArea = host(HoverLabelArea(labels: shell.labels))
        toolbar = StillView([
            sheet, sheetGround, tint, rim, pages.heads, navigation, mediaButton, keptButtons, address, addressHead, extensions,
        ])
        tabPlace = StillView([tabBar, tabs, tabBadge])
        glanceArea = host(GlanceArea(shell: shell))
        super.init(frame: .zero)
        labelArea.clickArea = { .zero }
        glanceArea.clickArea = { [unowned shell] in shell.glance.isShown ? shell.glance.drawn : .zero }
        for view in [notice, tools, driven, bar, picker, sitePanel, glanceArea, labelArea] { view.isLate = true }
        dragArea.folds = { [unowned self] in foldsPage(at: $0) }
        wantsLayer = true
        layer?.cornerCurve = .continuous

        // The sidebar and its tabs lie above the pages, because a hidden sidebar slides out over them.
        backstage.setAccessibilityHidden(true)
        for view in [
            backstage, frameGround, background, barPicture, barGlow, dragArea, oldSheet, toolbar,
            pages, sidePanel,
            panelShadow,
            backdrop, glow, start,
            input,
            sidebarGround, sidebar, profileGlow, figure,
            sidebarEdge,
            sidebarButton,
            tabPlace, profiles, player,
            notice, tools, driven, sitePanel, picker, veil, bar, ghost,
            glanceArea, customizing, labelArea,
        ] {
            addSubview(view)
        }
        driven.clickAreas = { [unowned self] in DrivenLines.places(in: layout, shell: shell).map(\.frame) }
        tools.clickAreas = { [unowned self] in PageTools.frames(in: layout, shell: shell) }
        if shell.isLinkWindow {
            let view = HostView.of(LinkWindowTail(shell: shell), shell.motion, shell.space.look, tint: atEnd)
            tail = view
            addSubview(view, positioned: .below, relativeTo: notice)
        }
        player.isHidden = true
        for view in [mediaButton, keptButtons] { view.isHidden = true }
        player.clickArea = { [unowned self] in playerArea }
        notice.clickArea = { [unowned self] in NoticeArea.frame(in: layout, shell: shell) }
        shell.store.linkCatcher = holder
        if !shell.isLinkWindow { peek.start() }
        bar.clickArea = { [unowned self] in
            shell.bar.isOpen
                ? CommandBarView.openFrame(in: layout, shell: shell)
                // On its way back it can be opened again.
                : shell.bar.isAtRest || shell.view == .start || shell.bar.mode == .commands ? .zero : layout.addressBar
        }
        picker.clickArea = { [unowned self] in PickerView.frame(in: layout, shell: shell) }
        sitePanel.clickArea = { [unowned self] in SitePanelView.frame(in: layout, shell: shell) }
        // Both may still finish a movement when the window is closed already.
        shell.sitePanel.didChange = { [weak self] in
            guard let self else { return }
            pages.siteButtons.forEach { $0.isChosen = false }
            (pages.activeAddress ?? address).button.isChosen = self.shell.sitePanel.isOpen
        }
        shell.bar.handOver = { [weak self] in self?.handOverAddress() }
        pages.oldPicture = { [oldSheet] in oldSheet.show($0, of: $1) }
        registerForDraggedTypes(Self.chatTypes)
        input.energyChanged = { [glow] in glow.energy = $0 }
        panelShadow.isHidden = true
        shell.stage = self
        arrange(nil)
        followContrast()
        observeTasks()
        shell.space.look.changed.listen(self) { [unowned self] in
            // Without "self" it is the one given to init, and a closed window would stay until the next one opens.
            self.shell.store.restyleReaders()
            glow.isPlain = isGlowOff
        }
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    override var isFlipped: Bool { true }

    /// A chat keeps the light under its input. Only the new tab has other backgrounds.
    private var isGlowOff: Bool { (layout.view == .start || newTab != nil) && shell.space.look.look.newTab.background != .glow }

    // MARK: Another profile is in view

    /// Nothing of it draws, plays or can be clicked. Only the pages AI works on go on, as they do behind every page.
    var isAway = false {
        didSet {
            guard isAway != oldValue else { return }
            let parts = subviews.filter { $0 !== backstage }
            setAccessibilityHidden(isAway)
            if isAway {
                deck.endAll()
                hiddenParts = Set(parts.filter(\.isHidden).map(ObjectIdentifier.init))
                parts.forEach { $0.isHidden = true }
            } else {
                parts.forEach { $0.isHidden = hiddenParts.contains(ObjectIdentifier($0)) }
                hiddenParts = []
                glow.jump()
                arrange(nil)
                chat?.arrangeStatus(layout, with: nil)
                arrangePicture(from: layout, with: nil)
            }
        }
    }
    private var hiddenParts: Set<ObjectIdentifier> = []
    /// Where the keyboard was.
    weak var lastResponder: NSView?

    override func hitTest(_ point: NSPoint) -> NSView? { isAway ? nil : super.hitTest(point) }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        guard newSize != layout.window else { return }
        shell.windowWidth = newSize.width
        shell.windowHeight = newSize.height
        arrange(nil)
    }

    // MARK: A site's test for people

    private(set) var checkPanel: CheckPanel?

    func showCheck(_ checks: PersonChecks) {
        guard checks.open != nil, checks.shell === shell else {
            checkPanel?.close(to: picture.flatMap { $0.isHidden ? nil : $0.frameOnScreen })
            checkPanel = nil
            return
        }
        // The page leaves its small picture for this one.
        let start = picture.flatMap { $0.isHidden || $0.tab != checks.open?.tab ? nil : $0.frameOnScreen }
        let panel = checkPanel ?? CheckPanel(checks, shell: shell)
        checkPanel = panel
        panel.open(in: self, below: notice, over: layout.page, from: start)
        followCheck(checks)
    }

    /// The test can get larger at any time.
    private func followCheck(_ checks: PersonChecks) {
        withObservationTracking {
            _ = checks.open?.place
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self, let panel = self.checkPanel, checks.open != nil else { return }
                panel.follow(over: self.layout.page, with: self.motion.layerSpring(.makeRoom))
                self.followCheck(checks)
            }
        }
    }

    // MARK: All pages of a task

    private(set) var allPages: AllPagesView?
    /// Where the page was small that now takes the whole place.
    private var growsFrom: CGRect?

    func showAllPages() {
        guard let id = shell.allPages else {
            guard let view = allPages else { return }
            allPages = nil
            let places = view.places
            view.close()
            // The page in view has its place again.
            arrange(nil)
            arrangePicture(from: layout, with: nil)
            // And one of them is the small picture again.
            if let picture, !picture.isHidden, let tab = picture.tab, let start = places[tab], motion.effects != .reduced,
                let spring = motion.layerSpring(.page)
            {
                picture.stopMoving()
                picture.grow(from: start, radius: LivePicture.radius, with: spring)
            }
            return
        }
        guard allPages?.chat != id else { return }
        allPages?.close()
        let small = picture.flatMap { picture in picture.isHidden ? nil : picture.tab.map { ($0, picture.frameOnScreen) } }
        let view = AllPagesView(id, shell: shell)
        view.chosen = { [weak self] in self?.choose($0, from: $1) }
        view.changed = { [weak self] in self?.arrange(nil) }
        allPages = view
        view.open(in: self, above: pages, over: layout.page, pageSize: layout.pageRest, from: small)
        arrange(nil)
    }

    /// One of them grows into the real page.
    private func choose(_ tab: TabID, from origin: ActionOrigin) {
        growsFrom = allPages?.place(of: tab)
        shell.allPages = nil
        allPages?.close()
        allPages = nil
        if shell.store.activeID == tab {
            arrange(motion.layerSpring(.page, from: origin))
        } else {
            shell.showPage(ofTask: tab, from: origin)
        }
        growsFrom = nil
        shell.stage?.focusPage()
    }

    // MARK: A look at a link

    private(set) var linkPeek: LinkPeekView?

    func showPeek(from origin: ActionOrigin) {
        arrangePeek(with: nil)
        if origin == .pointer || shell.peek != nil { focusPage() }
    }

    /// It is there while the page below it is in view.
    private func arrangePeek(with spring: LayerSpring?) {
        let id = shell.peek?.id
        if let view = linkPeek, view.id != id {
            linkPeek = nil
            view.leave()
        }
        guard let id else { return }
        if let linkPeek { return linkPeek.follow(over: layout.page, with: spring) }
        // It comes back with its tab at once. Only a new one comes from its link.
        let isNew = peekSeen != id
        peekSeen = id
        let point = isNew ? shell.presses.place.map { convert($0, from: nil) } : nil
        let link = point.map { CGRect(x: $0.x - layout.page.minX - 60, y: $0.y - layout.page.minY - 12, width: 120, height: 24) }
        let view = LinkPeekView(id, shell: shell, from: link)
        linkPeek = view
        addSubview(view, positioned: .above, relativeTo: allPages ?? pages)
        view.open(over: layout.page)
    }
    private var peekSeen: TabID?

    func endPeek(from origin: ActionOrigin, then end: @escaping () -> Void) {
        guard let view = linkPeek else { return end() }
        linkPeek = nil
        view.close(from: origin, then: end)
    }

    func growPeek(_ change: () -> Void) { grow(from: linkPeek?.pageOnStage, change) }

    /// The page that comes with `change` was in another window.
    /// - Parameter place: On the screen.
    func growPage(from place: CGRect?, _ change: () -> Void) {
        grow(from: place.flatMap { window?.convertFromScreen($0) }.map { convert($0, from: nil) }, change)
    }

    private func grow(from place: CGRect?, _ change: () -> Void) {
        growsFrom = place
        change()
        growsFrom = nil
    }

    // MARK: What the tasks do

    /// The AI button gets wider and narrower, and the live picture comes and goes, at any time.
    private func observeTasks() {
        let before = shell.sign.width
        withObservationTracking {
            _ = shell.sign.width
            _ = shell.isListOpen
            _ = shell.pictured
            _ = shell.chatWithPages
            _ = shell.inputHeight
            _ = ChatStatus.height(shell.shownChat)
        } onChange: { [weak self] in
            Task { @MainActor in self?.tasksChanged(from: before) }
        }
    }

    private func tasksChanged(from width: CGFloat) {
        guard !isAway else { return observeTasks() }
        if shell.sign.width != width, !shell.hasPanel, !shell.isExtensionOpen {
            arrange(motion.layerSpring(.makeRoom))
        } else if shell.isListOpen != layout.isListOpen {
            // The page got a chat or lost it.
            arrange(motion.panelSpring())
        } else {
            chat?.arrangeStatus(layout, with: nil)
            arrangePicture(from: layout, with: motion.layerSpring(.entry))
        }
        observeTasks()
    }

    /// Above the input of a task, at the top right of a full chat, or beside the row of the list that the pointer rests on.
    private func arrangePicture(from old: ShellLayout, grows: Bool = false, with spring: LayerSpring?) {
        guard let picture else { return }
        let hasPages = shell.chatWithPages != nil && layout.view != .start
        defer { chat?.arrangeReach(layout, with: old == layout ? nil : spring) }
        let status = ChatStatus.height(shell.shownChat)
        // Messages that wait stand between the input and the picture.
        let above = layout.picture(aboveInput: shell.inputHeight).offsetBy(
            dx: 0, dy: -status - (hasPages ? PageIcons.height + 6 : 0))
        var frame = layout.chatPicture ?? above
        if shell.isListOpen, layout.view != .chat || shell.taskUnderPointer != nil {
            let row = shell.hoveredTask.flatMap { list?.rows.frames[$0] }
            let height = (300 / above.width * above.height).rounded()
            let middle = layout.assistantPanel.minY + (row?.midY ?? 0)
            frame = CGRect(
                x: layout.assistantPanel.minX - 312,
                y: min(max(middle - height / 2, layout.card.minY + 8), layout.card.maxY - height - 8), width: 300, height: height)
        }
        let wanted = shell.pictured
        if layout.view != .start, !shell.isListOpen {
            let top =
                wanted != nil && layout.view == .page
                ? above.minY - 6
                : layout.input(height: shell.inputHeight).minY - status
                    - (hasPages && layout.view == .page ? PageIcons.height + 12 : 0)
            let room = layout.chat().maxY - top
            if layout.hasPanel || layout.view == .chat, shell.bottomHeight != room { shell.bottomHeight = room }
        }
        // It comes when the edge has arrived.
        guard !edgeIsMoving else { return }
        arrangePageIcons(below: layout.chatPicture, status: status, isShown: hasPages, from: old, with: spring)
        guard let wanted else {
            guard !picture.isHidden else { return }
            guard let spring, motion.effects != .reduced, old.hasPanel, !layout.hasPanel else {
                // The page it showed is in its own place now, or its work is over.
                if spring == nil || layout.view == .page && picture.tab == shell.store.activeID { return picture.hide() }
                return leave(picture)
            }
            // It goes out with the panel.
            return picture.move(
                to: picture.frame.offsetBy(dx: layout.chat().minX - layout.assistantPanel.minX, dy: 0), with: spring)
        }
        // Between a full chat and the panel it has another place, and does not cross the text on its way there.
        let isNew = picture.isHidden || picture.tab != wanted || old.view != layout.view
        if isNew { picture.stopMoving() }
        picture.show(wanted, at: layout.pageRest)
        picture.isHidden = false
        picture.alphaValue = 1
        guard isNew else { return picture.move(to: frame, with: spring) }
        if let spring, grows, motion.effects != .reduced {
            // The page that was in view becomes the picture of it.
            picture.frame = frame
            picture.grow(from: old.view == .page ? old.page : layout.page, radius: Theme.sheetRadius, with: spring)
        } else if let spring, !old.hasPanel, layout.view == .page, old.view == .page, motion.effects != .reduced {
            picture.frame = frame.offsetBy(dx: old.chat().minX - layout.assistantPanel.minX, dy: 0)
            picture.move(to: frame, with: spring)
        } else {
            picture.frame = frame
            picture.fadeIn(over: MotionToken.fade)
        }
    }

    /// The icons of all pages of the task, below the live picture. In the panel they stay also where there is none.
    private func arrangePageIcons(
        below chatPicture: CGRect?, status: CGFloat, isShown: Bool, from old: ShellLayout, with spring: LayerSpring?
    ) {
        guard isShown else {
            pageIcons?.isHidden = true
            return
        }
        let isNew = pageIcons?.isHidden != false || old.view != layout.view
        let view = pageIcons ?? HostView.of(PageIconsBelowPicture(shell: shell), motion, shell.space.look)
        if pageIcons == nil {
            pageIcons = view
            addSubview(view, positioned: .above, relativeTo: picture)
        }
        let input = layout.input(height: shell.inputHeight)
        let frame =
            chatPicture.map { CGRect(x: $0.minX, y: $0.maxY + 6, width: $0.width, height: PageIcons.height) }
            ?? CGRect(
                x: input.minX, y: input.minY - status - 10 - PageIcons.height, width: input.width, height: PageIcons.height)
        view.isHidden = false
        guard isNew else { return view.move(to: frame, with: spring) }
        view.frame = frame
        if spring != nil { view.fadeIn(over: MotionToken.fade) }
    }

    private func leave(_ picture: LivePicture) {
        let tab = picture.tab
        picture.fade(to: 0, over: MotionToken.fade)
        Task { [weak self, weak picture] in
            try? await Task.sleep(for: .seconds(MotionToken.fade))
            if let self, let picture, shell.pictured == nil, picture.tab == tab { picture.hide() }
        }
    }

    // MARK: The address

    /// The resting address and the open bar change places in one frame: what takes over is drawn before the other goes.
    private func handOverAddress() {
        bar.isLate = false
        bar.needsLayout = true
        bar.layoutSubtreeIfNeeded()
        veil.cover(shell.bar.isOpen && shell.bar.mode == .commands)
        // The command window lies above it and leaves it as it is.
        showAddress()
        if addressHead.isOverBar {
            if addressHead.superview !== self { addSubview(addressHead, positioned: .above, relativeTo: bar) }
        } else if addressHead.superview !== toolbar {
            toolbar.addSubview(addressHead, positioned: .above, relativeTo: address)
        }
        addressHead.handOver(in: layout)
        pages.handOverAddress()
        lookForPointer()
        if !address.isHidden { address.layoutSubtreeIfNeeded() }
    }

    /// Side by side each page has its own. Only while one of them is typed in, the shared one stands in its place.
    private func showAddress() {
        let isDivided = layout.split != nil
        if shell.isDivided != isDivided { shell.isDivided = isDivided }
        address.isHidden = shell.isAddressOut || isDivided
        addressHead.isHidden = isDivided && !shell.isAddressOut
    }

    func isInBar(_ view: NSView) -> Bool { view.isDescendant(of: bar) }

    func lookForPointer() {
        address.lookForPointer()
        pages.lookForPointer()
    }

    /// The rows moved below a pointer that did not. It is told anew what it is on, so the next cross is there for the
    /// next click: now, and once the rows are at rest.
    func pointAgain() {
        Task { [weak self] in
            for pause in [40, 300] {
                try? await Task.sleep(for: .milliseconds(pause))
                guard let self, let window, window.isVisible else { return }
                guard NSApp.isActive || (window as? BrowserWindow)?.pretendPointer != nil else { return }
                let place = window.mouseLocationOutsideOfEventStream
                guard tabs.bounds.contains(tabs.convert(place, from: nil)),
                    var listener = hitTest(superview?.convert(place, from: nil) ?? .zero),
                    let event = NSEvent.mouseEvent(
                        with: .mouseMoved, location: place, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                        windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0)
                else { return }
                while listener.trackingAreas.isEmpty, listener !== self, let next = listener.superview { listener = next }
                for case let owner as NSResponder in listener.trackingAreas.map(\.owner) { owner.mouseMoved(with: event) }
            }
        }
    }

    // MARK: Arranging

    func arrange(_ spring: LayerSpring?) { arrange(spring, isLive: false) }

    /// The diagram that lies over the window.
    private(set) var large: LargeDiagramView?

    func showLarge(_ diagram: LargeDiagramModel, from place: NSView) {
        large?.close()
        let view = LargeDiagramView(diagram, shell: shell)
        view.closed = { [weak self, weak view] in if self?.large === view { self?.large = nil } }
        large = view
        // What Selancar says and the command window stay above it.
        view.open(in: self, below: notice, from: place.convert(place.visibleRect, to: self))
    }

    private var tabBefore: TabID?
    private lazy var tabsBefore = shell.look.tabs

    private func arrange(_ spring: LayerSpring?, isLive: Bool) {
        // It is arranged once, when it comes back.
        guard !isAway else { return }
        let old = layout
        layout = shell.layout(in: bounds.size)
        // Only the edge is on its way, and all the rest has its place when that has arrived.
        if edgeIsMoving, layout == old, tabBefore == shell.store.activeID { return }
        generation += 1
        letPanelsGo()
        // What is open already is there at once when somebody goes to it. Only what opens and closes may fade.
        let isOtherTab = tabBefore != shell.store.activeID
        tabBefore = shell.store.activeID
        if isOtherTab { showsPage() }
        let staysNew = newTab != nil && layout.view == .page && layout.split == nil
        // Nothing moves then, and only the ink of two bars says it.
        if isOtherTab, let split = layout.split, split.id == old.split?.id, let id = layout.activePane {
            shell.name(ofPage: id).map(shell.announce)
        }
        endEdge()
        let edge = isLive ? nil : crossing(from: old, with: spring)
        // Between a page and the full chat nothing else moves.
        let spring = Set([old.view, layout.view]) == [.page, .chat] ? nil : spring
        let leavesPage = edge != nil && layout.view == .chat
        edgeIsMoving = edge != nil
        // A page beside the sidebar and the panel has its new place and size at once. Only those two are on their way. A new
        // tab and a full chat make room with them, as one piece: their middle goes where it belongs and never jumps.
        let isOtherSize =
            old.view == layout.view
            && (old.card != layout.card || old.page != layout.page || old.tabs != layout.tabs || old.split != layout.split)
        let isSameWindow = old.window == layout.window && old.tabs == layout.tabs && !isOtherTab
        let makesRoom =
            isOtherSize && isSameWindow && layout.view != .page && old.isEditorBeside == layout.isEditorBeside
        let beside = isOtherSize && !makesRoom ? nil : spring
        // Something that only fades in would show the bare ground where the page was.
        let fades =
            motion.effects == .reduced && layout != old && layout.window == old.window && !isOtherTab && !isOtherSize
        // The panel stands beside a page. In a full chat the chat is what is beside.
        let inPanel = layout.view == .page ? spring : beside
        arrangeOldSheet(from: old, isSameWindow: isSameWindow, with: spring)
        checkPanel?.follow(over: layout.page, with: nil)
        // They belong to the page place of this tab and to the chat beside it.
        if let view = allPages {
            if layout.view != .page || isOtherTab || shell.chatID != view.chat {
                shell.allPages = nil
                allPages = nil
                view.close()
            } else {
                view.follow(over: layout.page, pageSize: layout.pageRest, with: beside)
            }
        }
        // Its page has to leave the panel before it takes its place as a tab.
        arrangePeek(with: beside)
        dragArea.fill(bounds)
        frameGround.fill(bounds)
        background.fill(bounds)
        backstage.fill(bounds)
        bar.fill(bounds)
        veil.fill(bounds)
        picker.fill(bounds)
        sitePanel.fill(bounds)
        labelArea.fill(bounds)
        glanceArea.fill(bounds)
        notice.fill(bounds)
        driven.fill(bounds)
        large?.fill(bounds)
        // It belongs to its chat, and goes when that does.
        if let large, shell.shownChat?.id != large.chat { large.close() }
        tools.fill(bounds)
        pages.fill(bounds)
        toolbar.fill(bounds)
        tabPlace.fill(bounds)
        makeOrRemoveChat(spring)
        // An extension has the panel also without AI.
        if panelEdge == nil, layout.isExtensionOpen {
            let edge = SurfaceEdge(of: .panel, shell: shell)
            panelEdge = edge
            addSubview(edge, positioned: .above, relativeTo: input)
        }
        // AI and an extension change places: the surface stays, and only what is on it is another.
        let trades = old.view == .page && layout.view == .page && old.hasPanel && layout.hasPanel
        let toExtension = trades && layout.isExtensionOpen && !old.isExtensionOpen
        let fromExtension = trades && old.isExtensionOpen && !layout.isExtensionOpen
        let panelSpring = toExtension || fromExtension ? nil : inPanel

        panelEdge?.isHidden = !layout.hasPanel
        panelEdge?.move(to: layout.panelEdge, with: beside)
        [sidebar, sidebarGround, profileGlow].forEach { $0.isHidden = false }
        barGlow.isHidden = layout.tabs == .vertical || layout.tabBadgeWidth == 0
        barGlow.fill(
            CGRect(x: 0, y: 0, width: min(bounds.width, layout.tabBadge.maxX + 220), height: ShellLayout.tabRow))
        barGlow.stand(behind: layout.tabBadge.midX)
        profiles.isHidden = !layout.hasProfileRow || !(layout.isSidebarShown || old.isSidebarShown)
        sidebarEdge.isHidden = !layout.isSidebarShown
        sidebarEdge.move(to: layout.sidebarEdge, with: beside)
        sidebar.move(to: layout.sidebar, with: spring)
        sidebarGround.move(to: layout.sidebar, with: spring)
        sidebarGround.keepGround(with: spring)
        profileGlow.move(to: layout.sidebar, with: spring)
        figure.move(to: layout.sidebar, with: spring)
        figure.isHidden = sidebar.isHidden
        barPicture.isHidden = layout.tabs == .vertical
        barPicture.fill(CGRect(x: 0, y: 0, width: bounds.width, height: ShellLayout.tabRow + PictureGround.fade))
        let tradesTabs = tabsBefore != shell.look.tabs
        tabsBefore = shell.look.tabs
        // On top they get narrower one by one, inside a view that is as large as it will be.
        tabs.move(
            to: layout.tabArea(contentWidth: tabContentWidth), with: tradesTabs || layout.tabs == .horizontal ? nil : spring)
        profiles.move(to: layout.profileRow, with: tradesTabs ? nil : spring)
        if tradesTabs { (window as? BrowserWindow)?.fitTitleBar() }
        tabBar.isHidden = layout.tabs == .vertical
        tabBar.fill(layout.tabBar)
        tabBadge.isHidden = layout.tabBadgeWidth == 0
        tabBadge.fill(Self.reach(layout.tabBadge))
        arrangePlayer(from: old, with: tradesTabs ? nil : spring, beside: beside)
        // From the side to the top, or back.
        if tradesTabs, spring != nil { tabs.fadeIn(over: MotionToken.fade) }
        sidebarButton.move(to: Self.reach(layout.sidebarButton), with: spring)
        // Beside the window buttons it stays in view, also in front of a sidebar that slid out.
        sidebarButton.isHidden = !layout.hasSidebarButton
        if fades, layout.isSidebarShown, !old.isSidebarShown {
            [sidebar, sidebarGround, profileGlow, figure, tabs, profiles].forEach { $0.fadeIn(over: MotionToken.fade) }
        }
        // The letters of the profiles come or go before the buttons, which only go to their new place.
        let step = (ShellLayout.button + Corner.gap) * CGFloat(lettersBefore - shell.letters)
        lettersBefore = shell.letters
        navigation.move(to: Self.reach(layout.navigation), with: beside, shift: CGPoint(x: step, y: 0))
        for view in [navigation, tabs] as [NSView] { view.isHidden = shell.isLinkWindow }
        tail?.move(to: layout.tail, with: beside)
        arrangeAddress(from: old, with: beside)
        // What these show follows the view. SwiftUI would draw all of them on every frame of the movement for that.
        if spring != nil, layout.view != old.view || layout.isAssistantOpen != old.isAssistantOpen {
            if beside != nil { navigation.dissolve() }
            input.dissolveButtons()
        }
        if !leavesPage { sidePanel.arrange(layout, trades: toExtension || fromExtension, with: spring, motion: motion) }
        if let button = assistantButton {
            // It hangs at its right edge. What it says fades there while the address beside it makes room.
            let frame = Self.reach(layout.assistantButton)
            button.move(to: frame, with: beside, shift: CGPoint(x: button.frame.width - frame.width, y: 0))
        }

        sheet.move(to: layout.sheet, with: beside)
        sheet.toolbarBottom = layout.toolbarBottom
        sheet.border = layout.tabs == .vertical ? Theme.sheetEdge : nil
        rim.isHidden = layout.tabs == .vertical
        rim.move(to: layout.sheet, with: beside)
        sheetGround.move(to: layout.sheet, with: beside)
        sheetGround.keepGround(with: beside)
        tint.move(
            to: CGRect(
                x: layout.sheet.minX, y: layout.sheet.minY, width: layout.sheet.width,
                height: layout.toolbarOfSheet), with: beside)
        arrangeStart(from: old, with: beside)
        // From the live picture to the page itself, and back.
        let active = layout.view == .page ? shell.store.activeID : nil
        let grows =
            spring != nil && motion.effects != .reduced && picture?.isLive == true && picture?.isHidden == false
            && picture?.tab == active
        if let start = growsFrom, let spring, motion.effects != .reduced {
            pages.arrange(layout, growing: start, with: spring)
        } else if grows, let spring, let picture {
            pages.arrange(layout, growing: picture.frameOnScreen, with: spring)
        } else if let edge {
            // The page is below the edge as it was, or as it will be.
            if !leavesPage {
                if shell.pictured == nil { picture?.hide() }
                pages.arrange(layout, .none)
            }
            pages.crossToolbar(leaves: leavesPage, below: layout.card.minY, over: edge.duration)
        } else {
            let stays = layout.window == old.window && !isOtherTab
            pages.arrange(layout, preview: holder.preview, isLive ? .live : stays ? .fit : .none)
        }
        showTint()
        if let edge {
            chat?.cross(layout, from: old, with: edge, motion: motion)
            toolbar.dissolve(over: edge.duration, .middle)
            if layout.tabs == .horizontal { tabPlace.dissolve(over: edge.duration, .middle) }
            for view in [picture, pageIcons] as [NSView?] { view?.fade(to: 0, over: edge.duration / 3) }
        } else {
            chat?.arrange(layout, from: fromExtension ? layout : old, with: panelSpring, fades: fades, motion: motion)
            if toExtension { chat?.isHidden = true }
            if fromExtension, layout.isAssistantOpen, !layout.isListOpen, spring != nil { chat?.fadeInWords() }
        }
        list?.arrange(
            layout, from: old,
            trades: tradesPanel(old) || (toExtension && old.isListOpen) || (fromExtension && layout.isListOpen),
            with: spring, motion: motion)
        arrangePicture(from: old, grows: pageBefore != nil && pageBefore == shell.pictured && pageBefore != active, with: spring)
        pageBefore = active
        arrangeShadow(from: old, with: spring, behind: edge)
        // It goes with the edge, as one piece.
        input.arrange(layout, with: edge ?? panelSpring, fades: fades || (fromExtension && spring != nil))
        if let edge { input.dissolveButtons(over: edge.duration, .middle) }
        glow.isReduced = motion.effects == .reduced
        if isOtherTab, spring == nil { glow.jump() }
        backdrop.arrange(layout, stays: staysNew, with: beside)
        pages.alphaValue = staysNew ? 0 : 1
        customizing.arrange(layout, with: beside)
        glow.isPlain = isGlowOff
        if !staysNew {
            glow.arrange(layout, input: layout.input(height: shell.inputHeight), with: edge ?? inPanel, behind: edge)
        }

        if let edge {
            let current = generation
            DispatchQueue.main.asyncAfter(deadline: .now() + edge.duration) { [weak self] in
                guard let self, current == generation else { return }
                edgeIsMoving = false
                arrange(nil)
                pageIcons?.fadeIn(over: MotionToken.fade)
                if layout.view == .chat { chat?.showActions() }
            }
            return
        }
        let current = generation
        if let spring {
            let waits = isSameWindow && holdPanels(from: old)
            DispatchQueue.main.asyncAfter(deadline: .now() + spring.duration + (waits ? Self.pagePatience : 0)) { [weak self] in
                self?.rest(after: current)
            }
        } else {
            rest()
        }
    }

    /// Core Animation starts a movement when the work of this moment is done. The first time a panel opens that is a while
    /// after the click on a slow Mac, and then the movement is over later too. Never longer than two seconds.
    private func rest(after movement: Int, patience: Int = 100) {
        guard movement == generation else { return }
        let moving: [NSView?] = [oldSheet, sheet, sidebar, list, chat, sidePanel]
        guard patience > 0, moving.contains(where: { $0?.isHidden == false && $0?.isMovingOnScreen == true }) else {
            return rest()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) { [weak self] in
            self?.rest(after: movement, patience: patience - 1)
        }
    }

    // MARK: From a new tab to its page

    /// It is over when its page has something to show, or when another tab is in view.
    private var newTab: Task<Void, Never>?

    /// The logo and the input are gone and the address bar says where it goes, but its ground stays: a page that has nothing yet
    /// would be a white flash.
    func keepGround(until page: PageModel) {
        showsPage()
        // The pages of Selancar itself are there at once.
        guard !(page.engine is OwnTab) else { return }
        newTab = Task { [weak self] in
            await page.hasFirstPicture()
            guard !Task.isCancelled, let self else { return }
            showsPage()
            arrange(nil)
        }
    }

    private func showsPage() {
        newTab?.cancel()
        newTab = nil
    }

    // MARK: Between a page and the full chat

    /// Until it has arrived, the page below it stays as it is.
    private var edgeIsMoving = false

    /// The one movement there is then: the left edge of the chat over the page. Nil when it is there at once.
    private func crossing(from old: ShellLayout, with spring: LayerSpring?) -> LayerSpring? {
        guard Set([old.view, layout.view]) == [.page, .chat], motion.effects != .reduced, chat != nil, growsFrom == nil,
            old.window == layout.window, old.tabs == layout.tabs, old.sidebar == layout.sidebar, !old.isListOpen,
            !layout.isListOpen
        else { return nil }
        return spring
    }

    /// The picture of the page went when the edge set off. It comes anew, by a fade.
    private func endEdge() {
        edgeIsMoving = false
        for view in [picture, pageIcons] as [NSView?] {
            guard let view, view.alphaValue == 0 else { continue }
            view.isHidden = true
            view.alphaValue = 1
        }
    }

    /// Where a click counts for buttons.
    private static func reach(_ frame: CGRect) -> CGRect {
        frame.insetBy(dx: -ShellLayout.buttonReach, dy: -ShellLayout.buttonReach)
    }

    // MARK: Beside the sidebar and the panel

    /// Opening beside a page: it has its new size at the click, and what was there stays until the sidebar or the panel is
    /// over it. Closing, the finished page lies below them.
    private func arrangeOldSheet(from old: ShellLayout, isSameWindow: Bool, with spring: LayerSpring?) {
        let opens =
            spring != nil && isSameWindow && old.view == .page && layout.view == .page
            && layout.sheet.width < old.sheet.width
        // Pressed again on the way, it still has what stood there first.
        if opens, oldSheet.isHidden { oldSheet.keep(old, tint: tint.color, pages: pages.places) }
        if !isSameWindow || layout.view != .page { oldSheet.forget() }
        oldSheet.follow(layout, with: spring)
        pages.keepsOld = opens
        pages.isUncovered = spring != nil && isSameWindow && layout.view == .page && old.sidebar.maxX > layout.sidebar.maxX
    }

    /// How long a panel that closes waits for the page below it, in seconds. After that the page's own color is there.
    private static let pagePatience = 0.1
    private var heldPanels: [CALayer] = []

    /// The page needs a moment to draw what was below the sidebar or the panel. They stand still for it, and go on from
    /// there. Everything that is on its way with them waits too, or the edges would come apart.
    /// - Returns: Whether something waits.
    private func holdPanels(from old: ShellLayout) -> Bool {
        guard old.view == .page, layout.view == .page, layout.page.width > old.page.width, pages.isFitting else { return false }
        var views: [NSView?] = [oldSheet]
        if old.hasPanel, !layout.hasPanel { views += [chat, list, sidePanel, input, picture, pageIcons, panelShadow] }
        if old.isSidebarOpen, !layout.isSidebarOpen {
            views += [sidebar, sidebarGround, profileGlow, figure, tabs, profiles, player, sidebarButton]
        }
        guard views.count > 1 else { return false }
        heldPanels = views.compactMap { $0?.layer }
        for layer in heldPanels {
            let now = layer.convertTime(CACurrentMediaTime(), from: nil)
            layer.speed = 0
            layer.timeOffset = now
        }
        let current = generation, end = ContinuousClock.now + .seconds(Self.pagePatience)
        Task { [weak self] in
            while let self, current == generation, pages.isFitting, ContinuousClock.now < end {
                try? await Task.sleep(for: .milliseconds(4))
            }
            if let self, current == generation { letPanelsGo() }
        }
        return true
    }

    private func letPanelsGo() {
        for layer in heldPanels {
            let stopped = layer.timeOffset
            (layer.speed, layer.timeOffset, layer.beginTime) = (1, 0, 0)
            layer.beginTime = layer.convertTime(CACurrentMediaTime(), from: nil) - stopped
        }
        heldPanels = []
    }

    /// After a movement: what cannot be seen stops drawing, and the page takes its final size.
    private func rest() {
        [sidebar, sidebarGround, profileGlow].forEach { $0.isHidden = !layout.isSidebarShown }
        tabs.isHidden = layout.tabs == .vertical && !layout.isSidebarShown
        profiles.isHidden = !layout.hasProfileRow || !layout.isSidebarShown
        player.isHidden = !layout.isSidebarShown && !shell.media.hangs
        start.isHidden = layout.view != .start
        backdrop.rest()
        letPanelsGo()
        oldSheet.forget()
        sidePanel.rest(isOpen: layout.isExtensionOpen)
        chat?.isHidden = layout.view == .start || (layout.view == .page && (!layout.isAssistantOpen || layout.isListOpen))
        list?.isHidden = !layout.isListOpen
        if let picture, shell.pictured == nil, !picture.isHidden, !layout.hasPanel, layout.view != .chat { picture.hide() }
        panelShadow.isHidden = !layout.isPanelFloating
        input.isHidden = layout.view == .page && !layout.isAssistantOpen
        if holder.item == nil, !isFollowingHand { pages.rest() }
        if layout.view == .page, shell.bar.rowsAtRest.isEmpty { warmUp() }
    }

    /// What people open next is built once while nothing happens, so the first time is as quick as the others.
    private func warmUp() {
        warming?.cancel()
        warming = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            self?.shell.readyBar()
        }
    }

    /// The chat and the list are in the same place, before and now, so one takes over from the other.
    private func tradesPanel(_ old: ShellLayout) -> Bool {
        old.isListOpen != layout.isListOpen && old.isAssistantOpen && layout.isAssistantOpen
    }

    private func arrangeShadow(from old: ShellLayout, with spring: LayerSpring?, behind edge: LayerSpring?) {
        guard layout.isPanelFloating || old.isPanelFloating || !panelShadow.isHidden else { return }
        if let third = edge.map({ $0.duration / 3 }) {
            if layout.isPanelFloating { panelShadow.frame = layout.assistantPanel }
            if panelShadow.isHidden { (panelShadow.isHidden, panelShadow.alphaValue) = (false, 0) }
            return panelShadow.fade(
                to: layout.isPanelFloating ? 1 : 0, over: third, after: layout.isPanelFloating ? third * 2 : 0)
        }
        if layout.isPanelFloating {
            if panelShadow.isHidden {
                panelShadow.frame = old.hasPanel ? layout.assistantPanel : old.list()
                panelShadow.isHidden = false
            }
            panelShadow.fade(to: 1, over: nil)
        }
        panelShadow.move(to: layout.hasPanel ? layout.assistantPanel : layout.list(), with: spring)
        if !layout.isPanelFloating { panelShadow.fade(to: 0, over: spring == nil ? nil : MotionToken.dissolve) }
    }

    /// The row of the list of tasks under a point.
    func task(at point: CGPoint) -> ChatID? { list?.task(at: point) }
    func aim(atTask id: ChatID?) { if let rows = list?.rows, rows.aimedAt != id { rows.aimedAt = id } }

    // MARK: What plays

    private func arrangePlayer(from old: ShellLayout, with spring: LayerSpring?, beside: LayerSpring?) {
        // The sidebar shows it now.
        if layout.isSidebarOpen { shell.media.closePanel() }
        for (button, frame) in [
            (mediaButton, layout.hasMediaButton ? layout.mediaButton : .zero), (keptButtons, layout.keptButtons),
        ] {
            let isThere = frame.width > 0, isNew = button.isHidden && isThere
            button.isHidden = !isThere
            guard isThere else { continue }
            button.move(to: Self.reach(frame), with: isNew ? nil : beside)
            if isNew { button.fadeIn(over: MotionToken.fade) }
        }
        if shell.media.hangs {
            player.move(to: layout.playerBelowButton, with: nil)
        } else {
            if layout.isSidebarShown || old.isSidebarShown { player.isHidden = false }
            player.move(to: layout.playerInSidebar, with: spring)
        }
    }

    func showPlayer(_ isOpen: Bool) {
        layout = shell.layout(in: bounds.size)
        if isOpen {
            player.move(to: layout.playerBelowButton, with: nil)
            player.isHidden = false
            player.layoutSubtreeIfNeeded()
            player.fadeIn(over: MotionToken.fade)
        } else {
            player.fade(to: 0, over: MotionToken.fade)
            DispatchQueue.main.asyncAfter(deadline: .now() + MotionToken.fade) { [weak self] in
                guard let self, !shell.media.isPanelOpen else { return }
                shell.media.panelIsGone()
                player.isHidden = true
                player.fade(to: 1, over: nil)
                arrange(nil)
            }
        }
    }

    /// Only the player itself. What is free above or below it is for the tabs and the page.
    private var playerArea: CGRect {
        guard !player.isHidden, !shell.media.rows.isEmpty else { return .zero }
        let height = min(shell.media.height, player.frame.height)
        var area = player.frame
        if !shell.media.hangs { area.origin.y = area.maxY - height }
        area.size.height = height
        return area
    }

    func isInPlayer(_ event: NSEvent) -> Bool {
        guard event.window === window else { return false }
        let point = convert(event.locationInWindow, from: nil)
        return playerArea.contains(point) || mediaButton.frame.contains(point)
    }

    /// The person uses the card beside a tile, with the pointer or the keyboard.
    func isInGlance(_ event: NSEvent) -> Bool {
        guard shell.glance.isShown, event.window === window else { return false }
        if event.type == .keyDown { return (window?.firstResponder as? NSView)?.isDescendant(of: glanceArea) == true }
        return shell.glance.drawn.contains(convert(event.locationInWindow, from: nil))
    }

    /// Tab goes from the tile into its card.
    func focusGlance() {
        shell.glance.hasKeyboard = true
        window?.makeFirstResponder(glanceArea)
        window?.selectKeyView(following: glanceArea)
    }

    func focusPlayer() { if !isAway { window?.makeFirstResponder(player) } }

    /// Where the page is on the screen, for a video that leaves it.
    var pageOnScreen: CGRect? { window?.convertToScreen(convert(layout.page, to: nil)) }

    // MARK: Pages

    var pageArea: CGRect { layout.page }

    /// The bars of the upper pages are parts of the toolbar, so their empty space belongs to the window.
    private func foldsPage(at point: CGPoint) -> Bool {
        guard let split = layout.split,
            let id = layout.paneBars.first(where: { $0.value.isOnTop && $0.value.frame.contains(point) })?.key, split.canFold(id)
        else { return false }
        shell.foldPage(id, from: .pointer)
        return true
    }

    /// Only the pages and their bars.
    func arrangePages(_ movement: PageHostView.Movement) {
        let old = layout
        layout = shell.layout(in: bounds.size)
        if layout != old { arrangeAddress(from: old, with: movement.spring) }
        pages.arrange(layout, preview: holder.preview, movement)
        showTint()
    }

    /// With Increase Contrast some colors are none for a bar.
    private func followContrast() {
        withObservationTracking {
            _ = DisplayNeeds.shared.increasesContrast
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.showTint()
                self?.followContrast()
            }
        }
    }

    /// The toolbar and the open tab on top have the color of the page right below. Side by side each bar is one sheet with
    /// its own page, what the window has at the ends of the toolbar stands on those sheets, and the tab has the color of the
    /// theme, as the ground they lie on.
    func showTint() {
        let isOne = layout.view == .page && layout.split == nil && newTab == nil
        let color = isOne ? shell.barColor(pages.tint) : nil
        if shell.toolbarTint != color { shell.toolbarTint = color }
        var ends = ShellModel.EndTints(start: color, end: color)
        if layout.view == .page, layout.split != nil {
            let panes = layout.panesAtEnds
            ends = .init(start: shell.barColor(pages.tint(of: panes.start)), end: shell.barColor(pages.tint(of: panes.end)))
        }
        if shell.toolbarEndTints != ends { shell.toolbarEndTints = ends }
        tint.color = color
        address.tint = color
    }

    /// The address and what is beside it, wherever the pages leave room for it.
    private func arrangeAddress(from old: ShellLayout, with spring: LayerSpring?) {
        showAddress()
        // Out of sight while each page has its own. One that is alone again takes its address along.
        address.arrange(layout, with: layout.split == nil ? spring : nil)
        addressHead.arrange(layout, with: layout.split == nil ? spring : nil)
        if (old.split == nil) != (layout.split == nil) {
            navigation.move(to: Self.reach(layout.navigation), with: nil)
        }
        extensions.move(to: Self.reach(layout.extensionButtons), with: spring)
        extensions.isHidden = layout.visibleExtensions == 0
    }

    /// The pages go back to where they belong after something was held over them.
    func settlePages() { arrange(motion.layerSpring(.makeRoom)) }

    @discardableResult
    func hold(_ item: HeldPage, lead: TabID? = nil, at point: CGPoint) -> Bool {
        let point = convert(point, from: nil)
        shell.cancelHold = { [weak self] in self?.holder.cancel() }
        peek.pointer(at: point)
        return holder.hold(item, lead: lead, at: point)
    }

    @discardableResult
    func letGo(drops: Bool) -> Bool {
        shell.cancelHold = nil
        return holder.letGo(drops: drops)
    }

    /// Where a page of a split view is taken out. Its bar is right below the tabs, so that one does not count.
    func isOverTabList(_ point: CGPoint) -> Bool {
        layout.tabs == .horizontal ? point.y < ShellLayout.tabRow : isOverTabs(point)
    }

    func isOverTabs(_ point: CGPoint) -> Bool {
        switch layout.tabs {
        case .vertical: layout.isSidebarShown && layout.sidebar.insetBy(dx: -4, dy: -ShellLayout.margin).contains(point)
        case .horizontal: point.y < ShellLayout.tabRow + 16
        }
    }

    private var isFollowingHand = false

    func followHand() {
        isFollowingHand = true
        arrange(nil, isLive: true)
    }

    func finishResizing() {
        isFollowingHand = false
        pages.rest()
    }

    func settlePeek() { peek.settle() }

    /// For looking at the app without a real pointer.
    func pointer(at point: CGPoint) { peek.pointer(at: point) }

    private func arrangeStart(from old: ShellLayout, with spring: LayerSpring?) {
        let isShown = layout.view == .start
        // It is laid out anew around its middle.
        let shift = isShown && old.view == .start ? (old.card.width - layout.card.width) / 2 : 0
        start.move(to: layout.card, with: spring, shift: CGPoint(x: shift, y: 0))
        if isShown { start.isHidden = false }
        start.fade(to: isShown ? 1 : 0, over: spring == nil ? nil : isShown ? 0.24 : 0.12)
        tabs.isHidden = false
    }

    /// The open tab on top stands on the right corner of the sheet, which is square below it.
    func tab(_ id: TabID, coversCorner covers: Bool) {
        guard covers || cornerTab == id else { return }
        cornerTab = covers ? id : nil
        for view in [sheet, sheetGround, rim] { view.corners = covers ? .all.subtracting(.layerMaxXMinYCorner) : .all }
        tint.corners = covers ? .layerMinXMinYCorner : .upper
    }
    private var cornerTab: TabID?

    private var tabContentWidth: CGFloat {
        guard layout.tabs == .horizontal else { return 0 }
        return TabArea.arrangement(for: shell).frames(shell.store.outline).size.width
    }

    /// The row on top is only as wide as its tabs, so the space beside them still moves the window.
    func fitTabs() {
        guard layout.tabs == .horizontal else { return }
        tabs.fill(layout.tabArea(contentWidth: tabContentWidth))
    }

    // MARK: AI comes and goes

    private func makeOrRemoveChat(_ spring: LayerSpring?) {
        if let chats = shell.chats, chat == nil {
            let surface = ChatSurface(shell: shell, chats: chats)
            chat = surface
            surface.moved = { [unowned self] in chatMoved(isByHand: $0) }
            addSubview(surface, positioned: .below, relativeTo: backdrop)
            let list = TaskListSurface(shell: shell, chats: chats)
            self.list = list
            list.frame = layout.list()
            addSubview(list, positioned: .above, relativeTo: surface)
            let picture = LivePicture(shell: shell)
            self.picture = picture
            addSubview(picture, positioned: .above, relativeTo: input)
            panelEdge?.removeFromSuperview()
            let edge = SurfaceEdge(of: .panel, shell: shell)
            panelEdge = edge
            addSubview(edge, positioned: .above, relativeTo: picture)
            surface.frame = layout.chat()
            surface.alphaValue = 0

            let button = HostView(
                rootView: AssistantButton(shell: shell).stageEnvironment(
                    motion, shell.space.look,
                    tint: { [unowned shell] in shell.hasPanel || shell.isExtensionOpen ? nil : shell.toolbarEndTints.end }))
            button.name = "AssistantButton"
            button.frame = Self.reach(layout.assistantButton)
            assistantButton = button
            addSubview(button, positioned: .below, relativeTo: sidebar)
            if spring != nil { button.fadeIn(over: MotionToken.fade) }
        } else if shell.chats == nil, let chat {
            self.chat = nil
            picture?.hide()
            pageIcons?.removeFromSuperview()
            pageIcons = nil
            for view in [list, picture, panelEdge] as [NSView?] { view?.removeFromSuperview() }
            (list, picture, panelEdge) = (nil, nil, nil)
            panelShadow.isHidden = true
            let button = assistantButton
            assistantButton = nil
            guard let spring, !chat.isHidden else {
                chat.removeFromSuperview()
                button?.removeFromSuperview()
                return
            }
            // They leave on their own layers. Nothing of them can be clicked or read any more.
            for view in [chat, button].compactMap({ $0 }) { view.setAccessibilityHidden(true) }
            button?.fade(to: 0, over: MotionToken.fade)
            chat.leave(layout, with: spring)
            DispatchQueue.main.asyncAfter(deadline: .now() + spring.duration) {
                chat.removeFromSuperview()
                button?.removeFromSuperview()
            }
        }
    }

    // MARK: Keyboard

    func focusInput(selectingAll: Bool) {
        guard !isAway else { return }
        input.isHidden = false
        // What is typed next goes behind the words that are to be changed, and not before they are there.
        input.takeOver()
        window?.makeFirstResponder(input.text)
        if selectingAll { input.text.selectAll(nil) } else { input.text.moveToEndOfDocument(nil) }
    }

    func focusPage() {
        guard !isAway else { return }
        if shell.view == .page, let page = shell.peekPage ?? shell.store.activePage {
            page.engine.focus()
        } else {
            releaseFocus()
        }
    }

    func focusTabs() {
        guard !isAway else { return }
        tabs.isHidden = false
        window?.makeFirstResponder(tabs)
    }

    func releaseFocus() { if !isAway { window?.makeFirstResponder(nil) } }

    /// The list grows out of the corner that touches the input.
    func focusTasks() {
        guard !isAway else { return }
        list?.isHidden = false
        list?.focus()
    }

    var isPanelFocused: Bool {
        guard let view = window?.firstResponder as? NSView else { return false }
        return view.isDescendant(of: input) || list.map(view.isDescendant(of:)) == true
    }

    func showPicker() {
        let frame = PickerView.frame(in: layout, shell: shell)
        let goesUp = frame.midY < PickerView.anchor(in: layout, shell: shell).midY
        picker.pop(
            from: 0.96, at: CGPoint(x: frame.minX, y: goesUp ? frame.maxY : frame.minY), with: motion.layerSpring(.picker),
            fade: MotionToken.fade)
    }

    func removeMention() { input.removeMention() }
    func insert(_ text: String) { input.insert(text) }

    // MARK: Where a command goes

    /// Where the first letter of a command stands.
    var wordsInCommands: CGPoint? {
        guard motion.effects != .reduced else { return nil }
        let box = CommandBarView.inputFrame(in: layout, shell: shell)
        return CGPoint(x: box.minX + CommandBarView.textStart, y: (box.midY - 9).rounded())
    }

    func sendCommand(_ text: String, from words: CGPoint) {
        let isKey = NSApp.currentEvent?.type == .keyDown
        deck.leave(
            text, from: .words(words), width: bubbleWidth, chat: shell.view == .start ? nil : shell.chatID,
            after: shell.chat?.entries.last?.id ?? -1, origin: isKey ? .keyboard : .pointer, above: input)
    }

    // MARK: Messages on their way

    private(set) lazy var deck = FlightDeck(on: self, flights: shell.flights, motion: motion)

    func willSend() {
        guard motion.effects != .reduced, layout.view == .chat || layout.isAssistantOpen, let chat = shell.shownChat else {
            return
        }
        shell.reading(of: chat).willChange(on: Theme.pageLayer)
    }

    func sendTyped(_ text: String) {
        guard input.isShowing(text) else { return }
        let id = shell.view == .start ? nil : shell.chatID
        let isKey = NSApp.currentEvent?.type == .keyDown
        deck.leave(
            text, from: .words(convert(CGPoint.zero, from: input.text)), width: bubbleWidth, chat: id,
            after: shell.chat?.entries.last?.id ?? -1, origin: isKey ? .keyboard : .pointer, above: input)
        // The words are in one place at a time.
        input.empty()
    }

    func sendFromCard(_ text: String, from place: CGRect) {
        guard let chat, let shown = shell.shownChat else { return }
        let button = CGRect(origin: chat.onStage(place.origin), size: place.size)
        guard messageArea.contains(button) else { return }
        deck.leave(
            text, from: .button(button), width: bubbleWidth, chat: shown.id, after: shown.entries.last?.id ?? -1,
            origin: NSApp.currentEvent?.type == .keyDown ? .keyboard : .pointer, above: input)
    }

    func sendChosen(_ text: String, from place: CGRect, entry: Int) {
        guard let chat, let id = shell.shownChat?.id else { return }
        let button = CGRect(origin: chat.onStage(place.origin), size: place.size)
        willSend()
        guard messageArea.contains(button) else { return }
        deck.leave(
            text, from: .button(button), width: bubbleWidth, chat: id, after: entry - 1, entry: entry,
            origin: NSApp.currentEvent?.type == .keyDown ? .keyboard : .pointer, above: input)
    }

    /// Of the chat as it is, or as it will be when a new tab becomes one.
    private var bubbleWidth: CGFloat {
        if layout.view != .start, let width = shell.shownChat.flatMap({ shell.reading(of: $0).width }) {
            return width - BubbleText.room
        }
        let width = layout.view == .page ? layout.assistantPanel.width : layout.card.width
        return min(TranscriptView.columnWidth, width - 32 - Reading.barWidth) - BubbleText.room
    }

    /// Where a message can be seen.
    private var messageArea: CGRect {
        let area = layout.chat(), header = layout.view == .page ? ShellLayout.chatHeader : ShellLayout.fullChatHeader
        return CGRect(x: area.minX, y: area.minY + header, width: area.width, height: area.height - header - 10)
    }

    private func chatMoved(isByHand: Bool) {
        guard !deck.isEmpty else { return }
        guard layout.view == .chat || layout.isAssistantOpen, !layout.isListOpen || layout.view != .page else {
            return deck.endAll()
        }
        deck.guide(in: messageArea, isByHand: isByHand)
    }

    /// For measuring: where the large surfaces are on screen right now.
    var framesOnScreen: [String: CGRect] {
        var frames = ["sidebar": sidebar.frameOnScreen, "page": pages.frameOnScreenOfActive, "input": input.frameOnScreen]
        if let chat { frames["chat"] = chat.seenOnScreen }
        return frames
    }

    /// For measuring: how far the transcript is scrolled.
    var transcriptOffset: CGFloat { chat?.scrollOffset ?? 0 }

    var isWindowVisible: Bool { !isAway && window?.occlusionState.contains(.visible) ?? false }

    var isSelectingTranscript: Bool {
        guard let chat, let responder = window?.firstResponder as? NSView, responder.isDescendant(of: chat) else { return false }
        if chat.isPressed { return true }
        guard let text = responder as? NSTextView else { return false }
        return text.selectedRange().length > 0
    }
}

extension View {
    /// - Parameter look: The one of the profile it belongs to.
    /// - Parameter place: What it stands on, when that can have a picture.
    func stageEnvironment(
        _ motion: MotionSettings, _ look: ProfileLook?, on place: @escaping () -> PicturePlace? = { nil },
        tint: @escaping () -> Shade? = { nil }
    ) -> some View {
        environment(motion).environment(\.hasHoverLabels, true).ruledRing().themed(look, on: place, tint: tint)
    }

    /// The colors of a profile for everything inside.
    /// - Parameter tint: The color of the page it stands on, when it has one.
    func themed(
        _ look: ProfileLook?, on place: @escaping () -> PicturePlace? = { nil }, tint: @escaping () -> Shade? = { nil }
    ) -> some View {
        modifier(Themed(look: look, place: place, tint: tint))
    }
}

private struct Themed: ViewModifier {
    let look: ProfileLook?
    let place: () -> PicturePlace?
    let tint: () -> Shade?

    func body(content: Content) -> some View {
        let place = place(), page = tint().map(PageInk.live)
        let palette = page?.palette ?? look?.palette(at: place) ?? .selancar
        content.tint(Theme.accent.color(palette)).environment(\.palette, palette).environment(\.look, look)
            .environment(\.style, look?.style ?? .standard)
            .environment(\.liveColors, page ?? look?.live(at: place) ?? .standard)
    }
}

/// A bar in the color of a page. It changes in one step.
final class TintView: SurfaceView {
    init(radius: CGFloat, corners: CACornerMask = .upper) {
        super.init(radius: radius)
        self.corners = corners
        isHidden = true
        setAccessibilityElement(false)
        setAccessibilityHidden(true)
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    var color: Shade? {
        didSet {
            guard color != oldValue else { return }
            if let color { fill = ThemeColor(.any(color)) }
            isHidden = color == nil
        }
    }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// Only for a panel that lies over the page. The panel itself cuts off what is outside of it, also a shadow.
final class PanelShadow: SurfaceView {
    /// As quiet as the shadow of the sheets, for a panel that stands beside them.
    var isLow = false { didSet { if isLow != oldValue { needsDisplay = true } } }

    override func updateLayer() {
        super.updateLayer()
        layer?.shadowColor = Theme.shadow.cg(in: self)
        layer?.shadowOpacity = !isLow ? 0.22 : effectiveAppearance.side.isDark ? 0 : 0.10
        layer?.shadowRadius = isLow ? 5 : 22
        layer?.shadowOffset = isLow ? CGSize(width: 0, height: 1) : CGSize(width: -4, height: 6)
    }
}

/// Empty toolbar space moves the window, as in any Mac app.
final class WindowDragView: NSView {
    /// Whether two clicks there are for a page and not for the window.
    var folds: (CGPoint) -> Bool = { _ in false }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2, folds(convert(event.locationInWindow, from: nil)) { return }
        (window as? BrowserWindow)?.lastEmptyClick = event.timestamp
        event.clickCount == 2 ? window?.doTitleBarAction() : window?.performDrag(with: event)
    }
}

extension NSWindow {
    /// What two clicks in a title bar do, as it is chosen in System Settings.
    func doTitleBarAction(_ choice: String? = UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick")) {
        switch choice {
        case "Minimize": performMiniaturize(nil)
        case "None": break
        default: performZoom(nil)
        }
    }
}
