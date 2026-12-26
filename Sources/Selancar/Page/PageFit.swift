import AppKit
import SelancarEngine

/// A page takes another size, in one step and laid out once. What is read stays at its height. Until the page has drawn
/// itself anew, its old picture stays sharp where it is, and what is new beside it has the page's own color.
final class PageFit {
    private let content: NSView
    private var wanted: CGSize = .zero
    private var work: Task<Void, Never>?
    private let beside = NSView()
    private let resize: (any PageEngine, CGSize, CGImage?) -> Void
    /// The page is drawn at its size, or nobody waits for that any more.
    var didEnd: () -> Void = {}
    /// How long the page may take to say what is read. After that it gets its size without.
    private static let patience = Duration.milliseconds(25)
    /// The same for a picture of how it is now. Until then nothing of the page changes.
    private static let picturePatience = Duration.milliseconds(60)
    private var isDrawing = false

    /// - Parameter resize: Also gets how the page looked before, when that was wanted and there in time.
    init(in content: NSView, resize: @escaping (any PageEngine, CGSize, CGImage?) -> Void) {
        self.content = content
        self.resize = resize
        beside.wantsLayer = true
        beside.setAccessibilityElement(false)
        beside.setAccessibilityHidden(true)
    }

    /// The page has not drawn itself at its size yet.
    var isBusy: Bool { isWaiting || isDrawing }
    /// It does not even have it yet.
    var isWaiting: Bool { work != nil }

    /// Something else is shown now, or a size that has to be there at once.
    func stop() {
        work?.cancel()
        work = nil
        end()
    }

    private func end() {
        isDrawing = false
        beside.removeFromSuperview()
        didEnd()
    }

    /// The last size counts. One that was only wanted for a moment is never laid out.
    /// - Parameter keepsOld: Something slides over a part of the page that goes away, and its old picture is seen there.
    func change(_ page: any PageEngine, to size: CGSize, keepsOld: Bool = false) {
        wanted = size
        guard work == nil else { return }
        work = Task { [weak self] in
            let picture = keepsOld ? Task { await Self.picture(of: page) } : nil
            await Self.atMost(Self.patience) { await page.holdPlace() }
            let before = await picture?.value
            guard !Task.isCancelled, let self else { return }
            work = nil
            let old = page.view.frame.size
            if wanted != old { cover(old, of: page) }
            // Also without a change: it lets go of the place it holds.
            resize(page, wanted, before ?? nil)
            isDrawing = true
            let size = wanted
            Task { await page.keepPlace() }
            await page.didRenderCurrentSize()
            guard wanted == size, work == nil else { return }
            end()
        }
    }

    /// An engine may show white there until it has drawn.
    private func cover(_ old: CGSize, of page: any PageEngine) {
        guard let ground = page.ground, wanted.width > old.width, old.width > 0 else { return beside.removeFromSuperview() }
        beside.layer?.backgroundColor = ground.cgColor
        beside.frame = CGRect(x: old.width, y: 0, width: wanted.width - old.width, height: wanted.height)
        if beside.superview !== content { content.addSubview(beside, positioned: .above, relativeTo: page.view) }
    }

    private static func picture(of page: any PageEngine) async -> CGImage? {
        var picture: CGImage?
        await atMost(picturePatience) { picture = await page.snapshot() }
        return picture
    }

    private static func atMost(_ time: Duration, _ work: @escaping () async -> Void) async {
        await withCheckedContinuation { (waiting: CheckedContinuation<Void, Never>) in
            var isOver = false
            func end() {
                guard !isOver else { return }
                isOver = true
                waiting.resume()
            }
            Task {
                await work(); end()
            }
            Task {
                try? await Task.sleep(for: time); end()
            }
        }
    }
}

/// What is being read stays at the same height when the lines wrap anew.
extension PageEngine {
    fileprivate func holdPlace() async { _ = try? await (self as? any PageActions)?.run(Self.hold, [:]) }
    fileprivate func keepPlace() async { _ = try? await (self as? any PageActions)?.run(Self.keep, [:]) }

    /// Remembers a word in the upper part of the view, and what scrolls it. Not in what stands still, such as a header.
    private static var hold: String {
        """
        // The size changed again before the page had the last one. What was read then is still what is read.
        if (globalThis.selancarPlace && Date.now() - globalThis.selancarPlace.at < 600) return '';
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
          globalThis.selancarPlace = { at: Date.now(), range, scroller, top: range.getBoundingClientRect().top, width: innerWidth, height: innerHeight };
          return '';
        }
        return '';
        """
    }

    private static var keep: String {
        """
        const place = globalThis.selancarPlace, turn = globalThis.selancarTurn = (globalThis.selancarTurn ?? 0) + 1;
        if (!place) return '';
        for (let waits = 0; waits < 30 && innerWidth === place.width && innerHeight === place.height; waits++)
          await new Promise(done => setTimeout(done, 8));
        // A newer change goes on from here.
        if (turn !== globalThis.selancarTurn) return '';
        globalThis.selancarPlace = null;
        // The person may have scrolled meanwhile, and nothing else moved.
        if (innerWidth === place.width && innerHeight === place.height) return '';
        const by = place.range.getBoundingClientRect().top - place.top;
        if (Math.abs(by) >= 1) place.scroller.scrollBy({ top: by, behavior: 'instant' });
        return '';
        """
    }
}
