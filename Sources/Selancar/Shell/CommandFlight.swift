import AppKit
import SelancarCore
import SwiftUI

/// Darkens the page a little while the command window lies over it. It never moves, and never takes a click: the window
/// decides what a click beside the box does.
final class VeilView: NSView {
    /// The page stays readable below it: the shadow of the window says which of the two is in front.
    static var strength: CGFloat { DisplayNeeds.shared.increasesContrast ? 1 : 0.5 }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        alphaValue = 0
        setAccessibilityElement(false)
        setAccessibilityHidden(true)
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() { layer?.backgroundColor = Theme.veil.cg(in: self) }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// From where it is right now. Two fades on top of each other would make it as dark as it gets for a moment, when the
    /// commands are closed as soon as they opened: Core Animation adds them one after the other and never goes below zero.
    func cover(_ isOn: Bool) {
        let next = isOn ? Self.strength : 0
        guard alphaValue != next, let layer else { return }
        let change = CABasicAnimation(keyPath: "opacity")
        change.fromValue = layer.presentation()?.opacity ?? layer.opacity
        change.duration = MotionToken.fade
        change.timingFunction = CAMediaTimingFunction(name: .easeOut)
        change.fillMode = .backwards
        change.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        alphaValue = next
        layer.add(change, forKey: "cover")
    }
}

/// What was typed in the command window or a new tab goes to the address bar. A finished picture of the box does, moved by
/// Core Animation, so it needs neither the page nor a layout. The page loads long before it arrives.
final class CommandFlight {
    private unowned let stage: NSView
    private let motion: MotionSettings
    private var box: FlyingBox?

    init(on stage: NSView, motion: MotionSettings) { (self.stage, self.motion) = (stage, motion) }

    /// - Parameter middle: Where the address begins in its bar.
    /// - Returns: False when nothing moves, so the box itself has to go.
    func leave(_ text: String, from start: CGRect, to goal: CGRect, middle: CGFloat, origin: ActionOrigin, below top: NSView)
        -> Bool
    {
        end()
        guard let spring = motion.layerSpring(origin == .keyboard ? .messageFromKeyboard : .message),
            start.width > 0, goal.width > 0, stage.bounds.contains(goal)
        else { return false }
        let box = FlyingBox(text, frame: start, stage.liveColors)
        self.box = box
        stage.addSubview(box, positioned: .below, relativeTo: top)
        box.fly(to: goal, middle: middle, with: spring)
        // It looks as if it had arrived long before the spring is at rest.
        let time = spring.duration * 0.55
        Task { [weak self, weak box] in
            try? await Task.sleep(for: .seconds(time))
            guard let box, self?.box === box else { return }
            box.fade(to: 0, over: 0.1)
            try? await Task.sleep(for: .milliseconds(120))
            if self?.box === box { self?.end() }
        }
        return true
    }

    /// The next thing the person does ends it.
    func end() {
        box?.removeFromSuperview()
        box = nil
    }

    var isEmpty: Bool { box == nil }
}

private final class FlyingBox: NSView {
    private let words: NSHostingView<AnyView>
    private static let lead = CommandBarView.textStart

    init(_ text: String, frame: CGRect, _ look: LiveColors) {
        words = NSHostingView(
            rootView: AnyView(
                Text(text).words(16).foregroundStyle(Theme.ink).lineLimit(1).truncationMode(.tail)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .environment(\.palette, look.palette).environment(\.style, look.style)))
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerCurve = .continuous
        layer?.cornerRadius = look.style.radius(Theme.inputRadius)
        layer?.masksToBounds = true
        layer?.borderWidth = 1
        words.sizingOptions = []
        words.wantsLayer = true
        words.frame = CGRect(x: Self.lead, y: (frame.height - 24) / 2, width: max(0, frame.width - Self.lead * 2), height: 24)
        addSubview(words)
        setAccessibilityElement(false)
        setAccessibilityHidden(true)
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    override var isFlipped: Bool { true }
    override var wantsUpdateLayer: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func updateLayer() {
        layer?.backgroundColor = Theme.input.cg(in: self)
        layer?.borderColor = Theme.hairline.cg(in: self)
    }

    func fly(to goal: CGRect, middle: CGFloat, with spring: LayerSpring) {
        layoutSubtreeIfNeeded()
        move(to: goal, with: spring)
        setCornerRadius(liveColors.style.radius(10), with: spring)
        words.move(to: CGRect(origin: CGPoint(x: middle, y: (goal.height - 24) / 2), size: words.frame.size), with: spring)
        // The address is written below it. There is never a moment with both.
        words.fade(to: 0, over: spring.duration * 0.5)
    }
}
