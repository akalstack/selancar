import AppKit
import SelancarCore
import SwiftUI

/// The gradient of the theme behind one part of the window: the part of the gradient that lies there, under the layer of
/// that part. It is as large as the window and moves against what it belongs to, so the gradient itself never moves.
///
/// Everything is one finished layer and solid. Nothing is drawn anew while something moves or the window changes its size,
/// and no page shines through.
final class WindowGround: NSView {
    /// Nil is the frame of the window itself.
    private let role: Palette.Role?
    private let gradient = CAGradientLayer()

    init(_ role: Palette.Role?) {
        self.role = role
        super.init(frame: .zero)
        wantsLayer = true
        layer?.addSublayer(gradient)
        setAccessibilityElement(false)
        setAccessibilityHidden(true)
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    override var isFlipped: Bool { true }
    override var wantsUpdateLayer: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        gradient.frame = bounds
        CATransaction.commit()
    }

    override func updateLayer() {
        let palette = liveColors.palette, (start, end) = Blend.ends(palette.direction)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        gradient.isHidden = !palette.isColored
        let colors = palette.gradient(under: role, effectiveAppearance.side).map(\.cgColor)
        // One color alone is no gradient for Core Animation.
        gradient.colors = colors.count == 1 ? colors + colors : colors
        (gradient.startPoint, gradient.endPoint) = (start, end)
        CATransaction.commit()
    }

    /// Goes where the window is, after the part it belongs to has got a new place.
    func follow(with spring: LayerSpring?) {
        guard let part = superview, let whole = window?.contentView else { return }
        move(to: part.convert(whole.bounds, from: whole), with: spring)
    }
}

/// The same inside of SwiftUI, for what does not move: the small pictures of a window, and setup.
struct FrameGround: View {
    @Environment(\.palette) private var palette
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        if palette.isColored {
            let side = Side(isDark: scheme == .dark, isStrong: DisplayNeeds.shared.increasesContrast)
            let (start, end) = Blend.ends(palette.direction)
            LinearGradient(
                colors: palette.gradient(under: nil, side).map { ThemeColor(.any($0)).color(palette) },
                startPoint: UnitPoint(x: start.x, y: start.y), endPoint: UnitPoint(x: end.x, y: end.y))
        } else {
            Theme.chrome
        }
    }
}

extension View {
    /// Behind a page of Selancar. In a theme with colors the tab has its ground already.
    func pageGround() -> some View { modifier(PageGround()) }
}

private struct PageGround: ViewModifier {
    @Environment(\.palette) private var palette
    func body(content: Content) -> some View { content.background(palette.isColored ? .clear : Theme.surface) }
}

extension ThemeColor {
    /// A layer over the gradient of the window, as the one solid color it is seen as at this place. For what has to look
    /// like the ground it lies on.
    /// - Parameter area: In the view. Nil is all of it that can be seen.
    @MainActor func seen(in view: NSView, at area: CGRect? = nil) -> ThemeColor {
        let palette = view.liveColors.palette
        guard palette.isColored, let role = layer, let whole = view.window?.contentView, !whole.bounds.isEmpty else {
            return self
        }
        let place = view.convert(area ?? view.visibleRect, to: whole), size = whole.bounds
        let down = (place.midY - size.minY) / size.height
        let point = CGPoint(x: (place.midX - size.minX) / size.width, y: whole.isFlipped ? down : 1 - down)
        return ThemeColor(.any(palette.seen(role, at: point, view.effectiveAppearance.side)))
    }
}
