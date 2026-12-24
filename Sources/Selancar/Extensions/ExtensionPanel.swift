import AppKit
import SelancarCore
import SelancarEngine
import SwiftUI

/// An extension's own page beside the tab. The page belongs to the engine.
final class ExtensionPanelView: SurfaceView {
    private static let header = ShellLayout.chatHeader
    private let shell: ShellModel
    private let title: NSView
    private var content: NSView?

    init(shell: ShellModel) {
        self.shell = shell
        title = HostView.of(PanelTitle(shell: shell), shell.motion, shell.space.look)
        super.init(fill: Theme.surface, border: Theme.hairline, radius: Theme.pageRadius, clips: true)
        setAccessibilityLabel("Side panel")
        addSubview(title)
        isHidden = true
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    /// - Parameter place: Where it rests. Closed, that is outside the window.
    func arrange(at place: CGRect, isOpen: Bool, with spring: LayerSpring?) {
        if isOpen {
            isHidden = false
            show(shell.extensions.panel?.view)
        }
        setAccessibilityHidden(!isOpen)
        move(to: place, with: spring)
        title.frame = CGRect(x: 0, y: 0, width: place.width, height: Self.header)
        let page = CGRect(x: 0, y: Self.header, width: place.width, height: max(0, place.height - Self.header))
        if content?.frame != page { content?.frame = page }
    }

    /// Nothing moves any more.
    func rest(isOpen: Bool) {
        guard !isOpen else { return }
        isHidden = true
        show(nil)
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
            if let panel = shell.extensions.panel {
                if let icon = shell.extensions.buttons.first(where: { $0.id == panel.id })?.icon {
                    Image(nsImage: icon).resizable().interpolation(.high).frame(width: 18, height: 18).accessibilityHidden(true)
                }
                Text(panel.name).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink).lineLimit(1)
            }
            Spacer(minLength: 0)
            IconButton(symbol: "xmark", label: "Close Side Panel", iconSize: 11) { shell.extensions.closePanel() }
        }
        .padding(.leading, 14).padding(.trailing, Corner.gap - ShellLayout.buttonReach)
        .frame(maxHeight: .infinity)
    }
}
