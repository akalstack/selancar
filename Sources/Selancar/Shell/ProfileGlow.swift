import AppKit
import SelancarCore
import SwiftUI

extension ShellModel {
    /// Which profile this is, for the chosen tab and the glow. Nil with one profile, with a theme of its own, in a private window and when turned off.
    var profileColor: TabGroup.Color? {
        guard look.glowsInProfileColor, !space.look.hasOwnColors, windows?.hasSeveralProfiles == true else { return nil }
        return space.profile.color
    }

    /// Whoever asked macOS for calm surfaces has the color only on the letter and the chosen tab.
    static func glow(_ color: TabGroup.Color?) -> TabGroup.Color? {
        DisplayNeeds.shared.increasesContrast || DisplayNeeds.shared.reducesTransparency ? nil : color
    }
}

extension EnvironmentValues {
    @Entry var profileColor: TabGroup.Color?
}

/// A soft light in the profile's color, at the top left of the sidebar or behind the letters in the bar. A finished layer
/// for each of two profiles: a swipe only changes how much is seen of them, and nothing moves at rest.
final class ProfileGlow: NSView {
    enum Place { case sidebar, bar }

    /// How far down it goes: a third of the sidebar, but not over the whole list on a tall screen.
    static func reach(in height: CGFloat) -> CGFloat { min(max(height / 3, 160), 320) }
    /// A little above the top, so the strongest part has no text on it.
    static let rise: CGFloat = 10
    /// How much is left of it, from its middle (0) to its edge (1).
    static func strength(at distance: Double) -> Double { distance >= 1 ? 0 : (1 - distance) * (1 - distance) }
    /// Behind the letters and the first tabs of the bar it is as strong as where the tabs of the sidebar begin.
    static let inBar = 0.68

    private let shell: ShellModel
    private let place: Place
    private let own = CAGradientLayer(), other = CAGradientLayer()
    private var next: TabGroup.Color?
    /// Where the letters are, in the bar.
    private var middle: CGFloat = 0

    init(_ place: Place, shell: ShellModel) {
        (self.place, self.shell) = (place, shell)
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = true
        if place == .sidebar {
            layer?.cornerRadius = Theme.sidebarRadius
            layer?.cornerCurve = .continuous
        }
        for gradient in [own, other] {
            gradient.type = .radial
            gradient.locations = (0...8).map { NSNumber(value: Double($0) / 8) }
            layer?.addSublayer(gradient)
        }
        other.opacity = 0
        setAccessibilityElement(false)
        setAccessibilityHidden(true)
        observe()
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    override var isFlipped: Bool { true }
    override var wantsUpdateLayer: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// What can be seen now: the colors, and how much of each.
    var colors: [(color: TabGroup.Color, share: Float)] {
        [(ShellModel.glow(shell.profileColor), own.opacity), (ShellModel.glow(next), other.opacity)].compactMap { color, share in
            color.map { ($0, share) }
        }
    }

    private func observe() {
        withObservationTracking {
            _ = ShellModel.glow(shell.profileColor)
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.needsDisplay = true
                self?.observe()
            }
        }
    }

    override func updateLayer() {
        quietly {
            if place == .sidebar { layer?.cornerRadius = liveColors.style.radius(Theme.sidebarRadius) }
            for (gradient, color) in [(own, shell.profileColor), (other, next)] {
                gradient.isHidden = ShellModel.glow(color) == nil
                guard let color else { continue }
                let light = Theme.glow(of: color)
                gradient.colors = (0...8).map { step in
                    let part = Self.strength(at: Double(step) / 8) * (place == .bar ? Self.inBar : 1)
                    return light.opacity(part).cg(in: self)
                }
            }
        }
    }

    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        fit()
    }

    func stand(behind x: CGFloat) {
        middle = x
        fit()
    }

    private func fit() {
        let height = place == .sidebar ? Self.reach(in: bounds.height) : bounds.height
        guard bounds.width > 0, height > 0 else { return }
        let center = place == .sidebar ? CGPoint(x: bounds.width * 0.22, y: -Self.rise) : CGPoint(x: middle, y: height / 2)
        let radii =
            place == .sidebar
            ? CGSize(width: bounds.width * 1.2, height: height + Self.rise) : CGSize(width: 240, height: height * 0.7)
        quietly {
            for gradient in [own, other] {
                gradient.frame = CGRect(x: 0, y: 0, width: bounds.width, height: height)
                gradient.startPoint = CGPoint(x: center.x / bounds.width, y: center.y / height)
                gradient.endPoint = CGPoint(x: (center.x + radii.width) / bounds.width, y: (center.y + radii.height) / height)
            }
        }
    }

    // MARK: From one profile to another

    /// Under the fingers: `share` of the way to the other profile.
    func blend(with color: TabGroup.Color?, share: CGFloat) {
        if next != color {
            next = color
            updateLayer()
        }
        quietly {
            for (gradient, part) in [(own, 1 - share), (other, share)] {
                gradient.removeAnimation(forKey: "blend")
                gradient.opacity = Float(part)
            }
        }
    }

    /// The other color goes, and this profile's own is there.
    func settle(from color: TabGroup.Color?, share: CGFloat, with animation: CABasicAnimation?) {
        blend(with: color, share: 0)
        guard let animation, share > 0 else { return }
        for (gradient, from, to) in [(own, 1 - share, 1), (other, share, 0)] as [(CALayer, CGFloat, CGFloat)] {
            let copy = animation.copy() as! CABasicAnimation
            (copy.fromValue, copy.toValue) = (from, to)
            gradient.add(copy, forKey: "blend")
        }
    }

    static func fade(over duration: Double) -> CABasicAnimation {
        let animation = CABasicAnimation(keyPath: "opacity")
        animation.duration = duration
        animation.timingFunction = CAMediaTimingFunction(name: .easeOut)
        return animation
    }

    private func quietly(_ change: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        change()
        CATransaction.commit()
    }
}
