import AppKit
import SwiftUI

/// The two drops of the logo as layers. Core Animation moves them, so motion costs the app nothing.
final class LogoLayerView: SeenView {
    enum Motion: Equatable {
        case still
        /// Plays once: the drops glide together, turn upright, go slightly too far and settle into the S.
        case settle
    }

    private let turn = CALayer()
    private let lower = CAGradientLayer()
    private let upper = CAGradientLayer()
    var motion = Motion.still { didSet { if motion != oldValue { motionChanged() } } }
    var isReduced = false {
        didSet {
            guard isReduced != oldValue else { return }
            stop()
            play()
        }
    }

    override var isFlipped: Bool { true }
    override var wantsUpdateLayer: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        for part in [turn, lower, upper] {
            part.bounds = CGRect(x: 0, y: 0, width: 96, height: 96)
            part.position = CGPoint(x: 48, y: 48)
        }
        for drop in [lower, upper] {
            drop.mask = CAShapeLayer()
            drop.startPoint = CGPoint(x: 13.0 / 96, y: 20.0 / 96)
            drop.endPoint = CGPoint(x: 60.0 / 96, y: 88.0 / 96)
            drop.locations = [0.1, 1]
        }
        // One drop is the other turned by half a circle, gradient and all.
        upper.transform = CATransform3DMakeRotation(.pi, 0, 0, 1)
        turn.addSublayer(lower)
        turn.addSublayer(upper)
        layer?.addSublayer(turn)
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    override func updateLayer() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (drop, tones, flat) in [(lower, Theme.logoLower, Theme.logoLowerFlat), (upper, Theme.logoUpper, Theme.logoUpperFlat)]
        {
            drop.colors = (isSmall ? [flat, flat] : tones).map { $0.cg(in: self) }
        }
        CATransaction.commit()
    }

    private var isSmall: Bool { bounds.width < 24 }

    override func setFrameSize(_ size: NSSize) {
        let wasSmall = isSmall
        super.setFrameSize(size)
        if isSmall != wasSmall { needsDisplay = true }
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        turn.position = CGPoint(x: bounds.midX, y: bounds.midY)
        let scale = min(bounds.width, bounds.height) / 96
        turn.transform = CATransform3DMakeScale(scale, scale, 1)
        for shape in [lower, upper].compactMap({ $0.mask as? CAShapeLayer }) {
            shape.path = isSmall ? Self.smallDrop : Self.drop
            // Drawn on 96 points and then scaled, so a larger logo needs more pixels.
            shape.contentsScale = (window?.backingScaleFactor ?? 2) * max(1, scale)
        }
        CATransaction.commit()
    }

    // MARK: Motion

    /// It plays once for each time the logo comes into view.
    private var isOwed = false

    override func viewDidMoveToWindow() {
        isOwed = true
        super.viewDidMoveToWindow()
    }

    override func viewDidUnhide() {
        isOwed = true
        super.viewDidUnhide()
    }

    private func stop() { for part in [turn, lower, upper] { part.removeAllAnimations() } }

    /// For tests.
    var isPlaying: Bool { turn.animationKeys()?.isEmpty == false }

    private func motionChanged() {
        isOwed = true
        play()
    }

    override func play() {
        guard isSeen else { return stop() }
        switch motion {
        case .still:
            stop()
        case .settle:
            guard isOwed else { return }
            isOwed = false
            stop()
            isReduced ? appear() : settle()
        }
    }

    private func appear() {
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fillMode = .backwards
        fade.fromValue = 0
        fade.duration = 0.3
        turn.add(fade, forKey: "appear")
    }

    /// The approved motion, the same numbers as design/logo/animation/selancar-settle.svg.
    private func settle() {
        appear()
        let glide = CAMediaTimingFunction(controlPoints: 0.77, 0, 0.175, 1)
        let rotation = CAKeyframeAnimation(keyPath: "transform.rotation.z")
        rotation.fillMode = .backwards
        rotation.values = [-42, -42, 4, 0].map { $0 * Double.pi / 180 }
        rotation.keyTimes = [0, 0.12, 0.72, 1]
        rotation.timingFunctions = [glide, glide, glide]
        rotation.duration = 1.8
        turn.add(rotation, forKey: "settle")
        for (drop, distance) in [(lower, CGPoint(x: -5, y: 5)), (upper, CGPoint(x: 5, y: -5))] {
            let position = CABasicAnimation(keyPath: "position")
            position.fillMode = .backwards
            position.fromValue = NSValue(point: CGPoint(x: 48 + distance.x, y: 48 + distance.y))
            let scale = CABasicAnimation(keyPath: "transform.scale")
            scale.fillMode = .backwards
            scale.fromValue = 0.86
            for animation in [position, scale] {
                animation.duration = 1.1
                animation.timingFunction = glide
                drop.add(animation, forKey: animation.keyPath)
            }
        }
    }

    // MARK: Shape

    /// The lower drop on a canvas of 96, from design/logo/final/mark/mark-color.svg.
    nonisolated(unsafe) static let drop = shape(
        from: CGPoint(x: 12.98, y: 19.74), foot: CGPoint(x: 48, y: 93), middle: CGPoint(x: 48, y: 54),
        tip: CGPoint(x: 16.53, y: 21.09), radii: [45, 19.5, 31.5, 2])
    /// The same with a wider gap for less than 24 points, from design/logo/final/small/mark-16.svg.
    nonisolated(unsafe) static let smallDrop = shape(
        from: CGPoint(x: 12.18, y: 20.76), foot: CGPoint(x: 48, y: 93), middle: CGPoint(x: 48, y: 54),
        tip: CGPoint(x: 16.5, y: 22.2), radii: [45, 19.5, 31.5, 2.4])

    nonisolated private static func shape(from start: CGPoint, foot: CGPoint, middle: CGPoint, tip: CGPoint, radii: [CGFloat])
        -> CGPath
    {
        let path = CGMutablePath()
        path.move(to: start)
        arc(path, to: foot, radius: radii[0], increasing: false)
        arc(path, to: middle, radius: radii[1], increasing: false)
        arc(path, to: tip, radius: radii[2], increasing: true)
        arc(path, to: start, radius: radii[3], increasing: false)
        path.closeSubpath()
        return path
    }

    /// The shorter way around a circle, as "A" in SVG draws it.
    nonisolated private static func arc(_ path: CGMutablePath, to end: CGPoint, radius: CGFloat, increasing: Bool) {
        let start = path.currentPoint
        let chord = CGVector(dx: end.x - start.x, dy: end.y - start.y)
        let length = hypot(chord.dx, chord.dy)
        let height = max(0, radius * radius - length * length / 4).squareRoot() * (increasing ? 1 : -1)
        let center = CGPoint(
            x: (start.x + end.x) / 2 - chord.dy / length * height, y: (start.y + end.y) / 2 + chord.dx / length * height)
        path.addArc(
            center: center, radius: radius, startAngle: atan2(start.y - center.y, start.x - center.x),
            endAngle: atan2(end.y - center.y, end.x - center.x), clockwise: !increasing)
    }
}

struct LogoView: NSViewRepresentable {
    var motion: LogoLayerView.Motion = .still
    @Environment(MotionSettings.self) private var settings

    func makeNSView(context: Context) -> LogoLayerView {
        let view = LogoLayerView()
        view.isReduced = settings.effects == .reduced
        view.motion = motion
        return view
    }

    func updateNSView(_ view: LogoLayerView, context: Context) {
        view.isReduced = settings.effects == .reduced
        view.motion = motion
    }
}
