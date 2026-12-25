import AppKit

/// A picture of a page on top of it.
final class SnapshotView: NSView {
    private var isFading = false
    private let still = NSView()

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        still.wantsLayer = true
        still.layer?.contentsGravity = .resize
        addSubview(still)
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    var hasPicture: Bool { !isHidden && still.layer?.contents != nil }

    override var isFlipped: Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// - Parameter size: When the picture is smaller than its view. It lies at the top left then.
    func show(_ image: CGImage, size: CGSize? = nil) {
        isFading = false
        layer?.removeAllAnimations()
        still.frame = CGRect(origin: .zero, size: size ?? bounds.size)
        still.layer?.contents = image
        isHidden = false
    }

    func fadeOut(over duration: Double = MotionToken.pageCrossfade, then done: @escaping () -> Void = {}) {
        guard !isHidden, !isFading else { return }
        isFading = true
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.isFading else { return }
                self.isHidden = true
                self.still.layer?.contents = nil
                self.layer?.removeAllAnimations()
                done()
            }
        }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1
        fade.toValue = 0
        fade.duration = duration
        fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
        fade.fillMode = .forwards
        fade.isRemovedOnCompletion = false
        layer?.add(fade, forKey: "fade")
        CATransaction.commit()
    }
}
