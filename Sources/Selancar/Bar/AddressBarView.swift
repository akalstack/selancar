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
    let button: SiteButton
    private let reader: HostView<AnyView>
    private var isHovering = false {
        didSet {
            guard isHovering != oldValue else { return }
            shell.bar.isPointedAt = isHovering
            hoverChanged()
        }
    }
    private var isPressed = false
    private var watch: PointerWatch?

    init(shell: ShellModel) {
        self.shell = shell
        button = SiteButton(shell: shell)
        reader = .of(ReaderButtons(shell: shell).keepingPeopleSafe(), shell.motion, shell.space.look, isCalm: true)
        super.init(fill: Theme.bar, border: Theme.hairline, radius: Self.radius, clips: true)
        showsBorder = .withContrast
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
            _ = (shell.addressStart(in: bounds.width), ReaderButtons.width(shell))
        } onChange: { [weak self] in
            Task { @MainActor in self?.nameChanged() }
        }
    }

    private func placeReader(in width: CGFloat) {
        let wide = ReaderButtons.width(shell)
        // A very small bar has only room for the name.
        reader.isHidden = wide == 0 || shell.addressStart(in: width) < wide + 4
        reader.frame = CGRect(x: width - wide - 2, y: 0, width: wide, height: Self.height)
    }

    private func nameChanged() {
        placeReader(in: bounds.width)
        button.move(to: shell.siteButton(in: bounds.width), with: nil)
        followName()
    }

    func arrange(_ layout: ShellLayout, with spring: LayerSpring?) {
        let target = layout.addressBar
        move(to: target, with: spring)
        fade(to: layout.view == .start ? 0 : 1, over: spring == nil ? nil : MotionToken.fade)
        button.move(to: shell.siteButton(in: target.width), with: spring)
        button.isHidden = layout.view == .start
        placeReader(in: target.width)
    }

    // MARK: Using it

    /// Everything opens the address, only the icon of the site has a use of its own.
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let found = super.hitTest(point), alphaValue > 0 else { return nil }
        if shell.canRead || shell.showsTranslateMark || shell.showsMacroMark,
            reader.frame.contains(convert(point, from: superview))
        {
            return found
        }
        let isOnIcon = shell.currentSite != nil && button.frame.contains(convert(point, from: superview))
        return isOnIcon ? button : self
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { false }
    override var mouseDownCanMoveWindow: Bool { false }

    func lookForPointer() {
        guard let window, !shell.bar.isOpen else { return }
        let place = window.mouseLocationOutsideOfEventStream
        let isInside = bounds.contains(convert(place, from: nil)) && isOnTop(at: place)
        isHovering = isInside && window.isVisible && NSApp.isActive
    }
    override func mouseDown(with event: NSEvent) { isPressed = true }
    override func mouseUp(with event: NSEvent) {
        defer { isPressed = false }
        if isPressed, bounds.contains(convert(event.locationInWindow, from: nil)) { open() }
    }

    private func open() { shell.openBar(.address, from: .pointer) }

    override func accessibilityPerformPress() -> Bool { open(); return true }
    override func accessibilityValue() -> Any? {
        shell.view == .page ? shell.store.activePage?.url?.absoluteString ?? "" : shell.addressChat ?? ""
    }
    override func isAccessibilityElement() -> Bool { alphaValue > 0 }

    /// On a picture the name of the site keeps solid ground.
    override func updateLayer() {
        super.updateLayer()
        guard let place = shell.barPlace, shell.space.look.isPictured(place) else { return }
        let side = effectiveAppearance.side, palette = shell.space.look.palette
        layer?.backgroundColor = palette[isHovering ? .barHover : .bar][side].over(palette[.chrome][side]).cgColor
    }

    private func hoverChanged() {
        fill = Theme.bar(isPointedAt: isHovering, onSheet: shell.barPlace == nil)
        guard let layer else { return }
        let change = CABasicAnimation(keyPath: "backgroundColor")
        change.fillMode = .backwards
        change.fromValue = layer.presentation()?.backgroundColor ?? layer.backgroundColor
        change.duration = MotionToken.fade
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

extension ShellModel {
    private var addressPage: PageModel? { view == .page ? store.activePage : nil }
    fileprivate var addressTitle: String {
        addressPage.map { AddressSite.name(of: $0, in: self) } ?? addressChat ?? AddressSite.placeholder
    }

    /// A tab that is a chat has no address. Its name stands there, and a click still opens the address.
    fileprivate var addressChat: String? { view == .chat ? shownChat?.title : nil }

    /// "Not secure" stands before the name and belongs to it. It leaves when another address is typed.
    var showsNotSecure: Bool {
        guard let page = addressPage, page.url?.isInsecure == true, page.failure == nil else { return false }
        return !(bar.isOpen && bar.mode == .address && bar.isReplaced)
    }

    /// How far from the left edge the text of the address begins, once it is open.
    func addressTextStart(in width: CGFloat) -> CGFloat {
        38 + (showsNotSecure ? NotSecure.width(in: width) + 8 : 0) + playbackMark(in: width) + useMark
    }

    /// Leaves like "Not secure" when another address is typed. A page with one of them never has the other.
    var showsPlaybackMark: Bool { isPlaybackProtected && !(bar.isOpen && bar.mode == .address && bar.isReplaced) }
    private func playbackMark(in width: CGFloat) -> CGFloat { showsPlaybackMark ? PlaybackMark.width(in: width) + 8 : 0 }

    /// The page in view sees or hears the person.
    var shownUse: PageUse? {
        bar.isOpen && bar.mode == .address && bar.isReplaced ? nil : addressPage?.use
    }
    private var useMark: CGFloat { shownUse == nil ? 0 : UseMark.width + 8 }

    /// How far icon and name stand from the left edge while nobody uses the bar, so that they are in its middle.
    func addressStart(in width: CGFloat) -> CGFloat {
        let content = addressTextStart(in: width) + 10 + AddressSite.width(of: addressTitle)
        return max(0, (width - content).rounded(.down) / 2)
    }

    /// In the coordinates of the bar. The marks for protected playback and for a camera in use are a part of it.
    func siteButton(in width: CGFloat) -> CGRect {
        var button = ShellLayout.siteButton.offsetBy(dx: addressStart(in: width), dy: 0)
        button.size.width += playbackMark(in: width) + useMark
        return button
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

    var body: some View {
        let _ = WorkCount.built("AddressSite")
        let page = shell.view == .page ? shell.store.activePage : nil
        let isOpen = shell.bar.isOpen && shell.bar.mode == .address
        // Open, the text field shows the address, and only the words for an empty one stand here.
        let chat = isOpen ? nil : shell.addressChat
        let isEmpty = isOpen ? !shell.bar.hasText : page == nil && chat == nil
        GeometryReader { area in
            HStack(spacing: 8) {
                LoadingGlyph(
                    icon: page?.favicon,
                    fallback: page == nil ? chat == nil ? "magnifyingglass" : "bubble.left" : page?.url?.ownSymbol ?? "globe",
                    isLoading: page?.isLoading == true, progress: page?.progress ?? 0, hasFailed: page?.failure != nil
                )
                // The ring of one tab does not close over the icon of the next.
                .id(shell.store.activeID)
                if shell.showsNotSecure { NotSecure(bar: area.size.width) }
                if shell.showsPlaybackMark { PlaybackMark(bar: area.size.width) }
                if let use = shell.shownUse { UseMark(use: use) }
                Text(isEmpty ? Self.placeholder : shell.addressTitle)
                    .words(13, .medium).foregroundStyle(isEmpty ? Theme.quiet : Theme.ink).lineLimit(1)
                    .opacity(isOpen && !isEmpty ? 0 : 1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.leading, isOpen ? 0 : shell.addressStart(in: area.size.width))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }

    /// The site. The address of an extension is only a long row of letters, so its name stands there.
    static func name(of page: PageModel, in shell: ShellModel) -> String {
        if page.url?.isOwnPage == true { return page.displayTitle }
        guard let url = page.url, url.scheme == "chrome-extension" else { return page.url?.siteName ?? say("Untitled") }
        return shell.extensions.buttons.first { $0.id == url.host() }?.name ?? say("Extension")
    }

    private static var measured = (name: "", width: CGFloat(0))
    static func width(of name: String) -> CGFloat {
        if measured.name != name {
            let font = NSFont.systemFont(ofSize: 13, weight: .medium)
            measured = (name, (name as NSString).size(withAttributes: [.font: font]).width.rounded(.up))
        }
        return measured.width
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
