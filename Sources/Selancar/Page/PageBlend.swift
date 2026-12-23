import AppKit
import SelancarEngine

/// A page takes another size. It is laid out once, at the size where the movement ends, below a picture of how it was.
/// Once it is drawn there, the picture gives way to it while the edges are still on their way.
///
/// Every change has pictures of its own, so a movement that turns around goes on from what can be seen.
final class PageBlend {
    private let content: NSView
    /// The size that is wanted last. Those in between are never laid out when they come quicker than the page can draw.
    private var wanted: CGSize = .zero
    private var work: Task<Void, Never>?
    private var pictures: [SnapshotView] = []
    private let resize: (any PageEngine, CGSize) -> Void

    init(in content: NSView, resize: @escaping (any PageEngine, CGSize) -> Void) {
        self.content = content
        self.resize = resize
    }

    var isBusy: Bool { work != nil || !pictures.isEmpty }

    /// Something else is shown now, or a size that has to be there at once.
    func stop() {
        work?.cancel()
        work = nil
        pictures.forEach { $0.removeFromSuperview() }
        pictures = []
    }

    func change(_ page: any PageEngine, to size: CGSize, over duration: Double) {
        wanted = size
        guard work == nil else { return }
        work = Task { [weak self] in
            while !Task.isCancelled, let self, wanted != page.view.frame.size { await step(page, over: duration) }
            if !Task.isCancelled { self?.work = nil }
        }
    }

    private func step(_ page: any PageEngine, over duration: Double) async {
        // Asked side by side, because the edges move already.
        let activity = Task { await page.activity().isPlayingMedia }, hold = Task { await page.holdPlace() }
        let image = await page.snapshot()
        let plays = await activity.value
        await hold.value
        // It may have turned around meanwhile, and then nothing has to change.
        guard !Task.isCancelled, wanted != page.view.frame.size else { return }
        let old = CGRect(origin: .zero, size: page.view.frame.size)
        // A film goes on. A still picture of it on top would be seen twice.
        guard let image, !plays, old.width > 0 else {
            resize(page, wanted)
            return await page.keepPlace()
        }
        // One above, which fades, below those that already do. One below the page, for what the page does no longer reach
        // while the edge is on its way.
        let (above, below) = (SnapshotView(frame: old), SnapshotView(frame: old))
        content.addSubview(above, positioned: .below, relativeTo: pictures.first { $0.isAbove } ?? content.subviews.last)
        if pictures.isEmpty { content.addSubview(above, positioned: .above, relativeTo: page.view) }
        content.addSubview(below, positioned: .below, relativeTo: page.view)
        above.isAbove = true
        below.show(image)
        // Over all of the later size, or the words that are new there would stand beside the old ones at once.
        if let ground = page.ground {
            above.setFrameSize(old.union(CGRect(origin: .zero, size: wanted)).size)
            above.layer?.backgroundColor = ground.cgColor
        }
        above.show(image, size: old.size)
        pictures.insert(above, at: 0)
        pictures.append(below)
        resize(page, wanted)
        await page.keepPlace()
        await page.didRenderCurrentSize()
        guard !Task.isCancelled else { return }
        above.fadeOut(over: duration) { [weak self] in self?.remove([above]) }
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(0.6))
            self?.remove([below])
        }
    }

    private func remove(_ old: [SnapshotView]) {
        old.forEach { $0.removeFromSuperview() }
        pictures.removeAll { picture in old.contains { $0 === picture } }
    }
}

/// What is being read stays at the same height when the lines wrap anew.
extension PageEngine {
    fileprivate func holdPlace() async { _ = try? await (self as? any PageActions)?.run(Self.hold, [:]) }
    fileprivate func keepPlace() async { _ = try? await (self as? any PageActions)?.run(Self.keep, [:]) }

    /// Remembers a word in the upper part of the view, and what scrolls it. Not in what stands still, such as a header.
    private static var hold: String {
        """
        globalThis.selancarPlace = null;
        for (const part of [0.25, 0.35, 0.15, 0.5, 0.65]) {
          const range = document.caretRangeFromPoint(innerWidth / 2, innerHeight * part);
          if (!range || range.startContainer.nodeType !== Node.TEXT_NODE) continue;
          let scroller = null, stands = false;
          for (let at = range.startContainer.parentElement; at; at = at.parentElement) {
            const style = getComputedStyle(at);
            if (style.position === 'fixed' || style.position === 'sticky') { stands = true; break; }
            if (!scroller && at.scrollHeight > at.clientHeight + 1 && /auto|scroll/.test(style.overflowY)) scroller = at;
          }
          if (stands) continue;
          scroller ??= document.scrollingElement;
          // At its beginning a page stays at its beginning.
          if (!scroller || scroller.scrollTop < 1) return '';
          globalThis.selancarPlace = { range, scroller, top: range.getBoundingClientRect().top, width: innerWidth, height: innerHeight };
          return '';
        }
        return '';
        """
    }

    private static var keep: String {
        """
        const place = globalThis.selancarPlace;
        globalThis.selancarPlace = null;
        if (!place) return '';
        for (let waits = 0; waits < 30 && innerWidth === place.width && innerHeight === place.height; waits++)
          await new Promise(done => setTimeout(done, 8));
        const by = place.range.getBoundingClientRect().top - place.top;
        if (Math.abs(by) >= 1) place.scroller.scrollBy({ top: by, behavior: 'instant' });
        return '';
        """
    }
}

/// A picture of a page on top of it or below it.
final class SnapshotView: NSView {
    fileprivate var isAbove = false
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
