import AppKit
import SwiftUI

/// The site's icon and its loading state, in one place.
///
/// While a page loads the icon steps back and a ring shows progress around it. When the page is
/// ready the ring closes and leaves, and the icon comes forward again. Nothing is swapped.
struct LoadingGlyph: View {
    let icon: NSImage?
    var fallback = "globe"
    let isLoading: Bool
    let progress: Double
    var hasFailed = false
    /// Of the icon: 16 in a tab and in the address bar, 20 on a pinned tile. Its place is 20 for both.
    var size: CGFloat = 16

    @Environment(MotionSettings.self) private var motion
    /// The ring is a view of its own, so it is only there while it is needed.
    @State private var isRingHere = false

    var body: some View {
        ZStack {
            iconView
                .frame(width: size, height: size)
                .scaleEffect(isLoading ? 0.6 : 1)
            if isLoading || isRingHere {
                LoadingRing(isLoading: isLoading, progress: progress, size: size, spring: motion.layerSpring(.loading))
                    .frame(width: 20, height: 20)
                    .transition(.identity)
            }
        }
        .frame(width: 20, height: 20)
        .animation(motion.move(.loading) ?? motion.fade, value: isLoading)
        .task(id: isLoading) {
            if isLoading { return isRingHere = true }
            guard isRingHere else { return }
            try? await Task.sleep(for: .seconds(RingView.leaving))
            if !Task.isCancelled { isRingHere = false }
        }
        .accessibilityLabel(isLoading ? say("Loading") : "")
    }

    @ViewBuilder private var iconView: some View {
        if hasFailed {
            Sign("exclamationmark.triangle.fill")
                .font(.system(size: 12)).foregroundStyle(Theme.warning)
        } else if let icon {
            SitePicture(icon: icon, size: size)
        } else {
            Sign(fallback).font(.system(size: 13)).foregroundStyle(Theme.symbol)
        }
    }
}

/// Core Animation turns the ring, so a page that takes long costs the app nothing.
private struct LoadingRing: NSViewRepresentable {
    let isLoading: Bool
    let progress: Double
    /// Of the icon it goes around.
    let size: CGFloat
    /// Nil with Reduce Motion: the ring stands still and only fades.
    let spring: LayerSpring?

    func makeNSView(context: Context) -> RingView { RingView() }
    func updateNSView(_ view: RingView, context: Context) {
        view.fit(around: size)
        view.show(isLoading: isLoading, progress: progress, spring: spring)
    }
}

final class RingView: SeenView {
    fileprivate static let leaving = 0.7
    private static let turn = 1.2
    private let ring = CAShapeLayer()
    private var isLoading = false
    private var turns = false { didSet { if turns != oldValue { play() } } }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        fit(around: 20)
        ring.fillColor = nil
        ring.lineWidth = 1.75
        ring.lineCap = .round
        ring.strokeEnd = 0.14
        ring.opacity = 0
        ring.contentsScale = 2
        layer?.addSublayer(ring)
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    override var isFlipped: Bool { true }
    override var wantsUpdateLayer: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func updateLayer() { ring.strokeColor = Theme.accent.cg(in: self) }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ring.position = CGPoint(x: bounds.midX, y: bounds.midY)
        CATransaction.commit()
    }

    /// The ring ends about where the icon does.
    func fit(around icon: CGFloat) {
        let across = min(17, icon - 1)
        guard ring.bounds.width != across else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ring.bounds = CGRect(x: 0, y: 0, width: across, height: across)
        ring.path = CGPath(ellipseIn: ring.bounds, transform: nil)
        CATransaction.commit()
    }

    func show(isLoading: Bool, progress: Double, spring: LayerSpring?) {
        set("strokeEnd", to: isLoading ? max(0.14, min(progress, 0.96)) : 1, with: spring)
        // It turns until it is gone, or a ring that closes would jump back to where it began.
        turns = spring != nil && (isLoading || turns)
        guard isLoading != self.isLoading else { return }
        self.isLoading = isLoading
        set("opacity", to: isLoading ? 1 : 0, with: spring)
        if spring != nil { set("transform.scale", to: isLoading ? 1 : 1.3, with: spring) }
    }

    /// For tests.
    var isTurning: Bool { ring.animation(forKey: "turn") != nil }

    override func play() {
        guard turns, isSeen else { return ring.removeAnimation(forKey: "turn") }
        guard !isTurning else { return }
        let turn = CABasicAnimation(keyPath: "transform.rotation.z")
        turn.fillMode = .backwards
        turn.byValue = 2 * Double.pi
        turn.duration = Self.turn
        turn.repeatCount = .infinity
        ring.add(turn, forKey: "turn")
    }

    private func set(_ keyPath: String, to value: Double, with spring: LayerSpring?) {
        let old = (ring.value(forKeyPath: keyPath) as? NSNumber)?.doubleValue
        guard old != value else { return }
        let shown = (ring.presentation() ?? ring).value(forKeyPath: keyPath)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ring.setValue(value, forKeyPath: keyPath)
        CATransaction.commit()
        let change: CABasicAnimation
        if let spring {
            change = spring.animation(keyPath)
        } else {
            change = CABasicAnimation(keyPath: keyPath)
            change.fillMode = .backwards
            change.duration = MotionToken.fade
        }
        change.fromValue = shown
        change.toValue = value
        ring.add(change, forKey: keyPath)
    }
}
