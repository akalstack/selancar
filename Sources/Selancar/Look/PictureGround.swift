import AppKit
import SelancarCore
import SwiftUI

/// A picture of the theme behind a part of the browser, with as much of the ground over it as the text there needs.
/// Finished layers: nothing runs while it is seen.
final class PictureGround: NSView {
    private let look: ProfileLook
    private let place: PicturePlace
    private let picture = CALayer(), veil = CALayer()
    /// In the standard look.
    private let radius: CGFloat
    private let fades = CAGradientLayer()

    /// - Parameter radius: Nil for the bar, which has no edge and fades into the frame of the window instead.
    init(_ look: ProfileLook, _ place: PicturePlace, radius: CGFloat?) {
        (self.look, self.place, self.radius) = (look, place, radius ?? 0)
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = true
        layer?.cornerCurve = .continuous
        picture.contentsGravity = .resize
        for part in [picture, veil] { layer?.addSublayer(part) }
        if radius == nil {
            fades.colors = [CGColor.black, CGColor.black, CGColor.clear]
            layer?.mask = fades
        }
        setAccessibilityElement(false)
        setAccessibilityHidden(true)
        look.changed.listen(self) { [unowned self] in needsDisplay = true }
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    override var isFlipped: Bool { true }
    override var wantsUpdateLayer: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        needsDisplay = true
    }

    override func updateLayer() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        layer?.cornerRadius = look.style.radius(radius)
        fades.frame = bounds
        // The last points above the page belong to the frame again.
        fades.locations = [0, NSNumber(value: Double(max(0, 1 - 14 / max(bounds.height, 1)))), 1]
        PictureGround.show(place, of: look, in: bounds, effectiveAppearance.side, picture, veil)
    }

    /// The same for a new tab, whose ground is more than a picture.
    static func show(
        _ place: PicturePlace, of look: ProfileLook, in bounds: CGRect, _ side: Side, _ picture: CALayer, _ veil: CALayer
    ) {
        let ready = look.picture(at: place, side)
        [picture, veil].forEach { $0.isHidden = ready == nil }
        guard let (theme, image) = ready else { return }
        if picture.contents as! CGImage? !== image { picture.contents = image }
        picture.frame = theme[side].rect(of: CGSize(width: image.width, height: image.height), in: bounds.size)
        veil.frame = bounds
        veil.backgroundColor = look.palette[place.ground][side].opacity(look.veil(at: place, side)).cgColor
    }
}

/// The same inside of SwiftUI.
struct PictureBehind: NSViewRepresentable {
    let look: ProfileLook
    let place: PicturePlace
    var radius: CGFloat?

    func makeNSView(context: Context) -> PictureGround { PictureGround(look, place, radius: radius) }
    func updateNSView(_ view: PictureGround, context: Context) {}
}

/// Behind a chat in which nothing was said yet. With the first message it gives way to plain paper, which long text needs.
struct ChatGround: View {
    let shell: ShellModel
    @Environment(MotionSettings.self) private var motion

    var body: some View {
        let isSeen = shell.chatPlace == .chat
        ZStack {
            if isSeen, shell.space.look.isPictured(.chat) {
                PictureBehind(look: shell.space.look, place: .chat, radius: Theme.sheetRadius).transition(.opacity)
            }
        }
        .animation(motion.fade, value: isSeen)
    }
}

/// The figure of the theme at the bottom of the sidebar. It is there only while the tabs leave room for it.
struct SidebarFigure: View {
    let shell: ShellModel
    @Environment(MotionSettings.self) private var motion

    var body: some View {
        let look = shell.space.look
        if shell.look.tabs == .vertical, let figure = look.look.figure, figure.isInSidebar, let image = look.figureImage {
            GeometryReader { area in
                let list = TabArea.arrangement(for: shell).frames(shell.store.outline).size.height
                let row = shell.layout(in: area.size).hasProfileRow ? ShellLayout.profileRowHeight : 0
                let room = area.size.height - ShellLayout.toolbarHeight - list - shell.list.room - row - 28
                let height = min(190, area.size.width * 0.85) * figure.size
                Image(decorative: image, scale: 1).resizable().interpolation(.high).scaledToFit()
                    .frame(maxWidth: area.size.width - 24, maxHeight: height)
                    .opacity(room > height ? 1 : 0)
                    .animation(motion.fade, value: room > height)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, row + 6)
            }
            .allowsHitTesting(false).accessibilityHidden(true)
        }
    }
}

extension ShellModel {
    /// Which picture is behind the tabs. The colors of what lies there depend on it.
    var tabPlace: PicturePlace { look.tabs == .vertical ? .sidebar : .bar }
    /// The same for the buttons at the top. Beside a sidebar they lie on the frame of the window.
    var barPlace: PicturePlace? { look.tabs == .vertical ? nil : .bar }
    var sidebarButtonPlace: PicturePlace? {
        look.tabs == .horizontal ? .bar : isSidebarOpen || isPeeking ? .sidebar : nil
    }
    /// The button that shows it then lies on the sidebar and not on the toolbar.
    var isSidebarBesideButton: Bool { look.side == .left && (isSidebarOpen || isPeeking) }
    /// Only beside a page, and only while the chat is empty.
    var chatPlace: PicturePlace? {
        guard view == .page, panel != .list, shownChat?.entries.isEmpty ?? true else { return nil }
        return .chat
    }
}
