import AppKit
import SelancarCore
import SwiftUI

/// The bar above one of several pages: six dots to take it by, its own back, forward and reload, its address, a menu, the
/// button that folds it and a cross. The upper ones are parts of the toolbar, the lower ones stand between two pages.
///
/// It is always there, so nothing has to appear before a hand can take the page along. It moves with the spring of its
/// page, and SwiftUI lays nothing out on the way.
final class PaneBarView: SurfaceView {
    private let shell: ShellModel
    private let pane: PaneModel
    let address: AddressBarView
    let grip: PaneGripView
    let navigation: HostView<AnyView>
    let end: HostView<AnyView>
    /// Only with Increase Contrast: below the bar of the active page.
    let line = SurfaceView(fill: Theme.accent, radius: 1)
    /// The upper end of the sheet that it is together with its page, in the color of the page. It lies in the toolbar, below
    /// the buttons of the window.
    let head = PaneHead()
    /// The one edge around both.
    private let rim = SurfaceView(border: Theme.hairline, radius: Theme.paneRadius)
    private let drag: PaneDrag
    private(set) var bar: PaneBar?

    init(shell: ShellModel, pane: PaneModel) {
        self.shell = shell
        self.pane = pane
        let tinted: () -> Shade? = { [unowned shell] in shell.tint(of: pane) }
        address = AddressBarView(shell: shell, pane: pane)
        navigation = .of(
            PaneButtons(shell: shell, pane: pane), shell.motion, shell.space.look, isCalm: true, tint: tinted)
        var showMenu: () -> Void = {}, showMenuAtGrip: () -> Void = {}
        grip = PaneGripView(shell: shell, pane: pane, tint: tinted) { showMenuAtGrip() }
        end = .of(
            PaneEnd(shell: shell, pane: pane) { showMenu() }, shell.motion, shell.space.look, isCalm: true,
            tint: tinted)
        drag = PaneDrag(shell: shell, pane: pane)
        super.init()
        showMenu = { [weak self] in self.map { $0.showMenu(below: $0.end) } }
        showMenuAtGrip = { [weak self] in self.map { $0.showMenu(below: $0.grip) } }
        isHidden = true
        for view in [address, grip, navigation, end, line, rim] { addSubview(view) }
        for view in [rim, head] {
            view.setAccessibilityElement(false)
            view.setAccessibilityHidden(true)
        }
        line.isHidden = true
        line.setAccessibilityHidden(true)
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    // MARK: Arranging

    /// - Parameter page: Below it, in the window.
    func arrange(_ bar: PaneBar, over page: CGRect, isActive: Bool, with spring: LayerSpring?) {
        let isNew = isHidden, spring = isNew ? nil : spring
        self.bar = bar
        isHidden = false
        if pane.isOnTop != bar.isOnTop { pane.isOnTop = bar.isOnTop }
        if pane.buttons != bar.buttons { pane.buttons = bar.buttons }
        if pane.hasMenu != bar.hasMenu { pane.hasMenu = bar.hasMenu }
        if pane.hasFold != bar.hasFold { pane.hasFold = bar.hasFold }
        if pane.hasClose != bar.hasClose { pane.hasClose = bar.hasClose }
        let changes = pane.isActive != isActive
        if changes { pane.isActive = isActive }
        move(to: bar.frame, with: spring)
        grip.move(to: bar.grip, with: spring)
        navigation.move(to: Self.reach(bar.navigation), with: spring)
        end.move(to: Self.reach(bar.end), with: spring)
        navigation.isHidden = bar.buttons.isEmpty
        end.isHidden = bar.end.width == 0
        address.arrange(bar.address, with: spring)
        address.isHidden = isActive && shell.isAddressOut
        line.fill(CGRect(x: 0, y: bar.isOnTop ? bar.frame.height - 3 : bar.frame.height - 2, width: bar.frame.width, height: 2))
        head.arrange(bar, with: spring)
        rim.isHidden = !bar.isJoined
        rim.move(to: bar.head.union(page).offsetBy(dx: -bar.frame.minX, dy: -bar.frame.minY), with: spring)
        showTint()
        needsDisplay = true
        if changes {
            address.look(over: isNew ? nil : MotionToken.ink)
            if !isNew { for view in [grip.face, navigation, end] { view.dissolve(over: MotionToken.ink) } }
        }
    }

    func showTint() {
        let color = shell.tint(of: pane)
        head.color = color
        address.tint = color
    }

    private static func reach(_ frame: CGRect) -> CGRect {
        frame.width > 0 ? frame.insetBy(dx: -ShellLayout.buttonReach, dy: -ShellLayout.buttonReach) : .zero
    }

    /// Its page gives way to another one, or is the only one now and has the whole toolbar.
    func leave() {
        isHidden = true
        head.isHidden = true
    }

    /// Increase Contrast was turned on or off.
    override func updateLayer() {
        super.updateLayer()
        line.isHidden = !(pane.isActive && DisplayNeeds.shared.increasesContrast)
        // On some colors nothing is strong enough then.
        showTint()
    }

    // MARK: Using it

    /// The empty space of the toolbar moves the window, and between two pages it moves the lower one. A right click finds
    /// the menu on both.
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard !isHidden else { return nil }
        if let hit = super.hitTest(point) { return hit }
        let isInside = bounds.contains(convert(point, from: superview))
        return isInside && (bar?.isOnTop == false || NSApp.currentEvent?.asksForMenu == true) ? self : nil
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { takesPretendMouse }
    override var mouseDownCanMoveWindow: Bool { false }
    /// Beside the address and the buttons. A second click there folds the page.
    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2, let tab = pane.tab { return shell.foldPage(tab, from: .pointer) }
        drag.began(event)
    }
    override func mouseDragged(with event: NSEvent) { drag.moved(event) }
    override func mouseUp(with event: NSEvent) { _ = drag.ended(event) }

    override func accessibilityLabel() -> String? { pane.tab.flatMap { shell.name(ofPage: $0) } }
    override func accessibilityValue() -> Any? { pane.isActive ? say("Active page") : nil }

    // MARK: Its menu

    override func menu(for event: NSEvent) -> NSMenu? { makeMenu() }

    private func showMenu(below button: NSView) {
        makeMenu().popUp(positioning: nil, at: CGPoint(x: button.frame.minX, y: button.frame.maxY + 2), in: self)
    }

    /// What does not fit into the bar stands first.
    func makeMenu() -> NSMenu {
        let menu = NSMenu()
        guard let tab = pane.tab else { return menu }
        shell.activate(tab)
        func add(_ commands: [BrowserCommand]) {
            for command in commands where shell.isAvailable(command) {
                menu.add(command.title) { [shell] in shell.perform(command, from: .pointer) }
            }
            if menu.items.last?.isSeparatorItem == false { menu.addItem(.separator()) }
        }
        add(shell.pageButtons.filter { !pane.buttons.contains($0) }.map(\.command))
        add([.foldPage, .unfoldPages])
        add([.movePageLeft, .movePageRight, .movePageUp, .movePageDown, .equalPages])
        menu.add(say("Take Out of Split View")) { [shell] in shell.takeOut(tab, from: .pointer) }
        menu.add(BrowserCommand.separatePages.title) { [shell] in shell.perform(.separatePages, from: .pointer) }
        menu.addItem(.separator())
        menu.add(say("Close Page")) { [shell] in shell.closeTabs([tab], from: .pointer) }
        return menu
    }
}

extension NSEvent {
    fileprivate var asksForMenu: Bool {
        type == .rightMouseDown || type == .leftMouseDown && modifierFlags.contains(.control)
    }
}

extension ShellModel {
    /// The color of the bar above one of several pages.
    func tint(of pane: PaneModel) -> Shade? { barColor(pane.tint) }

    /// As its address bar says it.
    func name(ofPage tab: TabID) -> String? { store.models[tab]?.page.map { AddressSite.name(of: $0, in: self) } }
}

/// A press that moves takes the page along, wherever in its bar it began. One that does not is a click.
final class PaneDrag {
    private let shell: ShellModel
    private let pane: PaneModel
    private var start: CGPoint?
    /// The page that is moved. The place may show another one before the hand lets go.
    private var tab: TabID?
    private var isMoving = false
    private static let slack: CGFloat = 4

    init(shell: ShellModel, pane: PaneModel) {
        self.shell = shell
        self.pane = pane
    }

    func began(_ event: NSEvent) { (start, tab, isMoving) = (event.locationInWindow, pane.tab, false) }

    func moved(_ event: NSEvent) {
        guard let start, let tab, let stage = shell.stage else { return }
        let point = event.locationInWindow
        if !isMoving {
            guard hypot(point.x - start.x, point.y - start.y) > Self.slack else { return }
            isMoving = true
        }
        _ = stage.hold(.pane(tab), lead: tab, at: point)
    }

    /// - Returns: Whether the page was moved, so that this is no click.
    func ended(_ event: NSEvent) -> Bool {
        defer { (start, isMoving) = (nil, false) }
        if isMoving { shell.stage?.letGo(drops: true) }
        return isMoving
    }
}

/// Back, forward and reload of one page. A narrow bar has fewer, and the others are in its menu.
private struct PaneButtons: View {
    let shell: ShellModel
    let pane: PaneModel

    var body: some View {
        let _ = WorkCount.built("PaneButtons")
        let page = shell.barPage(pane.tab), isLoading = page?.isLoading ?? false
        HStack(spacing: 0) {
            ForEach(pane.buttons) { button in
                switch button {
                case .reload:
                    IconButton(
                        symbol: isLoading ? "xmark" : "arrow.clockwise", label: isLoading ? say("Stop") : button.title,
                        keys: isLoading ? nil : keys(button)
                    ) { if let page, isLoading { page.engine.stopLoading() } else { press(button) } }
                    .disabled(page == nil)
                default:
                    IconButton(symbol: button.command.symbol, label: button.title, keys: keys(button)) { press(button) }
                        .disabled(!(button == .back ? page?.canGoBack == true : page?.canGoForward == true))
                }
            }
        }
        .modifier(PaneInk(pane: pane))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    /// A shortcut is for the active page only.
    private func keys(_ button: ToolbarButton) -> String? { pane.isActive ? shell.keys(button.command) : nil }
    private func press(_ button: ToolbarButton) { shell.act(on: pane.tab) { shell.perform(button.command, from: .pointer) } }
}

/// The menu, the button that makes a strip of this page, and the cross that closes it.
private struct PaneEnd: View {
    let shell: ShellModel
    let pane: PaneModel
    let showMenu: () -> Void

    var body: some View {
        let _ = WorkCount.built("PaneEnd")
        HStack(spacing: 0) {
            if pane.hasMenu { IconButton(symbol: "ellipsis", label: say("Move and More"), iconSize: 13, action: showMenu) }
            if pane.hasFold {
                IconButton(
                    symbol: BrowserCommand.foldPage.symbol, label: BrowserCommand.foldPage.title,
                    keys: pane.isActive ? shell.keys(.foldPage) : nil, iconSize: 12
                ) {
                    if let tab = pane.tab { shell.foldPage(tab, from: .pointer) }
                }
            }
            if pane.hasClose {
                IconButton(
                    symbol: "xmark", label: say("Close Page"), keys: pane.isActive ? shell.keys(.closeTab) : nil, iconSize: 11
                ) {
                    if let tab = pane.tab { shell.closeTabs([tab], from: .pointer) }
                }
            }
        }
        .modifier(PaneInk(pane: pane))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
    }
}

/// Quieter beside the active page.
private struct PaneInk: ViewModifier {
    let pane: PaneModel

    func body(content: Content) -> some View {
        content.opacity(pane.isActive ? 1 : Theme.presence(0.7))
    }
}

/// What the bar of one of several pages stands on: the upper end of the sheet that goes on in the page. Without a color of the
/// page it looks like the toolbar.
final class PaneHead: SurfaceView {
    private let tint = TintView(radius: 0)

    init() {
        super.init(fill: Theme.surface, radius: Theme.paneRadius, clips: true, ground: .pageLayer)
        corners = .upper
        addSubview(tint)
        isHidden = true
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    var color: Shade? {
        get { tint.color }
        set { tint.color = newValue }
    }

    /// Where it is, for the picture of an old sheet.
    var place: (CGRect, Shade?)? { isHidden ? nil : (frame, color) }

    func arrange(_ bar: PaneBar, with spring: LayerSpring?) {
        isHidden = false
        corners = bar.isJoined ? .upper : .all
        move(to: bar.head, with: spring)
        keepGround(with: spring)
        tint.fill(CGRect(origin: .zero, size: bar.head.size))
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
