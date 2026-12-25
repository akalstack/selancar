import AppKit
import SelancarCore
import SelancarEngine
import SwiftUI

/// All pages in view: one, or two to four side by side. It only decides which page is where.
final class PagesView: NSView {
    private let shell: ShellModel
    /// Made when they are needed, and used again for other tabs.
    private var hosts: [PageHostView]
    private(set) var dividers: [DividerView] = []
    private let landing = SurfaceView(fill: Theme.accent.opacity(0.16), radius: Theme.buttonRadius)
    /// The pages as they are shown now, also while something is held over them.
    private(set) var split: SplitLayout?
    private(set) var area: CGRect = .zero
    private var isPreviewed = false

    init(shell: ShellModel) {
        self.shell = shell
        hosts = [PageHostView(shell: shell)]
        super.init(frame: .zero)
        landing.alphaValue = 0
        addSubview(landing)
        addSubview(hosts[0])
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        return hit === self || hit === landing ? nil : hit
    }

    // MARK: From the live picture

    /// The person's own page, while AI's page grows over it.
    private var below: PageHostView?

    /// The page in view comes out of its small picture. It has its size already, and the one that was here stays below it
    /// until it has arrived.
    func arrange(_ layout: ShellLayout, growing start: CGRect, with spring: LayerSpring) {
        guard let id = shell.store.activeID, shell.splitInView(in: layout.page.size) == nil else { return arrange(layout, .none) }
        // Out of a full chat there may be none.
        let old = hosts.first { !$0.isHidden && $0.pane.tab != id }
        area = layout.page
        split = nil
        let host =
            hosts.first { $0 !== old }
            ?? {
                let host = PageHostView(shell: shell)
                hosts.append(host)
                return host
            }()
        for other in hosts where other !== host && other !== old { other.leave() }
        if let old { addSubview(host, positioned: .above, relativeTo: old) }
        host.claim(id)
        host.isHeld = false
        host.arrange(
            tab: id, page: shell.tab?.page, frame: area, rest: layout.pageRest, isHidden: false, .none)
        host.setPart(ofSplit: false, isActive: false, isMoving: false)
        host.stopMoving()
        host.grow(from: start, radius: LivePicture.radius, with: spring)
        below = old
        arrangeDividers(nil, .none)
        // It begins over the panel.
        layer?.zPosition = 1
    }

    // MARK: Arranging

    /// - Parameter preview: How it would be after letting go.
    func arrange(_ layout: ShellLayout, preview: SplitPreview? = nil, _ movement: PageHostView.Movement) {
        let store = shell.store
        var layout = layout
        // Already before letting go the pages show the place they will have.
        if preview != nil { layout.hasCards = true }
        if movement.spring == nil { layer?.zPosition = 0 }
        area = layout.page
        let wasHeld = isPreviewed
        isPreviewed = preview != nil
        split = layout.view == .page ? preview?.layout ?? shell.splitInView(in: area.size) : nil

        guard let split else {
            // One page, a chat with a page beside it, or nothing.
            let id = store.activeID
            let host = host(for: id)
            // In a full chat its live picture has it.
            let isPictured =
                layout.view == .chat && id != nil && shell.pictured == id || id.map(shell.pagesTogether.contains) == true
            host.arrange(
                tab: id, page: isPictured ? nil : shell.tab?.page, frame: area, rest: layout.pageRest,
                offset: layout.view == .chat ? -layout.pageRest.width : 0, isHidden: layout.view == .start, movement)
            host.setPlace(
                layout.tabs == .horizontal ? .alone : layout.hasCards && layout.view == .page ? .card : .sheet,
                with: movement.spring)
            host.setPart(ofSplit: false, isActive: false, isMoving: movement.spring != nil)
            host.isHeld = false
            for other in hosts where other !== host && (other !== below || movement.spring == nil) { leave(other, movement) }
            return arrangeDividers(nil, movement)
        }

        let frames = split.frames(in: area)
        let place: PageHostView.Place = layout.tabs == .vertical ? .card : .alone
        let shown = split.panes.filter { store.models[$0] != nil && preview?.held.contains($0) != true }
        // Pages that are here already keep their place in the window, the others take what is free.
        // A held page only turns invisible: its handle still has the mouse, and a hidden view would lose it.
        let held = hosts.filter { host in !host.isHidden && host.pane.tab.map { preview?.held.contains($0) == true } == true }
        let used = shown.map { host(for: $0, keeping: shown + held.compactMap(\.pane.tab)) }
        for host in held { host.isHeld = true }
        for host in hosts where !(used + held).contains(where: { $0 === host }) { leave(host, movement) }
        for (id, host) in zip(shown, used) {
            guard let frame = frames[id] else { continue }
            let wasHere = host.pane.tab == id && !host.isHidden && !host.isHeld
            host.isHeld = false
            var movement = movement
            if !wasHere, case .spring = movement { movement = .none }
            host.arrange(
                tab: id, page: shell.pagesTogether.contains(id) ? nil : store.models[id]?.page, frame: frame, rest: frame.size,
                isHidden: false, movement)
            host.setPlace(place, with: movement.spring)
            host.setPart(
                ofSplit: true, isActive: id == store.activeID, isHeld: preview != nil, isMoving: movement.spring != nil)
            guard !wasHere, self.isShown else { continue }
            if wasHeld {
                // It was let go over the empty place that was made for it.
                host.fadeIn(over: MotionToken.fade)
            } else if let first = subviews.first(where: { $0 is PageHostView && $0 !== host }) {
                // The page that makes room uncovers it. Fading in, it would show the ground between two pages.
                addSubview(host, positioned: .below, relativeTo: first)
            }
        }
        arrangeDividers(preview == nil ? split : nil, movement)
    }

    /// The page beside it grows over it. Gone at once, it would leave a hole until then.
    private func leave(_ host: PageHostView, _ movement: PageHostView.Movement) {
        guard case .spring = movement, !host.isHidden, !host.isHeld, host.pane.tab != nil else { return host.leave() }
        host.isLeaving = true
        if let first = subviews.first(where: { $0 is PageHostView }), first !== host {
            addSubview(host, positioned: .below, relativeTo: first)
        }
    }

    private var isShown: Bool { window != nil }

    private func host(for id: TabID?, keeping others: [TabID] = []) -> PageHostView {
        if let id, let host = hosts.first(where: { $0.pane.tab == id }) { return host }
        if let free = hosts.first(where: { $0.pane.tab == nil || !others.contains($0.pane.tab!) }) {
            // Claimed at once, so the next page does not take it too.
            if !others.isEmpty { free.leave(); free.claim(id) }
            return free
        }
        let host = PageHostView(shell: shell)
        host.isHidden = true
        host.claim(id)
        hosts.append(host)
        addSubview(host, positioned: .above, relativeTo: hosts[hosts.count - 2])
        return host
    }

    func rest() {
        layer?.zPosition = 0
        if let below, below.pane.tab != shell.store.activeID { below.leave() }
        below = nil
        for host in hosts where host.isLeaving { host.leave() }
        for host in hosts where !host.isHidden { host.rest() }
        // Out of sight, unless AI is working on it.
        if shell.view == .chat, shell.chat?.isRunning != true { for host in hosts { host.isHidden = true } }
    }

    // MARK: Lines between pages

    private func arrangeDividers(_ split: SplitLayout?, _ movement: PageHostView.Movement) {
        let places = split?.dividers(in: area) ?? []
        while dividers.count < places.count {
            let view = DividerView(shell: shell)
            dividers.append(view)
            addSubview(view)
        }
        for (index, view) in dividers.enumerated() {
            view.isHidden = index >= places.count
            guard index < places.count else { continue }
            view.divider = places[index].divider
            view.move(to: places[index].frame, with: movement.spring)
        }
    }

    // MARK: Landing

    /// The soft field that shows where something lands.
    func showLanding(_ frame: CGRect?, with spring: LayerSpring?) {
        guard let frame else { return landing.fade(to: 0, over: MotionToken.fade) }
        let isNew = landing.alphaValue == 0
        landing.move(to: frame, with: isNew ? nil : spring)
        landing.fade(to: 1, over: MotionToken.fade)
        landing.layer?.zPosition = 0
    }

    // MARK: Finding pages

    /// For tests, rehearsals and measurements.
    func host(of tab: TabID) -> PageHostView? { hosts.first { !$0.isHidden && $0.pane.tab == tab } }

    func tab(at point: CGPoint) -> TabID? { hosts.first { !$0.isHidden && !$0.isHeld && $0.frame.contains(point) }?.pane.tab }

    func frame(of page: any PageEngine) -> CGRect? {
        hosts.first { !$0.isHidden && $0.pane.tab.flatMap { shell.store.models[$0]?.page?.engine } === page }?.frame
    }

    /// For measuring: where the page in view is on screen right now.
    var frameOnScreenOfActive: CGRect {
        (hosts.first { $0.pane.tab == shell.store.activeID } ?? hosts[0]).frameOnScreen
    }
}

/// How the pages would be after letting go of what is held.
struct SplitPreview: Equatable {
    var drop: SplitDrop
    var layout: SplitLayout
    /// What is held is not shown as a page. A soft field stands in its place.
    var held: Set<TabID>
    var landing: CGRect
}

// MARK: - Line

/// Drags the line between two pages. A double click makes them equal.
final class DividerView: NSView, ShapesPointer {
    private let shell: ShellModel
    var divider: SplitLayout.Divider = .column(0) {
        didSet { if divider.isVertical != oldValue.isVertical { window?.invalidateCursorRects(for: self) } }
    }
    let line = ResizeHandle()
    private var grip: CGFloat = 0
    private var watch: PointerWatch?

    init(shell: ShellModel) {
        self.shell = shell
        super.init(frame: .zero)
        addSubview(line)
        watch = PointerWatch(self) { [unowned self] in line.pointer(isOver: $0) }
        setAccessibilityElement(true)
        setAccessibilityEnabled(true)
        setAccessibilityRole(.splitter)
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    override var isFlipped: Bool { true }

    override func accessibilityLabel() -> String? {
        divider.isVertical ? say("Line between pages, left and right") : say("Line between pages, above and below")
    }
    override func accessibilityPerformIncrement() -> Bool { shell.nudge(divider, by: 40); return true }
    override func accessibilityPerformDecrement() -> Bool { shell.nudge(divider, by: -40); return true }

    override func layout() {
        super.layout()
        line.center(in: bounds, isVertical: divider.isVertical)
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        needsLayout = true
    }

    override var mouseDownCanMoveWindow: Bool { false }
    var pointerShape: (area: CGRect, cursor: NSCursor)? { (bounds, divider.isVertical ? .resizeLeftRight : .resizeUpDown) }
    override func resetCursorRects() { addPointerShape() }

    private func position(_ event: NSEvent) -> CGFloat {
        let point = superview?.convert(event.locationInWindow, from: nil) ?? .zero
        return divider.isVertical ? point.x : point.y
    }

    override func mouseDown(with event: NSEvent) {
        line.press()
        if event.clickCount == 2 { return shell.equalize(divider) }
        grip = position(event) - (divider.isVertical ? frame.midX : frame.midY)
    }

    override func mouseDragged(with event: NSEvent) { shell.drag(divider, to: position(event) - grip) }

    override func mouseUp(with event: NSEvent) {
        shell.finishResizing()
        line.release(isOver: bounds.contains(convert(event.locationInWindow, from: nil)))
    }
}

// MARK: - Handle

/// The small grip at the top of a page in split view: drag it to move the page, click it for a menu.
///
/// It shows when the pointer stays near, while a page is held, and for the keyboard and VoiceOver. Until then clicks there
/// are for the page. Its grip is the mark of the page, see `PageHostView`.
final class PaneHandle: NSView, ShapesPointer {
    static let size = CGSize(width: 64, height: 18)
    static let gripTop: CGFloat = 7.5
    /// Around it, where a pointer brings it out.
    static let near = CGSize(width: 180, height: 44)
    private let shell: ShellModel
    private let pane: PaneModel
    private let chip = SurfaceView(fill: Theme.input, border: Theme.hairline, radius: 5)
    private var start: CGPoint?
    /// The page that is moved. The place may show another one before the hand lets go.
    private var moved: TabID?
    private var isDragging = false

    /// Follows the pointer and takes nothing from the page.
    final class Surroundings: NSView {
        fileprivate(set) var isPointerIn = false { didSet { if isPointerIn != oldValue { changed() } } }
        fileprivate var changed: () -> Void = {}

        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            guard trackingAreas.isEmpty else { return }
            addTrackingArea(
                NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
        }
        override func mouseEntered(with event: NSEvent) { isPointerIn = true }
        override func mouseExited(with event: NSEvent) { isPointerIn = false }
    }

    let surroundings = Surroundings()
    /// Some page or tab is held, and could land beside this one.
    var isHeldAnywhere = false { didSet { if isHeldAnywhere != oldValue { update() } } }
    private var isFocused = false { didSet { update() } }
    private var hasMenu = false { didSet { update() } }
    private(set) var isShown = false
    var showsChanged: () -> Void = {}
    /// Until it comes or leaves.
    private var waiting: Task<Void, Never>?

    init(shell: ShellModel, pane: PaneModel) {
        self.shell = shell
        self.pane = pane
        super.init(frame: CGRect(origin: .zero, size: Self.size))
        wantsLayer = true
        surroundings.wantsLayer = true
        surroundings.setAccessibilityElement(false)
        surroundings.changed = { [weak self] in self?.update() }
        chip.alphaValue = 0
        let width = PaneMark.grip.width + 14
        chip.frame = CGRect(x: (Self.size.width - width) / 2, y: 3, width: width, height: 12)
        addSubview(chip)
        setAccessibilityElement(true)
        setAccessibilityEnabled(true)
        setAccessibilityRole(.popUpButton)
        KeyboardRing.shared.rule(self)
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    /// Comes at once when it is needed, for a pointer only when that one stays: on its way to the toolbar it passes here.
    /// Leaves softly a moment after the last reason for it is gone.
    private func update() {
        let isNeeded =
            isHeldAnywhere || isFocused || hasMenu || isDragging || NSWorkspace.shared.isVoiceOverEnabled
        waiting?.cancel()
        if isNeeded { return show(true) }
        let comes = surroundings.isPointerIn
        guard comes != isShown else { return }
        waiting = Task { [weak self] in
            try? await Task.sleep(for: .seconds(comes ? PointerWatch.rest : 0.35))
            if !Task.isCancelled { self?.show(comes) }
        }
    }

    private func show(_ isShown: Bool) {
        guard isShown != self.isShown else { return }
        self.isShown = isShown
        chip.fade(to: isShown ? 0.94 : 0, over: MotionToken.fade)
        window?.invalidateCursorRects(for: self)
        showsChanged()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        update()
    }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { isShown && !isHidden && frame.contains(point) ? self : nil }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { false }
    override var mouseDownCanMoveWindow: Bool { false }
    var pointerShape: (area: CGRect, cursor: NSCursor)? { isShown ? (bounds, .openHand) : nil }
    override func resetCursorRects() { addPointerShape() }

    // MARK: Keyboard

    override var acceptsFirstResponder: Bool { NSApp.isFullKeyboardAccessEnabled && !isHidden }
    override var canBecomeKeyView: Bool { acceptsFirstResponder }
    override func becomeFirstResponder() -> Bool { isFocused = true; return true }
    override func resignFirstResponder() -> Bool { isFocused = false; return true }
    override func setAccessibilityFocused(_ isFocused: Bool) { self.isFocused = isFocused }
    override var focusRingMaskBounds: NSRect { chip.frame }
    override func drawFocusRingMask() { NSBezierPath(roundedRect: chip.frame, xRadius: 5, yRadius: 5).fill() }
    override func keyDown(with event: NSEvent) {
        if event.charactersIgnoringModifiers == " " || event.keyCode == 36 { showMenu() } else { super.keyDown(with: event) }
    }

    override func accessibilityLabel() -> String? {
        say("Move page: \(pane.tab.flatMap { shell.store.tabs[$0]?.displayTitle } ?? "")")
    }
    override func accessibilityPerformPress() -> Bool { showMenu(); return true }

    override func mouseDown(with event: NSEvent) {
        start = event.locationInWindow
        moved = pane.tab
        isDragging = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start, let moved, let stage = shell.stage else { return }
        let point = event.locationInWindow
        if !isDragging {
            guard hypot(point.x - start.x, point.y - start.y) > 4 else { return }
            isDragging = true
        }
        _ = stage.hold(.pane(moved), lead: moved, at: point)
    }

    override func mouseUp(with event: NSEvent) {
        defer { start = nil }
        if isDragging { shell.stage?.letGo(drops: true) } else if start != nil { showMenu() }
        isDragging = false
        // While a button is down nobody says that the pointer left.
        surroundings.isPointerIn = surroundings.convert(surroundings.bounds, to: nil).contains(event.locationInWindow)
        update()
    }

    override func menu(for event: NSEvent) -> NSMenu? { makeMenu() }

    private func showMenu() {
        hasMenu = true
        makeMenu().popUp(positioning: nil, at: CGPoint(x: 8, y: Self.size.height + 4), in: self)
        hasMenu = false
    }

    /// For tests and rehearsals, which have no pointer.
    func pretendPointer(isNear: Bool) { surroundings.isPointerIn = isNear }

    private func makeMenu() -> NSMenu {
        let menu = NSMenu()
        guard let tab = pane.tab else { return menu }
        shell.activate(tab)
        for command in [BrowserCommand.movePageLeft, .movePageRight, .movePageUp, .movePageDown, .equalPages]
        where shell.isAvailable(command) {
            menu.add(command.title) { [shell] in shell.perform(command, from: .pointer) }
        }
        menu.addItem(.separator())
        menu.add(say("Take Out of Split View")) { [shell] in shell.takeOut(tab, from: .pointer) }
        menu.add(BrowserCommand.separatePages.title) { [shell] in shell.perform(.separatePages, from: .pointer) }
        menu.addItem(.separator())
        menu.add(say("Close Page")) { [shell] in shell.closeTabs([tab], from: .pointer) }
        return menu
    }
}

/// Menu items that run a closure.
extension NSMenu {
    private final class Runner: NSObject {
        let run: () -> Void
        init(_ run: @escaping () -> Void) { self.run = run }
        @objc func choose() { run() }
    }

    func add(_ title: String, _ run: @escaping () -> Void) {
        let runner = Runner(run)
        let item = addItem(withTitle: title, action: #selector(Runner.choose), keyEquivalent: "")
        item.target = runner
        // The item only knows its target, this keeps it.
        item.representedObject = runner
    }
}
