import AppKit
import SelancarCore
import SwiftUI

/// The picture of a feature on the new tab, drawn for Selancar in parts that Core Animation moves by itself.
///
/// All four are made the same way, on 48 by 48 points: a soft shape in the accent color behind, a light card with a small
/// shadow in front, quiet lines, and one thing in the full accent color. That one is what moves.
final class FeaturePictureView: NSView {
    static let side: CGFloat = 48
    /// One movement, there and back in its first look.
    static let duration = 0.5
    /// From wherever it is to its first look, when the pointer leaves early.
    private static let back = 0.16

    let feature: StartFeature
    /// The pointer or the keyboard is on it.
    var isLit = false {
        didSet {
            guard isLit != oldValue else { return }
            if isLit { play() } else { settle() }
        }
    }
    var isStill = false { didSet { if isStill, !oldValue { stop() } } }

    private let canvas = CALayer()
    private var paints: [(FeaturePictureView) -> Void] = []
    private var moves: [(layer: CALayer, animation: CAKeyframeAnimation)] = []

    override var isFlipped: Bool { true }
    override var wantsUpdateLayer: Bool { true }

    init(_ feature: StartFeature) {
        self.feature = feature
        super.init(frame: CGRect(x: 0, y: 0, width: Self.side, height: Self.side))
        wantsLayer = true
        canvas.bounds = bounds
        layer?.addSublayer(canvas)
        switch feature {
        case .skills: drawSkills()
        case .routines: drawRoutines()
        case .tasks: drawTasks()
        case .gallery: drawGallery()
        }
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func updateLayer() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for paint in paints { paint(self) }
        CATransaction.commit()
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let scale = min(bounds.width, bounds.height) / Self.side
        canvas.position = CGPoint(x: bounds.midX, y: bounds.midY)
        canvas.transform = CATransform3DMakeScale(scale, scale, 1)
        func sharpen(_ layer: CALayer) {
            layer.contentsScale = (window?.backingScaleFactor ?? 2) * max(1, scale)
            layer.sublayers?.forEach(sharpen)
        }
        sharpen(canvas)
        CATransaction.commit()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        needsLayout = true
        if window == nil { stop() }
    }

    override func viewDidHide() {
        super.viewDidHide()
        stop()
    }

    // MARK: Moving

    private var mayMove: Bool {
        !isStill && !isHiddenOrHasHiddenAncestor && IdleMotion.isAllowed(in: window)
    }

    /// For tests.
    var isPlaying: Bool { moves.contains { $0.layer.animation(forKey: Self.playing + ($0.animation.keyPath ?? "")) != nil } }
    private static let playing = "play."

    private func play() {
        guard mayMove else { return }
        for (layer, animation) in moves {
            layer.removeAllAnimations()
            layer.add(animation, forKey: Self.playing + (animation.keyPath ?? ""))
        }
    }

    private func settle() {
        guard isPlaying else { return }
        for (layer, animation) in moves {
            guard let path = animation.keyPath, let now = layer.presentation()?.value(forKeyPath: path) else { continue }
            layer.removeAnimation(forKey: Self.playing + path)
            let back = CABasicAnimation(keyPath: path)
            back.fromValue = now
            back.toValue = layer.value(forKeyPath: path)
            back.duration = Self.back
            back.timingFunction = CAMediaTimingFunction(name: .easeOut)
            layer.add(back, forKey: "back." + path)
        }
    }

    private func stop() { for (layer, _) in moves { layer.removeAllAnimations() } }

    /// - Parameter values: They begin and end with what the part looks like at rest.
    private func move(_ layer: CALayer, _ path: String, _ values: [Double], at times: [Double], gently: Bool = true) {
        let animation = CAKeyframeAnimation(keyPath: path)
        animation.values = values
        animation.keyTimes = times.map { NSNumber(value: $0) }
        animation.duration = Self.duration
        if gently {
            animation.timingFunctions = values.dropFirst().map { _ in CAMediaTimingFunction(name: .easeInEaseOut) }
        }
        moves.append((layer, animation))
    }

    // MARK: Parts

    /// It turns and moves around its own middle.
    @discardableResult
    private func card(
        _ frame: CGRect, radius: CGFloat, _ ink: ThemeColor, isRaised: Bool = false, in parent: CALayer? = nil
    ) -> CAShapeLayer {
        let card = CAShapeLayer()
        card.frame = frame
        (parent ?? canvas).addSublayer(card)
        paints.append { [unowned card] view in
            // As round as the theme wants it.
            let radius = min(view.liveColors.style.radius(radius), min(frame.width, frame.height) / 2)
            let path = CGPath(
                roundedRect: CGRect(origin: .zero, size: frame.size), cornerWidth: radius, cornerHeight: radius, transform: nil)
            card.path = path
            card.fillColor = ink.cg(in: view)
            guard isRaised else { return }
            card.strokeColor = Theme.hairline.cg(in: view)
            card.lineWidth = 1
            card.shadowPath = path
            card.shadowColor = Theme.shadow.cg(in: view)
            card.shadowOpacity = 0.2
            card.shadowRadius = 2.5
            card.shadowOffset = CGSize(width: 0, height: 1.5)
        }
        return card
    }

    @discardableResult
    private func line(
        _ path: CGPath, width: CGFloat, _ ink: ThemeColor, isFilled: Bool = false, in parent: CALayer? = nil
    ) -> CAShapeLayer {
        let line = CAShapeLayer()
        line.frame = parent?.bounds ?? canvas.bounds
        line.path = path
        line.lineWidth = width
        line.lineCap = .round
        line.lineJoin = .round
        (parent ?? canvas).addSublayer(line)
        paints.append { [unowned line] view in
            line.fillColor = isFilled ? ink.cg(in: view) : nil
            line.strokeColor = isFilled ? nil : ink.cg(in: view)
        }
        return line
    }

    private func path(_ points: CGPoint...) -> CGPath {
        let path = CGMutablePath()
        path.addLines(between: points)
        return path
    }

    private static let behind = Theme.accent.opacity(0.26)
    private static let words = Theme.quiet.opacity(0.5)

    // MARK: Drawings

    /// A card where something is typed after a slash. The line for typing blinks.
    private func drawSkills() {
        let back = card(CGRect(x: 11, y: 7, width: 30, height: 24), radius: 7, Self.behind)
        back.setAffineTransform(CGAffineTransform(rotationAngle: .pi / 22))
        let front = card(CGRect(x: 5, y: 14, width: 37, height: 26), radius: 8, Theme.input, isRaised: true)
        line(path(CGPoint(x: 9, y: 18), CGPoint(x: 13, y: 8)), width: 2.4, Theme.accent, in: front)
        line(path(CGPoint(x: 17.5, y: 13), CGPoint(x: 23, y: 13)), width: 2.6, Self.words, in: front)
        let typing = line(path(CGPoint(x: 28, y: 8), CGPoint(x: 28, y: 18)), width: 2.2, Theme.accent, in: front)
        move(typing, "opacity", [1, 0, 0, 1], at: [0, 0.3, 0.6, 1])
    }

    /// A clock with two arrows around it, which go on to each other's place. That looks the same as before.
    private func drawRoutines() {
        card(CGRect(x: 6, y: 6, width: 36, height: 36), radius: 18, Self.behind).opacity = 0.7
        card(CGRect(x: 13, y: 13, width: 22, height: 22), radius: 11, Theme.input, isRaised: true)
        line(path(CGPoint(x: 24, y: 18.5), CGPoint(x: 24, y: 24), CGPoint(x: 27.5, y: 26)), width: 2.2, Theme.quiet)
        let around = CALayer()
        around.frame = canvas.bounds
        canvas.addSublayer(around)
        let arrows = CGMutablePath(), middle = CGPoint(x: 24, y: 24), radius: CGFloat = 16
        func point(_ angle: CGFloat) -> CGPoint {
            CGPoint(x: middle.x + cos(angle) * radius, y: middle.y + sin(angle) * radius)
        }
        for turn in [0, CGFloat.pi] {
            let start = turn - 1.15, end = turn + 0.85
            arrows.move(to: point(start))
            arrows.addArc(center: middle, radius: radius, startAngle: start, endAngle: end, clockwise: false)
            // It ends where the arc does and points along it.
            let tip = point(end), along = end + .pi / 2
            for side in [along + .pi * 0.8, along - .pi * 0.8] {
                arrows.move(to: tip)
                arrows.addLine(to: CGPoint(x: tip.x + cos(side) * 5, y: tip.y + sin(side) * 5))
            }
        }
        line(arrows, width: 2.4, Theme.accent, in: around)
        move(around, "transform.rotation.z", [0, .pi], at: [0, 1])
    }

    /// A list with one thing done. Its tick is drawn again.
    private func drawTasks() {
        let back = card(CGRect(x: 13, y: 6, width: 28, height: 34), radius: 7, Self.behind)
        back.setAffineTransform(CGAffineTransform(rotationAngle: .pi / 20))
        let front = card(CGRect(x: 7, y: 8, width: 30, height: 35), radius: 8, Theme.input, isRaised: true)
        for y in [CGFloat(10.5), 24.5] {
            let isDone = y < 12, circle = CGRect(x: 5, y: y - 4.5, width: 9, height: 9)
            if isDone {
                line(CGPath(ellipseIn: circle, transform: nil), width: 0, Theme.accent, isFilled: true, in: front)
            } else {
                line(CGPath(ellipseIn: circle.insetBy(dx: 0.8, dy: 0.8), transform: nil), width: 1.6, Self.words, in: front)
            }
            line(path(CGPoint(x: 18.5, y: y), CGPoint(x: isDone ? 25 : 23, y: y)), width: 2.6, Self.words, in: front)
        }
        let tick = line(
            path(CGPoint(x: 7.4, y: 10.7), CGPoint(x: 9, y: 12.3), CGPoint(x: 11.7, y: 8.9)), width: 1.6, Theme.onAccent,
            in: front)
        move(tick, "strokeEnd", [1, 0, 0, 1], at: [0, 0.2, 0.35, 1])
    }

    /// Three pictures in a hand of cards. They spread a little.
    private func drawGallery() {
        let frame = CGRect(x: 12, y: 11, width: 24, height: 28)
        for (index, turn) in [-0.2, 0.2].enumerated() {
            let picture = card(frame, radius: 6, index == 0 ? Self.behind : Theme.accent.opacity(0.45))
            // Around a point below, as cards in a hand.
            picture.anchorPoint = CGPoint(x: 0.5, y: 1.15)
            picture.position = CGPoint(x: frame.midX, y: frame.minY + frame.height * 1.15)
            picture.setValue(turn, forKeyPath: "transform.rotation.z")
            move(picture, "transform.rotation.z", [turn, turn * 1.75, turn], at: [0, 0.5, 1])
        }
        let front = card(frame, radius: 6, Theme.input, isRaised: true)
        line(
            CGPath(ellipseIn: CGRect(x: 14.5, y: 5, width: 5, height: 5), transform: nil), width: 0, Theme.accent,
            isFilled: true, in: front)
        let hills = CGMutablePath()
        hills.addLines(between: [
            CGPoint(x: 4, y: 22), CGPoint(x: 9.5, y: 14), CGPoint(x: 13, y: 18.5), CGPoint(x: 15.5, y: 15.8),
            CGPoint(x: 20, y: 22),
        ])
        hills.closeSubpath()
        line(hills, width: 0, Self.words, isFilled: true, in: front)
    }
}

/// The picture, or the symbol of the theme's own set in its place.
struct FeaturePicture: View {
    let feature: StartFeature
    var side = FeaturePictureView.side
    var isLit = false
    /// Nothing in it moves, whatever is on it. What moves ends at once.
    var isStill = false
    @Environment(\.style) private var style

    var body: some View {
        Group {
            if style.icons == .standard {
                Drawing(feature: feature, isLit: isLit, isStill: isStill)
            } else {
                Sign(feature.symbol).font(.system(size: side * 0.5)).foregroundStyle(Theme.symbol)
            }
        }
        .frame(width: side, height: side)
        .accessibilityHidden(true)
    }

    private struct Drawing: NSViewRepresentable {
        let feature: StartFeature
        let isLit: Bool
        let isStill: Bool
        @Environment(MotionSettings.self) private var motion

        func makeNSView(context: Context) -> FeaturePictureView { FeaturePictureView(feature) }

        func updateNSView(_ view: FeaturePictureView, context: Context) {
            view.isStill = isStill || motion.effects != .full
            view.isLit = isLit
        }
    }
}
