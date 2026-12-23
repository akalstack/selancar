import AppKit
import SwiftUI

extension View {
    /// A thin scroll bar over the content, also where the Mac always shows scroll bars. In a small window a wide one would
    /// push the fields away from the edge they share with the buttons below.
    func slimScrollBar() -> some View { background(SlimScrollBar()) }
}

private struct SlimScrollBar: NSViewRepresentable {
    func makeNSView(context: Context) -> Finder { Finder() }
    func updateNSView(_ view: Finder, context: Context) { view.needsLayout = true }

    /// SwiftUI has no way to say this, so it looks for the scroll view that lies at its own place.
    final class Finder: NSView {
        private var watch: NSKeyValueObservation?
        private weak var found: NSScrollView?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func layout() {
            super.layout()
            Task { [weak self] in self?.look() }
        }

        private func look() {
            guard found?.window == nil, window != nil else { return }
            let place = convert(bounds, to: nil)
            var parent = superview
            while let view = parent {
                if let scroll = Self.scrollView(in: view, at: place) {
                    found = scroll
                    scroll.scrollerStyle = .overlay
                    // macOS sets it back when a mouse is connected.
                    watch = scroll.observe(\.scrollerStyle) { scroll, _ in
                        MainActor.assumeIsolated { if scroll.scrollerStyle != .overlay { scroll.scrollerStyle = .overlay } }
                    }
                    return
                }
                parent = view.superview
            }
        }

        private static func scrollView(in view: NSView, at place: CGRect) -> NSScrollView? {
            if let scroll = view as? NSScrollView, scroll.convert(scroll.bounds, to: nil).intersects(place) { return scroll }
            return view.subviews.lazy.compactMap { scrollView(in: $0, at: place) }.first
        }
    }
}
