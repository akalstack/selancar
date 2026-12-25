import AppKit
import SelancarCore
import SwiftUI

/// The address bar while nobody types in it. The stage moves it with the sidebar and the AI panel, so nothing in it
/// is laid out on the way. The moment it is used, `CommandBarView` takes over in the same place with the same look.
/// `AddressHead` lies on both of them, so what is written there is the same all the way.
final class AddressBarView: SurfaceView {
    static let radius = Theme.buttonRadius
    static let height = ShellLayout.addressHeight
    private let shell: ShellModel
    /// One of several pages side by side. Nil for the only address of the window, whose words are in `AddressHead`.
    private let pane: PaneModel?
    let button: SiteButton
    private let site: HostView<AnyView>?
    private let reader: HostView<AnyView>
    private let drag: PaneDrag?
    /// Wider than any bar.
    private static let siteWidth: CGFloat = 700
    private var isHovering = false {
        didSet {
            guard isHovering != oldValue else { return }
            if isField { shell.bar.isPointedAt = isHovering }
            look(over: MotionToken.fade)
        }
    }
    private var isPressed = false
    private var watch: PointerWatch?
    private var tab: TabID? { pane?.tab }
    /// Beside the active page the others have only quiet words.
    private var isField: Bool { pane?.isActive ?? true }

    init(shell: ShellModel, pane: PaneModel? = nil) {
        self.shell = shell
        self.pane = pane
        button = SiteButton(shell: shell, pane: pane)
        drag = pane.map { PaneDrag(shell: shell, pane: $0) }
        site = pane.map {
            .of(
                AddressSite(shell: shell, pane: $0).accessibilityHidden(true).keepingPeopleSafe(), shell.motion,
                shell.space.look, isCalm: true)
        }
        reader = .of(ReaderButtons(shell: shell, pane: pane).keepingPeopleSafe(), shell.motion, shell.space.look, isCalm: true)
        super.init(
            fill: pane == nil ? Theme.bar : .clear, border: pane == nil ? Theme.hairline : nil, radius: Self.radius, clips: true)
        showsBorder = .withContrast
        if let site {
            site.setAccessibilityHidden(true)
            addSubview(site)
        }
        addSubview(button)
        addSubview(reader)
        // Hidden, it does not know that the pointer left. The bar in its place looks as it did.
        watch = PointerWatch(self) { [unowned self] in if $0 || !isHidden { isHovering = $0 } }
        setAccessibilityElement(true)
        setAccessibilityEnabled(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(say("Address and commands"))
        followName()
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    /// The icon goes where the name of the site puts it.
    private func followName() {
        withObservationTracking {
            _ = (shell.addressStart(in: bounds.width, of: tab), ReaderButtons.width(shell, tab))
        } onChange: { [weak self] in
            Task { @MainActor in self?.nameChanged() }
        }
    }

    /// The icon, the words and the buttons at the end, for a bar this wide.
    private func place(in width: CGFloat, with spring: LayerSpring?) {
        button.move(to: shell.siteButton(in: width, of: tab), with: spring)
        let end = shell.addressEnd(in: width, of: tab), wide = ReaderButtons.width(shell, tab)
        reader.isHidden = end == 0
        reader.move(to: CGRect(x: width - wide - 2, y: 0, width: wide, height: Self.height), with: pane == nil ? nil : spring)
        guard let pane, let site else { return }
        // While a line between two pages is dragged, only what looks different is built again: the marks before the name,
        // when there are any, and a name that is cut, in small steps.
        let step: CGFloat = width > 340 ? 400 : width > 260 ? 300 : 200
        if pane.width != step, shell.showsNotSecure(tab) || shell.showsPlaybackMark(tab) { pane.width = step }
        let content = shell.addressContent(in: width, of: tab), room = max(0, width - end)
        let limit = content > room ? (room / 8).rounded(.down) * 8 : .infinity
        if pane.limit != limit { pane.limit = limit }
        // The words are in the middle of it.
        let middle = shell.addressStart(in: width, of: tab) + min(content, room) / 2
        site.move(to: CGRect(x: middle - Self.siteWidth / 2, y: 0, width: Self.siteWidth, height: Self.height), with: spring)
    }

    private func nameChanged() {
        place(in: bounds.width, with: nil)
        followName()
    }

    func arrange(_ layout: ShellLayout, with spring: LayerSpring?) {
        arrange(layout.addressBar, with: spring)
        fade(to: layout.view == .start ? 0 : 1, over: spring == nil ? nil : MotionToken.fade)
        button.isHidden = layout.view == .start
    }

    func arrange(_ target: CGRect, with spring: LayerSpring?) {
        move(to: target, with: spring)
        place(in: target.width, with: spring)
    }

    // MARK: Using it

    /// Everything opens the address, only the icon of the site has a use of its own.
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let found = super.hitTest(point), alphaValue > 0 else { return nil }
        let place = convert(point, from: superview)
        if !reader.isHidden, reader.frame.contains(place) { return found }
        return shell.site(of: tab) != nil && button.frame.contains(place) ? button : self
    }
    override func menu(for event: NSEvent) -> NSMenu? { superview?.menu(for: event) }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { takesPretendMouse }
    override var mouseDownCanMoveWindow: Bool { false }

    func lookForPointer() {
        guard let window, !shell.bar.isOpen, !isHidden else { return }
        let place = window.mouseLocationOutsideOfEventStream
        let isInside = bounds.contains(convert(place, from: nil)) && isOnTop(at: place)
        isHovering = isInside && window.isVisible && NSApp.isActive
    }
    override func mouseDown(with event: NSEvent) {
        isPressed = true
        drag?.began(event)
    }
    /// The address of a page beside others is what a hand takes it by, at once.
    override func mouseDragged(with event: NSEvent) { drag?.moved(event) }
    override func mouseUp(with event: NSEvent) {
        defer { isPressed = false }
        if drag?.ended(event) == true { return }
        if isPressed, bounds.contains(convert(event.locationInWindow, from: nil)) { open() }
    }

    private func open() {
        shell.act(on: tab) {
            shell.bar.isPointedAt = isHovering
            shell.openBar(.address, from: .pointer)
        }
    }

    override func accessibilityPerformPress() -> Bool { open(); return true }
    override func accessibilityValue() -> Any? {
        shell.view == .page ? shell.barPage(tab)?.url?.absoluteString ?? "" : shell.addressChat ?? ""
    }
    override func isAccessibilityElement() -> Bool { alphaValue > 0 }

    /// On a picture the name of the site keeps solid ground.
    override func updateLayer() {
        super.updateLayer()
        guard pane?.isOnTop != false, let place = shell.barPlace, shell.space.look.isPictured(place) else { return }
        let side = effectiveAppearance.side, palette = shell.space.look.palette, ground = palette[.chrome][side]
        layer?.backgroundColor =
            (isHovering || isField ? palette[isHovering ? .barHover : .bar][side].over(ground) : ground).cgColor
    }

    /// The pointer came or left, or another page is the active one.
    func look(over duration: Double?) {
        fill = isField || isHovering ? Theme.bar(isPointedAt: isHovering, onSheet: shell.barPlace == nil) : .clear
        border = isField ? Theme.hairline : nil
        guard let duration, let layer else { return }
        if pane != nil, duration == MotionToken.ink { for view in [site, reader] { view?.dissolve(over: duration) } }
        let change = CABasicAnimation(keyPath: "backgroundColor")
        change.fillMode = .backwards
        change.fromValue = layer.presentation()?.backgroundColor ?? layer.backgroundColor
        change.duration = duration
        layer.add(change, forKey: "hover")
    }
}

/// The icon of the site and its name, on the address bar at rest and on the open one. At rest they stand in the middle.
/// When the address opens, both glide to the left with the text of the field, which begins with the same letters.
final class AddressHead: NSView {
    private let shell: ShellModel
    private let content: HostView<AnyView>
    /// The text field that glides along.
    private weak var field: NSView?
    private var isOpen = false
    private static let key = "glide"

    init(shell: ShellModel) {
        self.shell = shell
        content = .of(
            AddressSite(shell: shell).accessibilityHidden(true).keepingPeopleSafe(), shell.motion, shell.space.look, isCalm: true)
        super.init(frame: .zero)
        wantsLayer = true
        addSubview(content)
        content.setAccessibilityHidden(true)
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    override var isFlipped: Bool { true }
    /// Clicks are for the bar below it.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func arrange(_ layout: ShellLayout, with spring: LayerSpring?) {
        let target = place(in: layout)
        // The bar grows from its middle, and what stands there stays there.
        let shift = isOpen ? 0 : shell.addressStart(in: frame.width) - shell.addressStart(in: target.width)
        content.fill(CGRect(origin: .zero, size: target.size))
        move(to: target, with: spring, shift: CGPoint(x: shift, y: 0))
        fade(to: layout.view == .start ? 0 : 1, over: spring == nil ? nil : MotionToken.fade)
    }

    /// A very small bar opens a little wider.
    private func place(in layout: ShellLayout) -> CGRect {
        isOpen ? layout.openAddressBar(height: AddressBarView.height) : layout.addressBar
    }

    /// The bar opened or closed.
    /// - Parameter bar: Where the text field is.
    func handOver(in layout: ShellLayout, bar: NSView) {
        let model = shell.bar, opens = model.isOpen && model.mode == .address
        // The list of commands grows over it.
        layer?.zPosition = !model.isAtRest && model.mode == .address ? 1 : 0
        content.needsLayout = true
        content.layoutSubtreeIfNeeded()
        guard opens != isOpen else { return }
        isOpen = opens
        let middle = shell.addressStart(in: layout.addressBar.width)
        let old = frame.minX
        frame = place(in: layout)
        content.fill(bounds)
        content.layoutSubtreeIfNeeded()
        let way = (opens ? middle : -middle) + old - frame.minX
        // From where it is, also when it turns around halfway.
        let now = isGliding ? self.way.head : 0
        settle()
        guard way + now != 0, model.mode == .address, layout.view != .start, shell.motion.effects != .reduced else { return }
        field = opens ? bar.first(NSTextField.self) : nil
        let glide = CABasicAnimation(keyPath: "transform.translation.x")
        glide.fillMode = .backwards
        glide.fromValue = way + now
        glide.toValue = 0
        glide.duration = MotionToken.glide
        glide.timingFunction = CAMediaTimingFunction(name: .easeOut)
        for view in [content, field] { view?.layer?.add(glide, forKey: Self.key) }
    }

    /// Typing does not wait for it.
    func settle() { for view in [content, field] { view?.layer?.removeAnimation(forKey: Self.key) } }

    var isGliding: Bool { content.layer?.animation(forKey: Self.key) != nil }

    /// How far what is written there is from its place now, for the tests.
    var way: (head: CGFloat, field: CGFloat) {
        func now(_ view: NSView?) -> CGFloat {
            view?.layer?.presentation()?.value(forKeyPath: "transform.translation.x") as? CGFloat ?? 0
        }
        return (now(content), now(field))
    }
}

extension NSView {
    fileprivate func first<Kind: NSView>(_ kind: Kind.Type) -> Kind? {
        for view in subviews { if let found = view as? Kind ?? view.first(kind) { return found } }
        return nil
    }
}

/// What an address bar says about its page. Without a tab it is the page in view, or the active one of several.
extension ShellModel {
    func barPage(_ tab: TabID?) -> PageModel? {
        guard view == .page else { return nil }
        guard let tab else { return store.activePage }
        return store.models[tab]?.page
    }
    fileprivate func addressTitle(_ tab: TabID?) -> String {
        barPage(tab).map { AddressSite.name(of: $0, in: self) } ?? addressChat ?? AddressSite.placeholder
    }
    /// Another address is typed there. What stands before the name belongs to the old one.
    private func isReplaced(_ tab: TabID?) -> Bool {
        bar.isOpen && bar.mode == .address && bar.isReplaced && (tab == nil || tab == store.activeID)
    }
    /// The open bar stands where the address is.
    var isAddressOut: Bool { !bar.isAtRest && bar.mode == .address }

    /// A tab that is a chat has no address. Its name stands there, and a click still opens the address.
    fileprivate var addressChat: String? { view == .chat ? shownChat?.title : nil }

    /// "Not secure" stands before the name and belongs to it. It leaves when another address is typed.
    var showsNotSecure: Bool { showsNotSecure(nil) }
    func showsNotSecure(_ tab: TabID?) -> Bool {
        guard let page = barPage(tab), page.url?.isInsecure == true, page.failure == nil else { return false }
        return !isReplaced(tab)
    }

    /// How far from the left edge the text of the address begins, once it is open.
    func addressTextStart(in width: CGFloat, of tab: TabID? = nil) -> CGFloat {
        38 + (showsNotSecure(tab) ? NotSecure.width(in: width) + 8 : 0) + playbackMark(in: width, of: tab) + useMark(tab)
    }

    /// Leaves like "Not secure" when another address is typed. A page with one of them never has the other.
    var showsPlaybackMark: Bool { showsPlaybackMark(nil) }
    func showsPlaybackMark(_ tab: TabID?) -> Bool { isPlaybackProtected(tab) && !isReplaced(tab) }
    private func playbackMark(in width: CGFloat, of tab: TabID?) -> CGFloat {
        showsPlaybackMark(tab) ? PlaybackMark.width(in: width) + 8 : 0
    }

    /// The page in view sees or hears the person.
    func shownUse(_ tab: TabID?) -> PageUse? { isReplaced(tab) ? nil : barPage(tab)?.use }
    private func useMark(_ tab: TabID?) -> CGFloat { shownUse(tab) == nil ? 0 : UseMark.width + 8 }

    /// Icon, marks and name, with the space around them.
    func addressContent(in width: CGFloat, of tab: TabID? = nil) -> CGFloat {
        addressTextStart(in: width, of: tab) + 10 + AddressSite.width(of: addressTitle(tab))
    }

    /// What the buttons at the end take. A very small bar has only room for the name.
    func addressEnd(in width: CGFloat, of tab: TabID? = nil) -> CGFloat {
        let end = ReaderButtons.width(self, tab)
        guard end > 0 else { return 0 }
        let name = min(AddressSite.width(of: addressTitle(tab)), 48)
        return width - end - 2 >= addressTextStart(in: width, of: tab) + name + 4 ? end + 2 : 0
    }

    /// How far icon and name stand from the left edge while nobody uses the bar, so that they are in its middle. They make
    /// room for the buttons at the end.
    func addressStart(in width: CGFloat, of tab: TabID? = nil) -> CGFloat {
        let free = width - addressContent(in: width, of: tab)
        return max(0, min(free.rounded(.down) / 2, free - addressEnd(in: width, of: tab)))
    }

    /// In the coordinates of the bar. The marks for protected playback and for a camera in use are a part of it.
    func siteButton(in width: CGFloat, of tab: TabID? = nil) -> CGRect {
        var button = ShellLayout.siteButton.offsetBy(dx: addressStart(in: width, of: tab), dy: 0)
        button.size.width += playbackMark(in: width, of: tab) + useMark(tab)
        return button
    }

    /// What is pressed in the bar of a page is about that one. The keyboard and VoiceOver press without a click before.
    func act(on tab: TabID?, _ body: () -> Void) {
        if let tab, tab != store.activeID { activate(tab) }
        body()
    }
}

/// In the address bar, while the page sees or hears the person. A click on it opens the panel of the site, where the
/// camera, microphone and speaker can be changed.
private struct UseMark: View {
    static let width: CGFloat = 16
    let use: PageUse

    var body: some View {
        Sign(use.symbol).font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.warning).frame(width: Self.width)
    }
}

/// The icon of the site and its name.
struct AddressSite: View {
    static let placeholder = say("Search or enter address")
    let shell: ShellModel
    /// One of several pages side by side. Nil for the page in view.
    var pane: PaneModel?

    var body: some View {
        let _ = WorkCount.built("AddressSite")
        let tab = pane?.tab, page = shell.barPage(tab)
        if let pane {
            // As wide as the largest bar, whatever the size of this one, so nothing is laid out while a line is dragged.
            words(tab, page, bar: pane.width, isEmpty: page == nil, isQuiet: !pane.isActive)
                .padding(.horizontal, 10)
                .frame(width: min(shell.addressContent(in: pane.width, of: tab), pane.limit), alignment: .leading)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            alone(page)
        }
    }

    @ViewBuilder private func alone(_ page: PageModel?) -> some View {
        let isOpen = shell.bar.isOpen && shell.bar.mode == .address
        // Open, the text field shows the address, and only the words for an empty one stand here.
        let chat = isOpen ? nil : shell.addressChat
        let isEmpty = isOpen ? !shell.bar.hasText : page == nil && chat == nil
        GeometryReader { area in
            let width = area.size.width
            words(nil, page, bar: width, isEmpty: isEmpty, isOpen: isOpen, hasChat: chat != nil)
                .padding(.horizontal, 10)
                .padding(.leading, isOpen ? 0 : shell.addressStart(in: width))
                .padding(.trailing, isOpen ? 0 : shell.addressEnd(in: width))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }

    private func words(
        _ tab: TabID?, _ page: PageModel?, bar: CGFloat, isEmpty: Bool, isOpen: Bool = false, hasChat: Bool = false,
        isQuiet: Bool = false
    ) -> some View {
        HStack(spacing: 8) {
            LoadingGlyph(
                icon: page?.favicon,
                fallback: page == nil ? hasChat ? "bubble.left" : "magnifyingglass" : page?.url?.ownSymbol ?? "globe",
                isLoading: page?.isLoading == true, progress: page?.progress ?? 0, hasFailed: page?.failure != nil
            )
            // The ring of one tab does not close over the icon of the next.
            .id(tab ?? shell.store.activeID)
            if shell.showsNotSecure(tab) { NotSecure(bar: bar) }
            if shell.showsPlaybackMark(tab) { PlaybackMark(bar: bar) }
            if let use = shell.shownUse(tab) { UseMark(use: use) }
            Text(isEmpty ? Self.placeholder : shell.addressTitle(tab))
                .words(13, .medium).foregroundStyle(isEmpty || isQuiet ? Theme.quiet : Theme.ink).lineLimit(1)
                .opacity(isOpen && !isEmpty ? 0 : 1)
        }
    }

    /// The site. The address of an extension is only a long row of letters, so its name stands there.
    static func name(of page: PageModel, in shell: ShellModel) -> String {
        if page.url?.isOwnPage == true { return page.displayTitle }
        guard let url = page.url, url.scheme == "chrome-extension" else { return page.url?.siteName ?? say("Untitled") }
        return shell.extensions.buttons.first { $0.id == url.host() }?.name ?? say("Extension")
    }

    /// Of the pages in view, asked for again and again.
    private static var measured: [String: CGFloat] = [:]
    static func width(of name: String) -> CGFloat {
        if let known = measured[name] { return known }
        let font = NSFont.systemFont(ofSize: 13, weight: .medium)
        let width = (name as NSString).size(withAttributes: [.font: font]).width.rounded(.up)
        if measured.count > 20 { measured = [:] }
        measured[name] = width
        return width
    }
}

/// Said also while nobody uses the bar.
struct NotSecure: View {
    static let help = say("This site sends everything without protection. Others on the network can read and change it.")
    /// The width of the address bar.
    let bar: CGFloat

    private static func hasRoom(in bar: CGFloat) -> Bool { bar > 260 }
    static func width(in bar: CGFloat) -> CGFloat { hasRoom(in: bar) ? 82 : 16 }

    var body: some View {
        HStack(spacing: 4) {
            Sign("lock.slash").font(.system(size: 11, weight: .semibold))
            if Self.hasRoom(in: bar) { Text(say("Not secure")).words(12, .medium).fixedSize() }
        }
        .frame(width: Self.width(in: bar), alignment: .leading)
        .foregroundStyle(Theme.warning)
        .help(Self.help)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(say("Not secure"))
    }
}
