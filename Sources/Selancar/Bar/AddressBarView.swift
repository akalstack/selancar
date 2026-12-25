import AppKit
import SelancarCore
import SwiftUI

/// The address bar while nobody types in it. The stage moves it with the sidebar and the AI panel, so nothing in it
/// is laid out on the way. The moment it is used, `CommandBarView` takes over in the same place with the same look.
/// `AddressHead` lies on both of them, so what is written there is the same all the way.
final class AddressBarView: SurfaceView, StandsOnPicture {
    static let radius = Theme.buttonRadius
    static let height = ShellLayout.addressHeight
    private let shell: ShellModel
    /// One of several pages side by side. Nil for the only address of the window, whose words are in `AddressHead`.
    private let pane: PaneModel?
    let button: SiteButton
    private let site: HostView<AnyView>?
    private let reader: HostView<AnyView>
    private let drag: PaneDrag?
    private var isHovering = false {
        didSet {
            guard isHovering != oldValue else { return }
            if isActive { shell.bar.isPointedAt = isHovering }
            look(over: MotionToken.fade)
        }
    }
    /// The color of the page, when the bar has it.
    var tint: Shade? {
        didSet {
            guard tint != oldValue else { return }
            for view in [self, button] { view.needsDisplay = true }
        }
    }
    var placeColors: LiveColors { tint.map(PageInk.live) ?? shell.space.look.live }
    private var isPressed = false
    private var pressed = CGPoint.zero
    private var watch: PointerWatch?
    private var tab: TabID? { pane?.tab }
    /// Beside the active page the others have quieter words.
    private var isActive: Bool { pane?.isActive ?? true }

    init(shell: ShellModel, pane: PaneModel? = nil) {
        self.shell = shell
        self.pane = pane
        button = SiteButton(shell: shell, pane: pane)
        drag = pane.map { PaneDrag(shell: shell, pane: $0) }
        let tinted: () -> Shade? = { [unowned shell] in pane.map(shell.tint) ?? shell.toolbarTint }
        site = pane.map {
            .of(
                AddressSite(shell: shell, pane: $0).accessibilityHidden(true).keepingPeopleSafe(), shell.motion,
                shell.space.look, isCalm: true, tint: tinted)
        }
        reader = .of(
            ReaderButtons(shell: shell, pane: pane).keepingPeopleSafe(), shell.motion, shell.space.look, isCalm: true,
            tint: tinted)
        super.init(
            fill: .clear, border: pane == nil ? Theme.hairline : nil, radius: Self.radius, clips: true)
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

    /// The words are cut anew, and the marks are a part of the button of the site.
    private func followName() {
        withObservationTracking {
            _ = (shell.addressContent(in: bounds.width, of: tab), shell.addressEnd(in: bounds.width, of: tab))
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
        site.fill(CGRect(x: 0, y: 0, width: AddressSite.widest, height: Self.height))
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
        (isPressed, pressed) = (true, event.locationInWindow)
        drag?.began(event)
    }
    /// The address of a page beside others is what a hand takes it by, at once. The only one has most of the row, so there
    /// it moves the window.
    override func mouseDragged(with event: NSEvent) {
        if let drag { return drag.moved(event) }
        let place = event.locationInWindow
        guard isPressed, hypot(place.x - pressed.x, place.y - pressed.y) > 4 else { return }
        isPressed = false
        window?.performDrag(with: event)
    }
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
        let words = shell.addressWords(tab)
        return [words.site, shell.showsNotSecure(tab) ? say("Not secure") : nil, words.title].compactMap { $0 }
            .joined(separator: ", ")
    }
    override func isAccessibilityElement() -> Bool { alphaValue > 0 }

    /// On a picture the name of the site keeps solid ground.
    override func updateLayer() {
        super.updateLayer()
        guard pane?.isOnTop != false, let place = shell.barPlace, shell.space.look.isPictured(place) else { return }
        let side = effectiveAppearance.side, palette = shell.space.look.palette, ground = palette[.chrome][side]
        layer?.backgroundColor =
            (isHovering ? palette[.barHover][side].over(ground) : ground).cgColor
    }

    /// The pointer came or left, or another page is the active one.
    func look(over duration: Double?) {
        fill = isHovering ? Theme.barHover(onSheet: shell.barPlace == nil) : .clear
        border = isActive ? Theme.hairline : nil
        guard let duration, let layer else { return }
        if pane != nil, duration == MotionToken.ink { for view in [site, reader] { view?.dissolve(over: duration) } }
        let change = CABasicAnimation(keyPath: "backgroundColor")
        change.fillMode = .backwards
        change.fromValue = layer.presentation()?.backgroundColor ?? layer.backgroundColor
        change.duration = duration
        layer.add(change, forKey: "hover")
    }
}

/// The icon of the site, its domain and the title, on the address bar at rest and on the open one. When the address opens,
/// the text field takes the place of the words and begins with the same letters, so nothing moves.
final class AddressHead: NSView {
    private let content: HostView<AnyView>
    private let shell: ShellModel
    private var isOpen = false

    init(shell: ShellModel) {
        self.shell = shell
        content = .of(
            AddressSite(shell: shell).accessibilityHidden(true).keepingPeopleSafe(), shell.motion, shell.space.look, isCalm: true,
            // Open, a panel lies between them and the page's color.
            tint: { [unowned shell] in shell.isAddressTyped ? nil : shell.toolbarTint })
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
        content.fill(CGRect(origin: .zero, size: target.size))
        move(to: target, with: spring)
        fade(to: layout.view == .start ? 0 : 1, over: spring == nil ? nil : MotionToken.fade)
    }

    /// A very small bar opens a little wider.
    private func place(in layout: ShellLayout) -> CGRect {
        isOpen ? layout.openAddressBar(height: AddressBarView.height) : layout.addressBar
    }

    /// It belongs to the open address, which lies over the toolbar. The list of commands grows over it.
    var isOverBar: Bool { !shell.bar.isAtRest && shell.bar.mode == .address }

    /// The bar opened or closed.
    func handOver(in layout: ShellLayout) {
        let model = shell.bar
        isOpen = model.isOpen && model.mode == .address
        frame = place(in: layout)
        content.fill(bounds)
        content.needsLayout = true
        content.layoutSubtreeIfNeeded()
    }
}

/// What an address bar says about its page. Without a tab it is the page in view, or the active one of several.
extension ShellModel {
    func barPage(_ tab: TabID?) -> PageModel? {
        guard view == .page else { return nil }
        guard let tab else { return store.activePage }
        return store.models[tab]?.page
    }
    /// The domain of a page and its title. Those of Selancar itself, and chats, say in the same way what they are and which
    /// one is open.
    func addressWords(_ tab: TabID?) -> (site: String, title: String?) {
        guard let page = barPage(tab) else {
            return addressChat.map { (say("Chat"), AddressTitle.shown($0, beside: say("Chat"))) } ?? (
                AddressSite.placeholder, nil
            )
        }
        let site = AddressSite.name(of: page, in: self)
        if let own = page.engine as? OwnTab { return (site, own.section) }
        return (site, AddressTitle.shown(page.heading, beside: site))
    }
    /// The title goes first where there is little room, whole and not by letters.
    /// - Parameter room: From the edge of the bar to the buttons at its end.
    fileprivate func addressTitle(in room: CGFloat, bar: CGFloat, of tab: TabID?) -> String? {
        let words = addressWords(tab), used = addressTextStart(in: bar, of: tab) + AddressSite.width(of: words.site)
        return room - used - AddressSite.slash - 10 >= AddressSite.leastTitle ? words.title : nil
    }
    /// Another address is typed there. What stands before the name belongs to the old one.
    private func isReplaced(_ tab: TabID?) -> Bool {
        bar.isOpen && bar.mode == .address && bar.isReplaced && (tab == nil || tab == store.activeID)
    }
    fileprivate var isAddressTyped: Bool { bar.isOpen && bar.mode == .address }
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

    /// Icon, marks, domain and title, with the space around them.
    func addressContent(in width: CGFloat, of tab: TabID? = nil) -> CGFloat {
        let words = addressWords(tab), title = words.title.map { AddressSite.slash + AddressSite.width(of: $0) } ?? 0
        return addressTextStart(in: width, of: tab) + 10 + AddressSite.width(of: words.site) + title
    }

    /// What the buttons at the end take. A very small bar has only room for the name.
    func addressEnd(in width: CGFloat, of tab: TabID? = nil) -> CGFloat {
        let end = ReaderButtons.width(self, tab)
        guard end > 0 else { return 0 }
        let name = min(AddressSite.width(of: addressWords(tab).site), 48)
        return width - end - 2 >= addressTextStart(in: width, of: tab) + name + 4 ? end + 2 : 0
    }

    /// How wide the bar is while nobody uses it. A very narrow one opens wider, and shows the same marks, so nothing moves.
    var addressWidth: CGFloat { layout(in: CGSize(width: windowWidth, height: 0)).addressBar.width }

    /// In the coordinates of the bar. The marks for protected playback and for a camera in use are a part of it.
    func siteButton(in width: CGFloat, of tab: TabID? = nil) -> CGRect {
        var button = ShellLayout.siteButton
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

/// The icon of the site, its domain in the full ink, a quiet slash and the title of the page. The domain says where the
/// person is, so it is never cut for the title. A page writes its title itself: it is always quieter, and never alone.
struct AddressSite: View {
    /// With the space around it.
    static let slash: CGFloat = 17
    /// A title shorter than this says nothing.
    static let leastTitle: CGFloat = 48
    /// Wider than any bar beside another one.
    static let widest: CGFloat = 2000
    static let placeholder = say("Search or enter address")
    let shell: ShellModel
    /// One of several pages side by side. Nil for the page in view.
    var pane: PaneModel?

    var body: some View {
        let _ = WorkCount.built("AddressSite")
        let tab = pane?.tab, page = shell.barPage(tab)
        if let pane {
            // Wider than any bar, whatever the size of this one, so nothing is laid out while a line is dragged.
            words(tab, page, room: min(pane.limit, Self.widest), bar: pane.width, isEmpty: page == nil, isQuiet: !pane.isActive)
                .padding(.horizontal, 10)
                .frame(width: min(pane.limit, Self.widest), alignment: .leading)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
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
            let width = area.size.width, end = isOpen ? 0 : shell.addressEnd(in: width)
            words(
                nil, page, room: width - end, bar: isOpen ? shell.addressWidth : width, isEmpty: isEmpty, isOpen: isOpen,
                hasChat: chat != nil
            )
            .padding(.leading, 10)
            .padding(.trailing, 10 + end)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }

    private func words(
        _ tab: TabID?, _ page: PageModel?, room: CGFloat, bar: CGFloat, isEmpty: Bool, isOpen: Bool = false,
        hasChat: Bool = false,
        isQuiet: Bool = false
    ) -> some View {
        // No page can choose a color in which these cannot be seen: they bring the ground of the theme along.
        let isTinted = isOpen ? false : (pane.map(shell.tint) ?? shell.toolbarTint) != nil
        let plate = isTinted ? shell.space.look : nil
        return HStack(spacing: 8) {
            LoadingGlyph(
                icon: page?.favicon,
                fallback: page == nil ? hasChat ? "bubble.left" : "magnifyingglass" : page?.url?.ownSymbol ?? "globe",
                isLoading: page?.isLoading == true, progress: page?.progress ?? 0, hasFailed: page?.failure != nil
            )
            // The ring of one tab does not close over the icon of the next.
            .id(tab ?? shell.store.activeID)
            if shell.showsNotSecure(tab) { NotSecure(bar: bar).plated(plate) }
            if shell.showsPlaybackMark(tab) { PlaybackMark(bar: bar) }
            if let use = shell.shownUse(tab) { UseMark(use: use).plated(plate) }
            HStack(spacing: 0) {
                Text(isEmpty ? Self.placeholder : shell.addressWords(tab).site)
                    .words(13, .medium).foregroundStyle(isEmpty || isQuiet ? Theme.quiet : Theme.ink).lineLimit(1)
                    // The end of a domain says whose it is.
                    .truncationMode(page?.url?.host() == nil ? .tail : .head)
                    .layoutPriority(1)
                if !isEmpty, let title = shell.addressTitle(in: room, bar: bar, of: tab) {
                    Group {
                        Text(verbatim: "/").words(13).frame(width: Self.slash).opacity(Theme.presence(0.6))
                        Text(title).words(13).lineLimit(1).fixedSize(horizontal: true, vertical: false)
                            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                            .mask { TitleFade() }
                            .opacity(isQuiet ? Theme.presence(0.75) : 1)
                    }
                    .foregroundStyle(Theme.quiet)
                }
            }
            .opacity(isOpen && !isEmpty ? 0 : 1)
        }
    }

    /// The domain. The address of an extension is only a long row of letters, so its name stands there.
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

extension View {
    /// On a small ground of the theme, where the bar has the color of a page. It takes no room.
    @ViewBuilder fileprivate func plated(_ look: ProfileLook?) -> some View {
        if let look {
            background(
                Rounded(6).fill(Theme.surface).strokeBorder(Theme.hairline).padding(.horizontal, -4).padding(.vertical, -4)
            )
            .themed(look)
        } else {
            self
        }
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
