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
    private(set) var strips: [FoldedPageView] = []
    private let landing = SurfaceView(fill: Theme.accent.opacity(0.16), radius: Theme.paneRadius)
    /// The pages as they are shown now, also while something is held over them.
    private(set) var split: SplitLayout?
    private(set) var area: CGRect = .zero
    private var isPreviewed = false

    /// Where a page is in the window, and its own color.
    struct Place {
        var tab: TabID
        var frame: CGRect
        var ground: NSColor?
        /// Of its bar, with the color it has there.
        var head: (frame: CGRect, color: Shade?)?
    }
    var places: [Place] { hosts.compactMap(\.placeInView) }
    /// How a page looked until it got a new size, see `keepsOld`.
    var oldPicture: (CGImage, TabID) -> Void = { _, _ in }
    /// The sidebar or the panel slides over a part of the pages that goes away.
    var keepsOld = false
    /// The sidebar at the left slides away from them.
    var isUncovered = false
    /// Something in view is not drawn at its size yet.
    var isFitting: Bool { hosts.contains { !$0.isHidden && $0.isFitting } }

    /// The upper ends of pages side by side. They are parts of the toolbar, so its buttons stand on them.
    let heads = StillView([])

    init(shell: ShellModel) {
        self.shell = shell
        hosts = [PageHostView(shell: shell)]
        super.init(frame: .zero)
        landing.alphaValue = 0
        addSubview(landing)
        addSubview(hosts[0])
        addSubview(hosts[0].bar)
        heads.addSubview(hosts[0].bar.head)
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
                heads.addSubview(host.bar.head)
                return host
            }()
        for other in hosts where other !== host && other !== old { other.leave() }
        if let old { addSubview(host, positioned: .above, relativeTo: old) }
        host.claim(id)
        host.isHeld = false
        host.arrange(
            tab: id, page: shell.tab?.page, frame: area, rest: layout.pageRest, isHidden: false, .none)
        host.bar.leave()
        host.stopMoving()
        host.grow(from: start, radius: LivePicture.radius, with: spring)
        below = old
        arrangeStrips([:], .none)
        arrangeDividers(nil, .none)
        // It begins over the panel.
        layer?.zPosition = 1
    }

    // MARK: Arranging

    /// - Parameter preview: What is held. The layout is already the one after letting go.
    func arrange(_ layout: ShellLayout, preview: SplitPreview? = nil, _ movement: PageHostView.Movement) {
        let store = shell.store
        // One may still grow out of its picture.
        let isFit = if case .fit = movement { true } else { false }
        if !isFit { layer?.zPosition = 0 }
        area = layout.page
        let wasHeld = isPreviewed
        isPreviewed = preview != nil
        split = layout.view == .page ? layout.split : nil

        guard let split else {
            // One page, a chat with a page beside it, or nothing.
            let id = store.activeID
            let host = host(for: id)
            // In a full chat its live picture has it.
            let isPictured =
                layout.view == .chat && id != nil && shell.pictured == id || id.map(shell.pagesTogether.contains) == true
            host.arrange(
                tab: id, page: isPictured ? nil : shell.tab?.page, frame: area, rest: layout.pageRest,
                offset: layout.view == .chat ? -layout.pageRest.width : 0, isHidden: layout.view == .start,
                keepsOld: keepsOld, isUncovered: isUncovered, movement)
            host.setPlace(
                layout.hasCards && layout.view == .page ? .card : .sheet, with: movement.spring)
            // The toolbar has its address now, in the same place.
            host.bar.leave()
            host.isHeld = false
            arrangeStrips([:], movement)
            for other in hosts where other !== host && (other !== below || !isFit) { other.leave() }
            return arrangeDividers(nil, movement)
        }

        let frames = split.frames(in: area), bars = layout.paneBars
        let shown = split.open.filter { store.models[$0] != nil && preview?.held.contains($0) != true }
        // Pages that are here already keep their place in the window, the others take what is free.
        // A held page only turns invisible: its bar still has the mouse, and a hidden view would lose it.
        let held = hosts.filter { host in !host.isHidden && host.pane.tab.map { preview?.held.contains($0) == true } == true }
        let used = shown.map { host(for: $0, keeping: shown + held.compactMap(\.pane.tab)) }
        for host in held { host.isHeld = true }
        for host in hosts where !(used + held).contains(where: { $0 === host }) { host.leave() }
        for (id, host) in zip(shown, used) {
            guard let frame = frames[id] else { continue }
            let wasHere = host.pane.tab == id && !host.isHidden && !host.isHeld
            host.isHeld = false
            for view in [host.bar, host.bar.head] { view.alphaValue = 1 }
            host.arrange(
                tab: id, page: shell.pagesTogether.contains(id) ? nil : store.models[id]?.page, frame: frame, rest: frame.size,
                isHidden: false, keepsOld: keepsOld, isFit && !wasHere ? .none : movement)
            host.setPlace(bars[id]?.isJoined == true ? .joined : .card, with: movement.spring)
            if let bar = bars[id] {
                host.bar.arrange(bar, over: frame, isActive: id == store.activeID, with: movement.spring)
            }
            guard !wasHere, self.isShown else { continue }
            if wasHeld {
                // It was let go over the empty place that was made for it.
                host.fadeIn(over: MotionToken.fade)
            } else if let first = subviews.first(where: { $0 is PageHostView && $0 !== host }) {
                // The page that makes room uncovers it. Fading in, it would show the ground between two pages.
                addSubview(host, positioned: .below, relativeTo: first)
            }
        }
        let strips = layout.paneStrips.filter { store.models[$0.key] != nil && preview?.held.contains($0.key) != true }
        arrangeStrips(strips, movement)
        arrangeDividers(preview == nil ? split : nil, movement)
    }

    /// Between pages and the full chat they stand still. Only the bars that are parts of the toolbar change with it.
    func crossToolbar(leaves: Bool, below edge: CGFloat, over duration: Double) {
        for host in hosts where !host.bar.isHidden && host.bar.frame.minY < edge {
            for view in [host.bar, host.bar.head] {
                if !leaves { view.alphaValue = 0 }
                view.fade(to: leaves ? 0 : 1, over: duration, .middle)
            }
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
        // Above all pages, and never cut off by one that moves.
        addSubview(host.bar)
        heads.addSubview(host.bar.head)
        return host
    }

    func rest() {
        layer?.zPosition = 0
        if let below, below.pane.tab != shell.store.activeID { below.leave() }
        below = nil
        for host in hosts where !host.isHidden { host.rest() }
        // Out of sight, unless AI is working on it.
        if shell.view == .chat, shell.chat?.isRunning != true { for host in hosts { host.isHidden = true } }
    }

    // MARK: Folded pages

    /// One that is held keeps the mouse, so it only turns invisible.
    private func arrangeStrips(_ places: [TabID: CGRect], _ movement: PageHostView.Movement) {
        for view in strips where view.tab.map({ places[$0] == nil }) ?? true {
            if isPreviewed, let tab = view.tab, shell.store.tabs.split(of: tab)?.isFolded(tab) == true {
                view.alphaValue = 0
            } else {
                view.alphaValue = 1
                view.leave()
            }
        }
        for (tab, frame) in places {
            let view =
                strips.first { $0.tab == tab } ?? strips.first { $0.isHidden }
                ?? {
                    let view = FoldedPageView(shell: shell)
                    strips.append(view)
                    addSubview(view)
                    return view
                }()
            view.alphaValue = 1
            view.arrange(tab, frame: frame, with: movement.spring)
        }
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

    /// Also of the bar above it. Not of a folded one: pressing the button there is no yes yet, it may be dragged.
    func tab(at point: CGPoint) -> TabID? {
        hosts.first {
            !$0.isHidden && !$0.isHeld && ($0.frame.contains(point) || !$0.bar.isHidden && $0.bar.frame.contains(point))
        }?.pane.tab
    }

    /// The address of the active page, while there are several.
    var activeAddress: AddressBarView? { split == nil ? nil : hosts.first { $0.pane.tab == shell.store.activeID }?.bar.address }

    /// The color of the one page in view, at its upper edge.
    var tint: Shade? { tint(of: shell.store.activeID) }
    func tint(of tab: TabID?) -> Shade? { hosts.first { !$0.isHidden && $0.pane.tab == tab }?.pane.tint }

    var siteButtons: [SiteButton] { hosts.map(\.bar.address.button) }

    /// The open bar took the place of the address, or gave it back.
    func handOverAddress() {
        for host in hosts { host.bar.address.isHidden = host.pane.isActive && shell.isAddressOut }
        activeAddress?.layoutSubtreeIfNeeded()
    }

    func lookForPointer() { for host in hosts where !host.bar.isHidden { host.bar.address.lookForPointer() } }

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
