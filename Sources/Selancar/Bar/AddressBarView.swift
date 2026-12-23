import AppKit
import SelancarCore
import SwiftUI

/// The address bar while nobody types in it. The stage moves it with the sidebar and the AI panel, so nothing in it
/// is laid out on the way. The moment it is used, `CommandBarView` takes over in the same place with the same look.
final class AddressBarView: SurfaceView {
    static let radius: CGFloat = 10
    static let height: CGFloat = 34
    private let shell: ShellModel
    private let site: HostView<AnyView>
    private let warning: HostView<AnyView>
    let button: SiteButton
    private var isHovering = false {
        didSet {
            guard isHovering != oldValue else { return }
            shell.bar.isPointedAt = isHovering
            hoverChanged()
        }
    }
    private var isPressed = false

    init(shell: ShellModel) {
        self.shell = shell
        site = .of(AddressSite(shell: shell).accessibilityHidden(true), shell.motion, isCalm: true)
        warning = .of(AddressWarning(shell: shell).accessibilityHidden(true), shell.motion, isCalm: true)
        button = SiteButton(shell: shell)
        super.init(fill: Theme.bar, border: Theme.hairline, radius: Self.radius, clips: true)
        showsBorder = .withContrast
        addSubview(button)
        addSubview(site)
        addSubview(warning)
        for view in [site, warning] { view.setAccessibilityHidden(true) }
        addTrackingArea(
            NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
        setAccessibilityElement(true)
        setAccessibilityEnabled(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel("Address and commands")
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    func arrange(_ layout: ShellLayout, with spring: LayerSpring?) {
        let target = layout.addressBar
        move(to: target, with: spring)
        fade(to: layout.view == .start ? 0 : 1, over: spring == nil ? nil : MotionToken.fade)
        button.frame = ShellLayout.siteButton
        button.isHidden = layout.view == .start
        // The name keeps to the left edge, the warning to the right one.
        let room = AddressWarning.width(in: target.width)
        let page = shell.view == .page ? shell.store.activePage : nil
        let isInsecure = page?.url?.isInsecure == true && page?.failure == nil
        site.fill(CGRect(x: 0, y: 0, width: max(0, target.width - (isInsecure ? room : 0)), height: target.height))
        warning.move(to: CGRect(x: target.width - room, y: 0, width: room, height: target.height), with: spring)
    }

    // MARK: Using it

    /// Everything opens the address, only the icon of the site has a use of its own.
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard super.hitTest(point) != nil, alphaValue > 0 else { return nil }
        let isOnIcon = shell.currentSite != nil && button.frame.contains(convert(point, from: superview))
        return isOnIcon ? button : self
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { false }
    override var mouseDownCanMoveWindow: Bool { false }
    override func mouseEntered(with event: NSEvent) { isHovering = true }
    // Hidden, it does not know. The bar in its place looks as it did.
    override func mouseExited(with event: NSEvent) { if !isHidden { isHovering = false } }

    func lookForPointer() {
        guard let window, !shell.bar.isOpen else { return }
        let isInside = bounds.contains(convert(window.mouseLocationOutsideOfEventStream, from: nil))
        isHovering = isInside && window.isVisible && NSApp.isActive
    }
    override func mouseDown(with event: NSEvent) { isPressed = true }
    override func mouseUp(with event: NSEvent) {
        defer { isPressed = false }
        if isPressed, bounds.contains(convert(event.locationInWindow, from: nil)) { open() }
    }

    private func open() { shell.openBar(.address, from: .pointer) }

    override func accessibilityPerformPress() -> Bool { open(); return true }
    override func accessibilityValue() -> Any? { shell.view == .page ? shell.store.activePage?.url?.absoluteString ?? "" : "" }
    override func isAccessibilityElement() -> Bool { alphaValue > 0 }

    private func hoverChanged() {
        fill = isHovering ? Theme.barHover : Theme.bar
        guard let layer else { return }
        let change = CABasicAnimation(keyPath: "backgroundColor")
        change.fromValue = layer.presentation()?.backgroundColor ?? layer.backgroundColor
        change.duration = MotionToken.fade
        layer.add(change, forKey: "hover")
    }
}

/// The icon of the site and its name.
struct AddressSite: View {
    let shell: ShellModel
    /// Off while the whole address stands there.
    var showsName = true
    /// The ring of a page that loads turns only where it can be seen.
    var isSeen = true

    var body: some View {
        let _ = WorkCount.built("AddressSite")
        let page = shell.view == .page ? shell.store.activePage : nil
        HStack(spacing: 8) {
            LoadingGlyph(
                icon: page?.favicon, fallback: page == nil ? "magnifyingglass" : "globe",
                isLoading: isSeen && page?.isLoading == true, progress: page?.progress ?? 0, hasFailed: page?.failure != nil)
            Text(page.map { Self.name(of: $0, in: shell) } ?? "Search or enter address")
                .font(.system(size: 13, weight: .medium)).foregroundStyle(page == nil ? Theme.quiet : Theme.ink).lineLimit(1)
                .opacity(showsName ? 1 : 0)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    /// The site. The address of an extension is only a long row of letters, so its name stands there.
    static func name(of page: PageModel, in shell: ShellModel) -> String {
        guard let url = page.url, url.scheme == "chrome-extension" else { return page.url?.siteName ?? "Untitled" }
        return shell.extensions.buttons.first { $0.id == url.host() }?.name ?? "Extension"
    }
}

/// Said also while nobody uses the bar.
struct AddressWarning: View {
    static let help = "This site sends everything without protection. Others on the network can read and change it."
    let shell: ShellModel

    static func width(in bar: CGFloat) -> CGFloat { bar > 260 ? 106 : 32 }

    var body: some View {
        let page = shell.view == .page ? shell.store.activePage : nil
        GeometryReader { area in
            if page?.url?.isInsecure == true, page?.failure == nil {
                NotSecure(hasRoom: area.size.width > 60).padding(.trailing, 10)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
            }
        }
    }
}

struct NotSecure: View {
    let hasRoom: Bool

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "lock.slash").font(.system(size: 11, weight: .semibold))
            if hasRoom { Text("Not secure").font(.system(size: 12, weight: .medium)).fixedSize() }
        }
        .foregroundStyle(Theme.warning)
        .help(AddressWarning.help)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Not secure")
    }
}
