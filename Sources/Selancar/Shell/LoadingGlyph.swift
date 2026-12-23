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

    @Environment(MotionSettings.self) private var motion
    /// The ring is a view of its own, so it is only there while it is needed.
    @State private var isRingHere = false

    var body: some View {
        ZStack {
            iconView
                .frame(width: 16, height: 16)
                .scaleEffect(isLoading ? 0.6 : 1)
            if isLoading || isRingHere {
                LoadingRing(isLoading: isLoading, progress: progress, spring: motion.layerSpring(.loading))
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
        .accessibilityLabel(isLoading ? "Loading" : "")
    }

    @ViewBuilder private var iconView: some View {
        if hasFailed {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 12)).foregroundStyle(Theme.warning)
        } else if let icon {
            SitePicture(icon: icon, size: 20)
        } else {
            Image(systemName: fallback).font(.system(size: 13)).foregroundStyle(Theme.quiet)
        }
    }
}

/// Core Animation turns the ring, so a page that takes long costs the app nothing.
private struct LoadingRing: NSViewRepresentable {
    let isLoading: Bool
    let progress: Double
    /// Nil with Reduce Motion: the ring stands still and only fades.
    let spring: LayerSpring?

    func makeNSView(context: Context) -> RingView { RingView() }
    func updateNSView(_ view: RingView, context: Context) { view.show(isLoading: isLoading, progress: progress, spring: spring) }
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
        ring.path = CGPath(ellipseIn: CGRect(x: 0, y: 0, width: 17, height: 17), transform: nil)
        ring.bounds = CGRect(x: 0, y: 0, width: 17, height: 17)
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

    override func updateLayer() { ring.strokeColor = NSColor(Theme.accent).cgColor }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ring.position = CGPoint(x: bounds.midX, y: bounds.midY)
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
