import AppKit

/// A view with a movement that has no end. It plays only while somebody can see it: not when the view is hidden or in
/// another tab, and not when the window is covered, minimized or on another desktop.
class SeenView: NSView {
    /// Starts or stops the movement, whichever `isSeen` asks for. Called again whenever that may have changed.
    func play() {}

    final var isSeen: Bool {
        guard let window, !isHiddenOrHasHiddenAncestor else { return false }
        return window.occlusionState.contains(.visible)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        NotificationCenter.default.removeObserver(self, name: NSWindow.didChangeOcclusionStateNotification, object: nil)
        if let window {
            NotificationCenter.default.addObserver(
                self, selector: #selector(occlusionChanged), name: NSWindow.didChangeOcclusionStateNotification, object: window)
        }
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

    @objc private func occlusionChanged() { play() }
}
