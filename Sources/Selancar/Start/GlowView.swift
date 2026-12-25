import AppKit
import SelancarCore
import SwiftUI

/// The quiet light under the input. It grows a little with focus and typing, and goes down with the input when a
/// message is sent. One layer with a gradient: Core Animation moves it, and typing never waits for it.
final class GlowView: NSView {
    private let light = NSView()
    private let gradient = CAGradientLayer()
    private static let size = CGSize(width: 980, height: 340)

    var isReduced = false { didSet { if isReduced != oldValue { breathe() } } }
    /// Another background was chosen for the new tab.
    var isPlain = false { didSet { gradient.isHidden = isPlain } }
    /// Nil without focus, else how much is typed, from 0 to 1.
    var energy: Double? { didSet { if energy != oldValue { grow() } } }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = true
        light.wantsLayer = true
        light.setFrameSize(Self.size)
        addSubview(light)
        gradient.type = .radial
        gradient.startPoint = CGPoint(x: 0.5, y: 0.5)
        gradient.endPoint = CGPoint(x: 1, y: 1)
        // The fall of a blurred light. A plain gradient would show an edge.
        gradient.locations = (0...8).map { NSNumber(value: Double($0) / 8) }
        gradient.frame = CGRect(origin: .zero, size: Self.size)
        light.layer?.addSublayer(gradient)
        setAccessibilityElement(false)
        grow()
        NotificationCenter.default.addObserver(
            self, selector: #selector(windowChanged), name: .NSProcessInfoPowerStateDidChange, object: nil)
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let color = Theme.glow
        gradient.colors = (0...8).map { step in
            let distance = Double(step) / 8
            return color.opacity(0.72 * exp(-distance * distance * 4) * (1 - distance)).cg(in: self)
        }
        CATransaction.commit()
    }

    /// - Parameter edge: Between a page and the full chat. The light is not on the page while the edge passes over it.
    func arrange(_ layout: ShellLayout, input: CGRect, with spring: LayerSpring?, behind edge: LayerSpring? = nil) {
        move(to: layout.card, with: spring)
        // A little below the input, so most of the light is under it.
        let center = CGPoint(
            x: input.midX - layout.card.minX, y: input.midY - layout.card.minY + (layout.view == .start ? 44 : 6))
        light.move(
            to: CGRect(
                x: center.x - Self.size.width / 2, y: center.y - Self.size.height / 2, width: Self.size.width,
                height: Self.size.height),
            with: spring)
        let strength: CGFloat = layout.view == .start ? 1 : layout.view == .chat ? 0.45 : 0
        if let third = edge.map({ $0.duration / 3 }) {
            light.fade(to: strength, over: third, after: strength > 0 ? third * 2 : 0)
        } else {
            light.fade(to: strength, over: spring == nil ? nil : 0.4)
        }
        isResting = layout.view != .start
    }

    private var isResting = true {
        didSet {
            guard isResting != oldValue else { return }
            isOwed = !isResting
            breathe()
        }
    }
    /// It breathes once for each new tab, and then runs out. Stopped halfway, its light would jump.
    private var isOwed = false

    /// Another tab is in view, and its light is there at once, also when the keyboard only now goes to its input.
    func jump() {
        jumps = true
        gradient.removeAllAnimations()
        // The keyboard arrives at the input a moment later, and that belongs to it.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in self?.jumps = false }
    }
    private var jumps = false

    private func grow() {
        CATransaction.begin()
        CATransaction.setDisableActions(isReduced || jumps)
        CATransaction.setAnimationDuration(0.5)
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.25, 1))
        gradient.opacity = energy == nil ? 0.62 : Float(0.86 + 0.14 * (energy ?? 0))
        let width = energy.map { 1 + 0.06 * $0 } ?? 0.94
        let height = energy.map { 1 + 0.22 * $0 } ?? 0.86
        gradient.transform = CATransform3DMakeScale(width, height, 1)
        CATransaction.commit()
    }

    // MARK: Breathing

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard let window else { return }
        for name in [
            NSWindow.didChangeOcclusionStateNotification, NSWindow.didBecomeKeyNotification,
        ] {
            NotificationCenter.default.addObserver(self, selector: #selector(windowChanged), name: name, object: window)
        }
    }

    @objc nonisolated private func windowChanged() { Task { @MainActor in breathe() } }

    /// A slow breath on a new tab in front. It rests after two.
    private func breathe() {
        guard let layer = light.layer else { return }
        guard !isReduced, window?.occlusionState.contains(.visible) == true else {
            return layer.removeAnimation(forKey: "breath")
        }
        guard isOwed, IdleMotion.isAllowed(in: window), layer.animation(forKey: "breath") == nil else { return }
        isOwed = false
        let breath = CAKeyframeAnimation(keyPath: "transform.scale.y")
        breath.fillMode = .backwards
        breath.values = [1, 1.09, 1]
        breath.timingFunctions = [CAMediaTimingFunction(name: .easeInEaseOut), CAMediaTimingFunction(name: .easeInEaseOut)]
        breath.duration = 7
        breath.repeatCount = 2
        breath.preferredFrameRateRange = IdleMotion.frameRate
        layer.add(breath, forKey: "breath")
    }
}

/// Motion that nobody asked for plays only where someone sees it and where it costs nothing that matters.
enum IdleMotion {
    /// Slow enough that this looks the same as 120.
    static let frameRate = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 30)

    static func isAllowed(in window: NSWindow?) -> Bool {
        guard let window else { return false }
        return window.occlusionState.contains(.visible) && window.isKeyWindow && !ProcessInfo.processInfo.isLowPowerModeEnabled
    }
}
