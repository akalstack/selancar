import SelancarCore
import SelancarEngine
import SwiftUI

/// The part of the window that shows the web page. AppKit, because every engine draws in an NSView.
struct PageHost: NSViewRepresentable {
    let page: (any PageEngine)?
    /// Where the page area stops when the current animation ends.
    let restingSize: CGSize
    let crossfades: Bool

    func makeNSView(context: Context) -> PageHostView { PageHostView() }

    func updateNSView(_ view: PageHostView, context: Context) {
        view.crossfades = crossfades
        view.restingSize = restingSize
        view.show(page)
        view.layOutPage()
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: PageHostView, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions()
    }
}

/// Clips the page while the area around it moves. SwiftUI changes this view's size on every frame,
/// the page inside keeps its own. See `PageSizing` for when the page is laid out.
final class PageHostView: NSView {
    var crossfades = true
    var restingSize: CGSize = .zero
    private(set) var page: (any PageEngine)?
    private var sizing = PageSizing()
    private let cover = SnapshotView()
    /// Goes up with every new size or page, so late snapshot work can tell that it is outdated.
    private var generation = 0
    /// How often a page got a new size. Read by the measurements.
    private(set) static var layoutCount = 0

    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = Theme.pageRadius
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
        cover.isHidden = true
        addSubview(cover)
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    func show(_ next: (any PageEngine)?) {
        guard next !== page else { return }
        let previous = page
        page = next
        generation += 1
        cover.isHidden = true
        if let view = next?.view {
            view.autoresizingMask = []
            view.setFrameOrigin(.zero)
            setPageSize(sizing.size)
            view.isHidden = false
            addSubview(view, positioned: .below, relativeTo: cover)
        }
        previous?.view.isHidden = true
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        MotionProbe.record("page.width", newSize.width)
        layOutPage()
    }

    func layOutPage() {
        guard restingSize != .zero, bounds.size != .zero else { return }
        let step = sizing.update(
            visible: bounds.size, target: restingSize, isWindowResizing: window?.inLiveResize ?? false)
        switch step {
        case .keep:
            break
        case .resize(let size):
            generation += 1
            cover.isHidden = true
            setPageSize(size)
        case .settle(let size):
            generation += 1
            if crossfades, let page { settle(page, at: size, generation: generation) } else { setPageSize(size) }
        }
    }

    private func setPageSize(_ size: CGSize) {
        guard let view = page?.view, view.frame.size != size, size != .zero else { return }
        view.setFrameSize(size)
        Self.layoutCount += 1
    }

    /// Covers the page with a picture of itself, changes the size underneath, then fades the picture.
    private func settle(_ page: any PageEngine, at size: CGSize, generation: Int) {
        var isDone = false
        func resize(covering image: CGImage?) {
            guard !isDone, generation == self.generation else { return }
            isDone = true
            if let image {
                cover.frame = CGRect(origin: .zero, size: page.view.frame.size)
                cover.show(image)
            }
            setPageSize(size)
        }
        Task {
            let image = await page.snapshot()
            resize(covering: image)
            guard image != nil else { return }
            await page.didRenderCurrentSize()
            if generation == self.generation { cover.fadeOut() }
        }
        // A busy page must not keep the old size, or its picture, for long.
        Task {
            try? await Task.sleep(for: .milliseconds(250))
            resize(covering: nil)
            try? await Task.sleep(for: .milliseconds(350))
            if generation == self.generation { cover.fadeOut() }
        }
    }
}

private final class SnapshotView: NSView {
    private var isFading = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.contentsGravity = .resize
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func show(_ image: CGImage) {
        isFading = false
        layer?.removeAllAnimations()
        layer?.contents = image
        isHidden = false
    }

    func fadeOut() {
        guard !isHidden, !isFading else { return }
        isFading = true
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.isFading else { return }
                self.isHidden = true
                self.layer?.contents = nil
                self.layer?.removeAllAnimations()
            }
        }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1
        fade.toValue = 0
        fade.duration = MotionToken.pageCrossfade
        fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
        fade.fillMode = .forwards
        fade.isRemovedOnCompletion = false
        layer?.add(fade, forKey: "fade")
        CATransaction.commit()
    }
}
