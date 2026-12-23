import AppKit
import SelancarCore
import SelancarEngine
import SwiftUI

/// The extensions in the toolbar, and the popup of the one that is open.
@Observable
final class ExtensionsModel: NSObject {
    /// More would push the address away. The rest has no place yet.
    private static let limit = 6

    private(set) var buttons: [ExtensionButton] = []
    /// The toolbar makes room for them.
    @ObservationIgnored var didChange: () -> Void = {}
    /// The view and place of a button, to hang its popup on.
    @ObservationIgnored var anchor: (Int) -> (NSView, CGRect)? = { _ in nil }

    @ObservationIgnored let engine: (any ExtensionEngine)?
    @ObservationIgnored private(set) var popover: NSPopover?

    init(engine: (any ExtensionEngine)?) {
        self.engine = engine
        super.init()
    }

    @ObservationIgnored private weak var window: NSWindow?

    func attach(to window: NSWindow) {
        self.window = window
        engine?.setExtensionDelegate(self, in: window)
        extensionButtonsDidChange()
    }

    func press(_ id: String) {
        if popover != nil { return closePopup() }
        if let window { engine?.pressExtension(id, in: window) }
    }

    private func closePopup() { popover?.close() }
}

extension ExtensionsModel: ExtensionEngineDelegate {
    func extensionButtonsDidChange() {
        let count = buttons.count
        buttons = Array((window.flatMap { engine?.extensionButtons(in: $0) } ?? []).prefix(Self.limit))
        if buttons.count != count { didChange() }
    }

    func extensionDidOpenPopup(_ id: String, view: NSView, size: CGSize) {
        guard let index = buttons.firstIndex(where: { $0.id == id }), let (content, place) = anchor(index) else {
            if let window { engine?.closeExtensionPopup(in: window) }
            return
        }
        let popover = NSPopover()
        let controller = NSViewController()
        controller.view = NSView(frame: CGRect(origin: .zero, size: size))
        view.frame = controller.view.bounds
        view.autoresizingMask = [.width, .height]
        controller.view.addSubview(view)
        popover.contentViewController = controller
        popover.contentSize = size
        popover.behavior = .transient
        popover.delegate = self
        self.popover = popover
        popover.show(relativeTo: place, of: content, preferredEdge: .maxY)
        popover.contentViewController?.view.window?.makeKey()
    }

    func extensionPopupDidResize(to size: CGSize) { popover?.contentSize = size }
    func extensionPopupDidClose() { closePopup() }
}

extension ExtensionsModel: NSPopoverDelegate {
    func popoverDidClose(_ notification: Notification) {
        popover = nil
        if let window { engine?.closeExtensionPopup(in: window) }
    }
}

struct ExtensionButtons: View {
    let shell: ShellModel

    var body: some View {
        let limit = shell.layout(in: CGSize(width: shell.windowWidth, height: 0)).visibleExtensions
        // Each button brings half of the gap.
        HStack(spacing: 0) {
            ForEach(shell.extensions.buttons.prefix(limit)) { button in
                Button {
                    shell.extensions.press(button.id)
                } label: {
                    Group {
                        if let icon = button.icon {
                            // Drawn by the engine in the size of the button, with its badge.
                            Image(nsImage: icon).resizable().interpolation(.high)
                        } else {
                            Image(systemName: "puzzlepiece.extension")
                        }
                    }
                    .frame(width: ShellLayout.button, height: ShellLayout.button)
                    .opacity(button.isEnabled ? 1 : 0.4)
                    .padding(ShellLayout.buttonReach)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
                .help(button.tooltip)
                .accessibilityLabel(button.name)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}
