import AppKit
import SwiftUI

/// Keeps the newest line of a transcript in view for as long as the person is there, also when the text outgrows the
/// window or the window changes size. The scroll position changes at once, and the layer glides there, so lines do
/// not jump up by a step. SwiftUI's own anchor lets go of a chat that begins shorter than the window. It does nothing while the person scrolls or reads further up.
struct SmoothFollow: NSViewRepresentable {
    let spring: LayerSpring?
    /// While steps open or close, they stay where they are.
    let isHeld: Bool

    func makeNSView(context: Context) -> FollowerView { FollowerView() }
    func updateNSView(_ view: FollowerView, context: Context) {
        view.spring = spring
        view.isHeld = isHeld
    }

    final class FollowerView: NSView {
        var spring: LayerSpring?
        var isHeld = false
        private var offset: CGFloat = 0
        private var size = CGSize.zero
        private var isScrolling = false
        private var isAtEnd = true
        private var startedAt = 0.0

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            let center = NotificationCenter.default
            center.removeObserver(self)
            guard window != nil, let scroll = enclosingScrollView, let document = scroll.documentView else { return }
            let clip = scroll.contentView
            clip.postsBoundsChangedNotifications = true
            clip.postsFrameChangedNotifications = true
            document.postsFrameChangedNotifications = true
            offset = clip.bounds.minY
            size = clip.bounds.size
            startedAt = CACurrentMediaTime()
            center.addObserver(self, selector: #selector(moved), name: NSView.boundsDidChangeNotification, object: clip)
            center.addObserver(self, selector: #selector(grew), name: NSView.frameDidChangeNotification, object: document)
            center.addObserver(self, selector: #selector(grew), name: NSView.frameDidChangeNotification, object: clip)
            center.addObserver(
                self, selector: #selector(began), name: NSScrollView.willStartLiveScrollNotification, object: scroll)
            center.addObserver(self, selector: #selector(ended), name: NSScrollView.didEndLiveScrollNotification, object: scroll)
        }

        @objc private func began() {
            isScrolling = true
            enclosingScrollView?.documentView?.stopMoving()
        }

        @objc private func ended() { isScrolling = false }

        @objc private func grew() {
            if isAtEnd, !isHeld, !isScrolling { goToEnd() }
        }

        private func goToEnd() {
            guard let scroll = enclosingScrollView, let document = scroll.documentView else { return }
            let clip = scroll.contentView
            let end = document.isFlipped ? max(0, document.frame.height - clip.bounds.height) : 0
            guard abs(clip.bounds.minY - end) > 0.5 else { return }
            clip.scroll(to: CGPoint(x: clip.bounds.minX, y: end))
            scroll.reflectScrolledClipView(clip)
        }

        @objc private func moved() {
            guard let scroll = enclosingScrollView, let document = scroll.documentView else { return }
            let bounds = scroll.contentView.bounds
            let step = bounds.minY - offset
            let isSameSize = bounds.size == size
            offset = bounds.minY
            size = bounds.size
            guard isSameSize else {
                if isAtEnd { goToEnd() }
                return
            }
            isAtEnd = document.isFlipped ? document.frame.height - bounds.maxY < 24 : bounds.minY < 24
            // A chat that was just opened is simply there, and so is one whose window changes size.
            guard let spring, step > 0.5, !isScrolling, CACurrentMediaTime() - startedAt > 0.3,
                NSApp.currentEvent?.type != .scrollWheel
            else { return }
            document.glide(from: min(step, bounds.height / 2) * (document.superview?.isFlipped == true ? 1 : -1), with: spring)
        }
    }
}
