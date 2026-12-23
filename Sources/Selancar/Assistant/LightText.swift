import AppKit
import SwiftUI

/// Words with a soft light that passes slowly over them: something is going on. The words themselves never get paler than
/// quiet text, the light only makes them stronger. Core Animation moves it, so it costs the app nothing.
struct LightText: NSViewRepresentable {
    let words: String
    /// How long it has taken so far. It counts without a new fade.
    var time = ""
    var isLit = true
    @Environment(MotionSettings.self) private var motion

    func makeNSView(context: Context) -> LightTextView { LightTextView() }

    func updateNSView(_ view: LightTextView, context: Context) {
        view.show(words, time: time)
        view.isLit = isLit && motion.effects != .reduced
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: LightTextView, context: Context) -> CGSize? {
        let natural = nsView.naturalSize
        return CGSize(width: min(natural.width, proposal.width ?? natural.width), height: natural.height)
    }
}

final class LightTextView: NSView {
    private static let font = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .regular)
    private static let lightWidth: CGFloat = 120

    private let quiet = CALayer()
    private let strong = CALayer()
    private let light = CAGradientLayer()
    private(set) var words = ""
    private var time = ""
    private var drawnSize = CGSize.zero
    var isLit = false { didSet { if isLit != oldValue { play() } } }

    private(set) var naturalSize = CGSize.zero

    override var isFlipped: Bool { true }
    override var wantsUpdateLayer: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        light.startPoint = CGPoint(x: 0, y: 0.5)
        light.endPoint = CGPoint(x: 1, y: 0.5)
        light.colors = [NSColor.clear.cgColor, NSColor.black.cgColor, NSColor.clear.cgColor]
        strong.mask = light
        layer?.addSublayer(quiet)
        layer?.addSublayer(strong)
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    func show(_ words: String, time: String) {
        guard words != self.words || time != self.time else { return }
        if words != self.words, !self.words.isEmpty, window != nil {
            // The words change where they stand.
            let fade = CATransition()
            fade.fillMode = .backwards
            fade.type = .fade
            fade.duration = MotionToken.fade
            quiet.add(fade, forKey: "words")
        }
        self.words = words
        self.time = time
        let size = (words + time as NSString).size(withAttributes: [.font: Self.font])
        naturalSize = CGSize(width: ceil(size.width), height: ceil(size.height))
        needsDisplay = true
    }

    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        if size != drawnSize { needsDisplay = true }
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        needsDisplay = true
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func updateLayer() {
        let scale = window?.backingScaleFactor ?? 2
        let isNewSize = drawnSize != bounds.size
        drawnSize = bounds.size
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (layer, color) in [(quiet, Theme.quiet), (strong, Theme.ink)] {
            layer.frame = bounds
            layer.contentsScale = scale
            layer.contents = picture(NSColor(color), scale)
        }
        light.bounds = CGRect(x: 0, y: 0, width: Self.lightWidth, height: bounds.height)
        light.position = CGPoint(x: -Self.lightWidth / 2, y: bounds.midY)
        CATransaction.commit()
        if isNewSize { play() }
    }

    private func picture(_ color: NSColor, _ scale: CGFloat) -> CGImage? {
        let width = Int((bounds.width * scale).rounded(.up)), height = Int((bounds.height * scale).rounded(.up))
        guard width > 0, height > 0,
            let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: window?.colorSpace?.cgColorSpace ?? CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return nil }
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: scale, y: -scale)
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
        (words + time as NSString).draw(
            in: bounds, withAttributes: [.font: Self.font, .foregroundColor: color, .paragraphStyle: style])
        NSGraphicsContext.restoreGraphicsState()
        return context.makeImage()
    }

    // MARK: The light

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        play()
    }
    override func viewDidHide() {
        super.viewDidHide()
        play()
    }
    override func viewDidUnhide() {
        super.viewDidUnhide()
        play()
    }

    /// For tests, and for the rule that only one thing moves for each task.
    var isMoving: Bool { light.animation(forKey: "light") != nil }

    private func play() {
        light.removeAnimation(forKey: "light")
        guard isLit, window != nil, !isHiddenOrHasHiddenAncestor, bounds.width > 0 else { return }
        let start = -Self.lightWidth / 2, end = bounds.width + Self.lightWidth / 2
        let pass = CAKeyframeAnimation(keyPath: "position.x")
        pass.fillMode = .backwards
        // Over the words, and then a moment of rest.
        pass.values = [start, end, end]
        pass.keyTimes = [0, 0.7, 1]
        pass.timingFunctions = [CAMediaTimingFunction(controlPoints: 0.4, 0, 0.6, 1), CAMediaTimingFunction(name: .linear)]
        pass.duration = 2.4
        pass.repeatCount = .infinity
        pass.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
        light.add(pass, forKey: "light")
    }
}
