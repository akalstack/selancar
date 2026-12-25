import AppKit
import SelancarCore
import SelancarEngine
import SwiftUI

/// How far something is: one slim bar in the color of the text. Core Animation moves it, so nothing of the app runs while it
/// plays, and nothing at all while nobody sees it.
struct MediaBar: NSViewRepresentable {
    let position: PageMedia.Position
    /// Nil only shows it.
    var seek: ((Double) -> Void)?
    var holds: (Bool) -> Void = { _ in }
    var focused: (Bool) -> Void = { _ in }
    @Environment(\.palette) private var palette

    /// So high is what takes the pointer. The bar inside grows without moving anything around it.
    static let height: CGFloat = 16

    func makeNSView(context: Context) -> MediaBarView { MediaBarView() }

    func updateNSView(_ view: MediaBarView, context: Context) {
        (view.seek, view.holds, view.focused) = (seek, holds, focused)
        view.show(position)
        view.color()
    }
}

final class MediaBarView: SeenView {
    var seek: ((Double) -> Void)? { didSet { setAccessibilityElement(seek != nil) } }
    var holds: (Bool) -> Void = { _ in }
    var focused: (Bool) -> Void = { _ in }
    private var position = PageMedia.Position(seconds: 0, length: 1, rate: 0, told: .distantPast)
    private let rail = CALayer(), fill = CALayer()
    private var watch: PointerWatch?
    private var isPointedAt = false { didSet { place(over: MotionToken.fade) } }
    private var isFocused = false { didSet { place(over: MotionToken.fade) } }
    /// Where the hand holds it, from 0 to 1.
    private var held: Double?

    private static let slim: CGFloat = 4, grown: CGFloat = 8, line: CGFloat = 2
    static let step = 5.0

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        fill.anchorPoint = CGPoint(x: 0, y: 0.5)
        rail.anchorPoint = CGPoint(x: 0, y: 0.5)
        for layer in [rail, fill] { self.layer?.addSublayer(layer) }
        watch = PointerWatch(self) { [unowned self] in if seek != nil { isPointedAt = $0 } }
        setAccessibilityRole(.slider)
        setAccessibilityLabel(say("Position"))
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    override var isFlipped: Bool { true }

    func show(_ position: PageMedia.Position) {
        guard position != self.position else { return }
        self.position = position
        play()
    }

    func color() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        rail.backgroundColor = Theme.ink.opacity(0.18).cg(in: self)
        fill.backgroundColor = Theme.ink.opacity(Theme.presence(0.86)).cg(in: self)
        CATransaction.commit()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        color()
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        place(over: nil)
        play()
    }

    private var thickness: CGFloat { seek == nil ? Self.line : isPointedAt || isFocused || held != nil ? Self.grown : Self.slim }

    private func place(over duration: Double?) {
        CATransaction.begin()
        if let duration { CATransaction.setAnimationDuration(duration) } else { CATransaction.setDisableActions(true) }
        for layer in [rail, fill] {
            layer.position = CGPoint(x: 0, y: bounds.midY)
            layer.bounds.size.height = thickness
            layer.cornerRadius = thickness / 2
        }
        rail.bounds.size.width = bounds.width
        CATransaction.commit()
    }

    private func width(_ seconds: Double) -> CGFloat {
        bounds.width * CGFloat(position.length > 0 ? min(max(seconds / position.length, 0), 1) : 0)
    }

    override func play() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        fill.removeAnimation(forKey: "plays")
        if let held {
            fill.bounds.size.width = bounds.width * held
            return
        }
        let now = position.seconds(at: Date())
        fill.bounds.size.width = width(now)
        guard isSeen, position.rate > 0, now < position.length else { return }
        let plays = CABasicAnimation(keyPath: "bounds.size.width")
        plays.fromValue = width(now)
        plays.toValue = bounds.width
        plays.duration = (position.length - now) / position.rate
        plays.timingFunction = CAMediaTimingFunction(name: .linear)
        plays.fillMode = .forwards
        plays.isRemovedOnCompletion = false
        // A bar this slow needs few pictures.
        plays.preferredFrameRateRange = CAFrameRateRange(minimum: 4, maximum: 15, preferred: 10)
        fill.add(plays, forKey: "plays")
    }

    // MARK: The hand

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    private func hold(_ event: NSEvent) {
        held = min(max(convert(event.locationInWindow, from: nil).x / max(bounds.width, 1), 0), 1)
        play()
    }

    override func mouseDown(with event: NSEvent) {
        guard seek != nil else { return super.mouseDown(with: event) }
        holds(true)
        hold(event)
        place(over: MotionToken.fade)
    }

    override func mouseDragged(with event: NSEvent) { if held != nil { hold(event) } }

    override func mouseUp(with event: NSEvent) {
        guard let held else { return }
        self.held = nil
        go(to: held * position.length)
        place(over: MotionToken.fade)
        holds(false)
    }

    /// It stands there at once. The page says later where it really is.
    private func go(to seconds: Double) {
        let seconds = min(max(seconds, 0), position.length)
        position.seconds = seconds
        position.told = Date()
        play()
        seek?(seconds)
    }

    private func step(_ seconds: Double) { go(to: position.seconds(at: Date()) + seconds) }

    // MARK: The keyboard and VoiceOver

    override var acceptsFirstResponder: Bool { seek != nil }
    override var canBecomeKeyView: Bool { seek != nil && !isHiddenOrHasHiddenAncestor }
    override func becomeFirstResponder() -> Bool {
        isFocused = KeyboardRing.shared.isShown
        focused(isFocused)
        return true
    }
    override func resignFirstResponder() -> Bool {
        isFocused = false
        focused(false)
        return true
    }

    override func keyDown(with event: NSEvent) {
        switch event.specialKey {
        case .leftArrow: step(-Self.step)
        case .rightArrow: step(Self.step)
        default: super.keyDown(with: event)
        }
    }

    override func accessibilityValue() -> Any? {
        say("\(MediaColor.time(position.seconds(at: Date()))) of \(MediaColor.time(position.length))")
    }
    override func accessibilityPerformIncrement() -> Bool { step(Self.step); return true }
    override func accessibilityPerformDecrement() -> Bool { step(-Self.step); return true }
}

/// Three small bars that move while something is heard. With Reduce Motion they stand still.
struct SoundBars: NSViewRepresentable {
    let isMoving: Bool
    var color: ThemeColor = Theme.symbol
    @Environment(\.palette) private var palette
    @Environment(MotionSettings.self) private var motion

    static let size = CGSize(width: 12, height: 11)

    func makeNSView(context: Context) -> SoundBarsView { SoundBarsView(frame: CGRect(origin: .zero, size: Self.size)) }
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: SoundBarsView, context: Context) -> CGSize? { Self.size }

    func updateNSView(_ view: SoundBarsView, context: Context) {
        view.color = color
        view.moves = isMoving && motion.effects != .reduced
        view.paint()
    }
}

final class SoundBarsView: SeenView {
    var color = Theme.symbol
    var moves = false { didSet { if moves != oldValue { play() } } }
    private let bars = (0..<3).map { _ in CALayer() }
    private static let rests: [CGFloat] = [0.5, 0.9, 0.65]
    private static let turns = [0.52, 0.42, 0.61]

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        for (index, bar) in bars.enumerated() {
            // From the bottom up.
            bar.anchorPoint = CGPoint(x: 0.5, y: 0)
            bar.bounds = CGRect(x: 0, y: 0, width: 2, height: SoundBars.size.height)
            bar.position = CGPoint(x: 2 + CGFloat(index) * 4, y: 0)
            bar.cornerRadius = 1
            bar.transform = CATransform3DMakeScale(1, Self.rests[index], 1)
            layer?.addSublayer(bar)
        }
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func paint() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for bar in bars { bar.backgroundColor = color.cg(in: self) }
        CATransaction.commit()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        paint()
    }

    var isMoving: Bool { bars[0].animation(forKey: "sounds") != nil }

    override func play() {
        guard moves && isSeen else { return bars.forEach { $0.removeAnimation(forKey: "sounds") } }
        guard !isMoving else { return }
        for (index, bar) in bars.enumerated() {
            let sounds = CABasicAnimation(keyPath: "transform.scale.y")
            sounds.fromValue = 0.3
            sounds.toValue = 1
            sounds.duration = Self.turns[index]
            sounds.autoreverses = true
            sounds.repeatCount = .infinity
            sounds.timeOffset = Self.turns[index] * Double(index) / 2
            sounds.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            sounds.preferredFrameRateRange = CAFrameRateRange(minimum: 10, maximum: 30, preferred: 24)
            bar.add(sounds, forKey: "sounds")
        }
    }
}
