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
