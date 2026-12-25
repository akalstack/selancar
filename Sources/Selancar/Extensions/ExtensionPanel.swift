import AppKit
import SelancarCore
import SelancarEngine
import SwiftUI

/// An extension's own page in the panel, where the chat and the list of tasks are at other times. Like those it is one
/// surface, and only what is on it changes. The page belongs to the engine.
final class ExtensionPanelView: SurfaceView {
    private static let header = ShellLayout.chatHeader
    private let shell: ShellModel
    private let title: NSView
    private var content: NSView?

    init(shell: ShellModel) {
        self.shell = shell
        title = HostView.of(PanelTitle(shell: shell), shell.motion, shell.space.look)
        super.init(fill: Theme.surface, border: Theme.sheetEdge, radius: Theme.sheetRadius, clips: true, ground: .pageLayer)
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(say("Side panel"))
        addSubview(title)
        isHidden = true
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    override func accessibilityChildren() -> [Any]? {
        NSAccessibility.unignoredChildren(from: [title, content].compactMap { $0 })
    }

    /// - Parameter trades: The chat or the list was in this place before, or is there next.
    func arrange(_ layout: ShellLayout, trades: Bool, with spring: LayerSpring?, motion: MotionSettings) {
        let isOpen = layout.isExtensionOpen, slides = motion.effects != .reduced
        if isOpen {
            isHidden = false
            show(shell.extensions.panel?.view)
        }
        setAccessibilityHidden(!isOpen)
        let place = layout.extensionPanel(slidesOut: slides)
        if trades {
            move(to: place, with: nil)
            keepGround(with: nil)
            alphaValue = 1
            isHidden = !isOpen
            if isOpen, spring != nil { title.fadeIn(over: MotionToken.fade) }
        } else {
            move(to: place, with: spring)
            keepGround(with: spring)
            fade(to: slides || isOpen ? 1 : 0, over: spring == nil ? nil : MotionToken.fade)
        }
        title.frame = CGRect(x: 0, y: 0, width: place.width, height: Self.header)
        let page = CGRect(x: 0, y: Self.header, width: place.width, height: max(0, place.height - Self.header))
        if content?.frame != page { content?.frame = page }
    }

    /// Nothing moves any more. Its page stays where it is while something else is in front, so nothing in it is lost.
    func rest(isOpen: Bool) {
        guard !isOpen else { return }
        isHidden = true
        if shell.extensions.panel == nil { show(nil) }
    }

    private func show(_ view: NSView?) {
        guard view !== content || view?.superview !== self else { return }
        if content?.superview === self { content?.removeFromSuperview() }
        content = view
        if let view {
            view.autoresizingMask = []
            addSubview(view)
        }
    }
}

private struct PanelTitle: View {
    let shell: ShellModel

    var body: some View {
        HStack(spacing: 8) {
            PanelSwitcher(shell: shell)
            Text(shell.extensions.panel?.name ?? "").words(13, .semibold).foregroundStyle(Theme.ink).lineLimit(1)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            // With AI its button lies in this corner, and closes whatever is open.
            if shell.chats == nil {
                IconButton(symbol: "xmark", label: say("Close Side Panel"), iconSize: 14) { shell.closeExtension(from: .pointer) }
            } else {
                Color.clear.frame(width: ShellLayout.button + Corner.gap, height: 1)
            }
        }
        .padding(.leading, Corner.gap).padding(.trailing, Corner.edge - ShellLayout.buttonReach)
        .frame(maxHeight: .infinity)
    }
}
