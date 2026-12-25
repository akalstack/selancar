import AppKit
import SelancarCore
import SwiftUI

/// The main window. AppKit, so the shell controls the title bar and the order of keyboard shortcuts.
final class BrowserWindow: QuietWindow, NSWindowDelegate, HasLiveColors {
    var liveColors: LiveColors { shell.space.look.live }
    /// The profile in view. The others of this window stay below it, see `WindowCenter.Open`.
    private(set) var shell: ShellModel
    private(set) var stage: StageView
    /// From one profile to the next with two fingers on the sidebar.
    let swipe = ProfileSwipe()
    private let root = RootView()
    var isSetupOpen: Bool { root.isCovered }
    private(set) var setup: SetupModel?
    private var clickMonitor: Any?
    var handleShortcut: (NSEvent) -> Bool = { _ in false }
    var becameKey: () -> Void = {}
    /// Called once, when it is gone for good.
    var closed: () -> Void = {}

    /// - Parameter stage: One that was in another window.
    init(shell: ShellModel, stage known: StageView? = nil) {
        self.shell = shell
        stage = known ?? StageView(shell: shell)
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 1280, height: 820),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: false
        )
        // One dark look for every private window, so nobody takes it for another.
        if shell.space.isPrivate { appearance = NSAppearance(named: .darkAqua) }
        title = shell.space.isPrivate ? say("Selancar, Private") : "Selancar"
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        isReleasedWhenClosed = false
        tabbingMode = .disallowed
        contentMinSize = shell.isLinkWindow ? CGSize(width: 440, height: 320) : CGSize(width: 760, height: 480)
        delegate = self
        showTitleBarSpace()

        contentView = root
        known?.removeFromSuperview()
        stage.isAway = false
        root.show(stage)
        prepare(stage)
        clickMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel]
        ) { [weak self] event in self?.handleClick(event) ?? event }
    }

    private func prepare(_ stage: StageView) {
        stage.shell.extensions.anchor = { [weak stage] id in
            guard let stage, stage.layout.visibleExtensions > 0 else { return nil }
            let row = stage.shell.extensions.row(places: stage.layout.visibleExtensions)
            // One without a button of its own opens at the menu.
            return (stage, stage.layout.extensionButton(at: row.shown.firstIndex { $0.id == id } ?? row.shown.count))
        }
    }

    // MARK: Profiles

    /// It waits below the one in view, with the place and the size it had.
    func hold(_ other: StageView) {
        other.isAway = true
        prepare(other)
        root.hold(other)
    }

    /// All in one step: the tabs, the page and the AI panel. What was typed and where the keyboard was comes back with it.
    func show(_ next: StageView, from origin: ActionOrigin) {
        guard next !== stage else { return }
        // AppKit may draw when the keyboard leaves the old one, and that would be seen for one frame.
        CATransaction.begin()
        defer { CATransaction.commit() }
        shell.leaveView()
        stage.lastResponder = responderToKeep
        _ = makeFirstResponder(nil)
        next.shell.isFullScreen = shell.isFullScreen
        root.show(next)
        let color = shell.profileColor
        stage.isAway = true
        next.isAway = false
        (shell, stage) = (next.shell, next)
        if let last = next.lastResponder, last.window === self, !last.isHiddenOrHasHiddenAncestor, makeFirstResponder(last) {
        } else {
            shell.focusForView()
        }
        next.lastResponder = nil
        // The page and the chat are there at once. Under the hand the list of tabs changes over softly, in its place.
        for glow in [next.profileGlow, next.barGlow] {
            glow.settle(from: color, share: 1, with: origin == .pointer ? ProfileGlow.fade(over: 0.12) : nil)
        }
        // On top the open tab is one piece with the toolbar, which is there at once.
        if origin == .pointer, next.layout.tabs == .vertical { next.tabs.fadeIn(over: 0.12) }
        shell.announce(say("Profile \(shell.space.profile.displayName)"))
    }

    /// A text field has the text view of the window while it is used.
    private var responderToKeep: NSView? {
        guard let view = firstResponder as? NSView else { return nil }
        if let editor = view as? NSText, editor.isFieldEditor { return editor.delegate as? NSView }
        return view
    }

    /// An empty toolbar gives the title bar the height that centers the window buttons: in the row of the tabs on top, or in
    /// the one of the toolbar beside the sidebar.
    private func showTitleBarSpace() {
        let toolbar = NSToolbar()
        toolbar.showsBaselineSeparator = false
        self.toolbar = toolbar
        fitTitleBar()
    }

    func fitTitleBar() {
        let style: NSWindow.ToolbarStyle = shell.look.tabs == .horizontal && !shell.isLinkWindow ? .unifiedCompact : .unified
        if toolbarStyle != style { toolbarStyle = style }
    }

    func windowDidBecomeKey(_ notification: Notification) {
        becameKey()
        stage.tabs.windowChanged(isKey: true)
    }

    func windowDidResignKey(_ notification: Notification) { stage.tabs.windowChanged(isKey: false) }

    func windowWillClose(_ notification: Notification) {
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
        clickMonitor = nil
        // One turn later: AppKit still uses the window here.
        DispatchQueue.main.async { [self] in
            closed()
            closed = {}
        }
    }

    func windowWillEnterFullScreen(_ notification: Notification) {
        toolbar = nil
        shell.isFullScreen = true
    }

    // Before the window buttons are back, so nothing is ever below them.
    func windowWillExitFullScreen(_ notification: Notification) { shell.isFullScreen = false }
    func windowDidExitFullScreen(_ notification: Notification) { showTitleBarSpace() }

    func handleClick(_ event: NSEvent) -> NSEvent? {
        guard event.window === self else { return event }
        if event.type == .scrollWheel, swipe.takes(event, in: self) { return nil }
        takeFromAI(event)
        guard event.type != .scrollWheel, event.type != .rightMouseDown else { return event }
        if event.type == .otherMouseDown {
            guard event.buttonNumber == 2, let id = shell.store.hoveredID else { return event }
            shell.closeTabs([id], from: .pointer)
            return nil
        }
        if closeBarIfOutside(event) { return nil }
        closePickerIfOutside(event)
        closeSitePanelIfOutside(event)
        activatePage(event)
        // The address of a page is also what a hand takes it by, so it is there for the press.
        if shell.isDivided { shell.bar.restNow() }
        return event
    }

    /// A click on a page AI works in pauses it, and still does what it does on the page. Scrolling only ends watching.
    private func takeFromAI(_ event: NSEvent) {
        guard let chats = shell.chats, !chats.marks.isEmpty else { return }
        let point = stage.convert(event.locationInWindow, from: nil)
        guard let hit = stage.hitTest(stage.convert(point, to: stage.superview)), let id = shell.pageTab(under: hit) else {
            return
        }
        if event.type == .scrollWheel {
            if event.phase == .began || event.phase == [] { chats.stopWatching() }
        } else {
            chats.personUsed(id)
        }
    }

    /// Beside the address bar the click still reaches what is under it. Beside the command window the page is dark, and a
    /// click there only closes it.
    /// - Returns: Whether the click has done its work.
    private func closeBarIfOutside(_ event: NSEvent) -> Bool {
        guard shell.bar.isOpen else { return false }
        let point = stage.convert(event.locationInWindow, from: nil)
        let bar = CommandBarView.openFrame(in: stage.layout, shell: shell)
        guard !bar.contains(point) else { return false }
        let isCommands = shell.bar.mode == .commands
        shell.closeBar(from: .pointer)
        return isCommands && stage.layout.card.contains(point)
    }

    /// A click on a page of a split view makes it the active one, and still does what it does on the page.
    private func activatePage(_ event: NSEvent) {
        let point = stage.convert(event.locationInWindow, from: nil)
        guard !shell.isInSetup, shell.isInSplit, let hit = stage.hitTest(stage.convert(point, to: stage.superview)),
            hit.isDescendant(of: stage.pages), let id = stage.pages.tab(at: point), id != shell.store.tabs.activeID
        else { return }
        shell.activate(id)
    }

    private func closePickerIfOutside(_ event: NSEvent) {
        let picker = shell.picker
        picker.justClosed = nil
        guard let kind = picker.kind else { return }
        let point = stage.convert(event.locationInWindow, from: nil)
        guard !PickerView.frame(in: stage.layout, shell: shell).contains(point) else { return }
        picker.justClosed = kind
        shell.closePicker(returnsKeyboard: stage.input.frame.contains(point))
    }

    /// The icon closes it by itself.
    private func closeSitePanelIfOutside(_ event: NSEvent) {
        guard shell.sitePanel.isOpen else { return }
        let point = stage.convert(event.locationInWindow, from: nil)
        let bar = stage.layout.addressBar, icon = shell.siteButton(in: bar.width).offsetBy(dx: bar.minX, dy: bar.minY)
        if !icon.contains(point), !SitePanelView.frame(in: stage.layout, shell: shell).contains(point) {
            shell.closeSitePanel(returnsKeyboard: false)
        }
    }

    // MARK: Setup

    /// - Parameter step: Shows only this one.
    func showSetup(only step: SetupModel.Step? = nil) {
        guard setup == nil else { return }
        let model = SetupModel(shell: shell, only: step)
        model.finish = { [weak self] in self?.finishSetup() }
        model.comesBack = { [weak self] in
            NSApp.activate()
            self?.makeKeyAndOrderFront(nil)
        }
        setup = model
        shell.isInSetup = true
        let view = HostView.of(SetupView(model: model), shell.motion, shell.space.look)
        root.cover(with: view, motion: shell.motion)
        // From here Tab goes through what setup shows.
        _ = makeFirstResponder(view)
    }

    /// The small picture of the window grows into the real one. Typing works from the first moment.
    private func finishSetup() {
        guard let setup else { return }
        let picture = setup.step == .welcome ? nil : SetupView.picture(in: root.bounds.size)
        self.setup = nil
        shell.isInSetup = false
        Preferences.hasSeenSetup = true
        if !setup.isSingle { AICore.rememberApps() }
        root.open(from: picture, motion: shell.motion)
        shell.focusForView()
    }

    // MARK: Typing right after a shortcut

    private var earlyKeys: [NSEvent] = []

    /// SwiftUI moves the keyboard to the command bar a moment after it opens. Letters typed before that
    /// wait here, so "Cmd+T, type, Return" works at any speed.
    override func sendEvent(_ sent: NSEvent) {
        guard let event = shell.presses.note(sent, in: self, send: { [weak self] in self?.sendEvent($0) }) else { return }
        switch event.type {
        case .keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel: shell.labels.hide()
        default: break
        }
        switch event.type {
        case .keyDown where event.keyCode == 53 && shell.glance.isShown:
            let wasInside = stage.isInGlance(event)
            shell.glance.close()
            if wasInside { makeFirstResponder(stage.tabs) }
            return
        // Along the tiles the arrow keys say what follows, and Tab goes into the card.
        case .keyDown where firstResponder is TabListView: break
        // Also one that is only about to come.
        case .keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel:
            if !stage.isInGlance(event) { shell.glance.close() }
        default: break
        }
        KeyboardRing.shared.note(event)
        if [.leftMouseDown, .rightMouseDown, .otherMouseDown].contains(event.type) { stage.tabs.dropCursor() }
        guard event.type == .keyDown else { return super.sendEvent(event) }
        if let cancel = shell.cancelHold, event.characters == "\u{1B}" { return cancel() }
        if event.keyCode == 53, !shell.bar.isOpen, stage.checkPanel?.escape() == true { return }
        if event.keyCode == 53, !shell.bar.isOpen, shell.allPages != nil { return shell.closeAllPages() }
        if setup == nil, shell.pressInPeek(event) { return }
        if let setup, !event.modifierFlags.contains(.command) {
            if !setup.handle(event) { super.sendEvent(event) }
            return
        }
        if let view = firstResponder as? NSView, shell.pageTab(under: view) != nil, shell.pressInAppleList(event) { return }
        // A new tab takes typing from anywhere, also after a click beside the input.
        if shell.view == .start, !shell.bar.isOpen, !(firstResponder is NSTextView), !(firstResponder is TabListView),
            event.modifierFlags.isDisjoint(with: [.command, .control]), let key = event.characters?.unicodeScalars.first,
            !CharacterSet.controlCharacters.contains(key), key.value < 0xF700 || key.value > 0xF8FF
        {
            stage.focusInput(selectingAll: false)
        }
        let isWaiting = shell.bar.isOpen && !(firstResponder is NSTextView)
        let isLate = earlyKeys.first.map { event.timestamp - $0.timestamp > 0.5 } ?? false
        if isWaiting, !isLate, !event.modifierFlags.contains(.command) {
            earlyKeys.append(event)
        } else {
            sendEarlyKeys()
            if let chats = shell.chats, !chats.marks.isEmpty, !event.modifierFlags.contains(.command),
                let view = firstResponder as? NSView, let id = shell.pageTab(under: view)
            {
                chats.personUsed(id)
            }
            super.sendEvent(event)
        }
    }

    /// The text view behind every text field. macOS selects in grey there as soon as its own accent color is grey.
    override func fieldEditor(_ createFlag: Bool, for object: Any?) -> NSText? {
        let editor = super.fieldEditor(createFlag, for: object)
        if let view = editor as? NSTextView {
            view.selectedTextAttributes = [.backgroundColor: Theme.selection.ns(liveColors)]
            view.insertionPointColor = Theme.accent.ns(liveColors)
            if object.map({ !($0 is NSSecureTextField) }) == true { AddressCopy.teach(view) }
        }
        return editor
    }

    override func makeFirstResponder(_ responder: NSResponder?) -> Bool {
        let result = super.makeFirstResponder(responder)
        if !earlyKeys.isEmpty { Task { sendEarlyKeys() } }
        return result
    }

    private func sendEarlyKeys() {
        guard !earlyKeys.isEmpty, firstResponder is NSTextView || !shell.bar.isOpen else { return }
        let keys = earlyKeys
        earlyKeys = []
        keys.forEach { super.sendEvent($0) }
    }

    // MARK: Double click on the title bar

    /// When the pointer last pressed empty toolbar space.
    var lastEmptyClick: TimeInterval = 0
    private var lastTitleBarAction: TimeInterval = 0

    /// macOS treats two quick clicks anywhere in the title bar as a double click, also on our buttons.
    /// Clicking the AI button quickly must not zoom the window.
    private func allowsTitleBarAction(_ sender: Any?) -> Bool {
        // The menu and the window buttons always work.
        if sender is NSMenuItem || sender is NSButton { return true }
        let now = ProcessInfo.processInfo.systemUptime
        // Some macOS versions report the double click themselves, others leave it to our view.
        guard now - lastEmptyClick < 0.6, now - lastTitleBarAction > 0.3 else { return false }
        lastTitleBarAction = now
        return true
    }

    override func performZoom(_ sender: Any?) {
        if allowsTitleBarAction(sender) { super.performZoom(sender) }
    }

    override func performMiniaturize(_ sender: Any?) {
        if allowsTitleBarAction(sender) { super.performMiniaturize(sender) }
    }

    /// The bench also runs while another app is in front or the screen is locked.
    var pretendsToBeActive = false
    /// Where the bench holds its pointer. SwiftUI asks for the place of the real one again after every change.
    var pretendPointer: CGPoint?
    override var mouseLocationOutsideOfEventStream: NSPoint {
        pretendPointer ?? (HandsOff.isOn ? CGPoint(x: -1000, y: -1000) : super.mouseLocationOutsideOfEventStream)
    }
    /// For measuring while the screen is locked: nil is what macOS says.
    var pretendsToBeSeen: Bool? = HandsOff.staysBehind ? true : nil {
        didSet { NotificationCenter.default.post(name: NSWindow.didChangeOcclusionStateNotification, object: self) }
    }
    override var occlusionState: NSWindow.OcclusionState {
        pretendsToBeSeen.map { $0 ? .visible : [] } ?? super.occlusionState
    }
    override var isKeyWindow: Bool { pretendsToBeActive || super.isKeyWindow }
    override var isMainWindow: Bool { pretendsToBeActive || super.isMainWindow }

    /// Browser shortcuts come before the page, so a site cannot take them.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        // macOS asks here first for every key with Command.
        if event.modifierFlags.contains(.command) { shell.glance.close() }
        if setup == nil, shell.isForTools(event, at: firstResponder) { return super.performKeyEquivalent(with: event) }
        if setup == nil, shell.pressInPeek(event) { return true }
        if handleShortcut(event) { return true }
        // The menu bar asks about every command it has. A plain letter, which a page hands on too, is none of them.
        let isPlain = event.modifierFlags.isDisjoint(with: [.command, .control, .function])
        if !isPlain, NSApp.mainMenu?.performKeyEquivalent(with: event) == true { return true }
        if !isPlain, setup == nil, let shortcut = Shortcut(event: event), shell.pressMacro(shortcut) { return true }
        if shell.extensions.pressKeys(event) { return true }
        return super.performKeyEquivalent(with: event)
    }
}

/// The window's content, and setup in front of it while it is open.
final class RootView: NSView {
    private var stage: NSView?
    private var cover: NSView?

    override var isFlipped: Bool { true }
    var isCovered: Bool { cover != nil }

    func show(_ stage: NSView) {
        wantsLayer = true
        self.stage = stage
        // Above the other profiles and below setup.
        if let cover { addSubview(stage, positioned: .below, relativeTo: cover) } else { addSubview(stage) }
        stage.frame = bounds
    }

    func hold(_ other: NSView) {
        other.frame = bounds
        addSubview(other, positioned: .below, relativeTo: stage)
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        stage?.frame = bounds
        cover?.frame = bounds
    }

    func cover(with view: NSView, motion: MotionSettings) {
        cover?.removeFromSuperview()
        cover = view
        view.frame = bounds
        addSubview(view)
        view.fadeIn(over: MotionToken.fade)
        stage?.setAccessibilityHidden(true)
        // Nothing behind setup draws or plays.
        DispatchQueue.main.asyncAfter(deadline: .now() + MotionToken.fade) { [weak self] in
            if self?.cover === view { self?.stage?.isHidden = true }
        }
    }

    /// - Parameter picture: Where the small picture of the window is. Nil when it was not on screen.
    func open(from picture: CGRect?, motion: MotionSettings) {
        guard let stage, let layer = stage.layer, let cover else { return }
        self.cover = nil
        stage.isHidden = false
        stage.setAccessibilityHidden(false)
        cover.setAccessibilityHidden(true)
        addSubview(stage, positioned: .above, relativeTo: cover)
        // Quick, or the words of setup shine through the window that grows over them.
        stage.fadeIn(over: 0.1)

        var duration = 0.3
        if let spring = motion.layerSpring(.opening) {
            let from = picture ?? bounds.insetBy(dx: bounds.width * 0.04, dy: bounds.height * 0.04)
            let scale = from.width / max(bounds.width, 1)
            layer.masksToBounds = true
            // Core Animation plays both, so a busy start of the app cannot hold them up.
            let growth = spring.animation("transform")
            growth.fromValue = CATransform3DConcat(
                CATransform3DMakeScale(scale, scale, 1), CATransform3DMakeTranslation(from.minX, from.minY, 0))
            let corners = spring.animation("cornerRadius")
            corners.fromValue = 12 / scale
            for animation in [growth, corners] {
                animation.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
                layer.add(animation, forKey: "open." + (animation.keyPath ?? ""))
            }
            duration = spring.duration
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + duration) {
            layer.masksToBounds = false
            cover.removeFromSuperview()
        }
    }
}
