import AppKit
import SelancarCore
import SelancarEngine
import SwiftUI

/// The extensions in the toolbar, and the popup of the one that is open.
@Observable
final class ExtensionsModel: NSObject {
    private(set) var buttons: [ExtensionButton] = []
    /// The page of an extension beside the tab.
    struct Panel {
        let id: String
        let name: String
        let view: NSView
    }
    private(set) var panel: Panel?

    /// The toolbar makes room for them.
    @ObservationIgnored var didChange: () -> Void = {}
    /// The side panel opens, closes or shows another extension.
    @ObservationIgnored var panelChanged: () -> Void = {}
    @ObservationIgnored private let all: Extensions
    /// The view and place of a button, to hang its popup on.
    @ObservationIgnored var anchor: (String) -> (NSView, CGRect)? = { _ in nil }

    @ObservationIgnored let engine: (any ExtensionEngine)?
    @ObservationIgnored private(set) var popover: NSPopover?

    /// - Parameter engine: Of the window, which can be a private one. The rest is shared with its profile.
    init(engine: (any ExtensionEngine)?, all: Extensions) {
        self.engine = engine
        self.all = all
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

    /// - Returns: Whether an extension took them.
    func pressKeys(_ event: NSEvent) -> Bool { window.map { engine?.pressKeys(event, in: $0) ?? false } ?? false }

    func closePanel() { if let window { engine?.closeSidePanel(in: window) } }

    /// How many buttons there would be with enough room.
    var places: Int { ExtensionRow.places(for: buttons, hidden: all.choices.hidden) }
    func row(places: Int) -> ExtensionRow<ExtensionButton> {
        ExtensionRow(buttons, hidden: all.choices.hidden, places: places)
    }
}

extension ExtensionsModel: ExtensionEngineDelegate {
    func extensionButtonsDidChange() {
        let count = places
        buttons = window.flatMap { engine?.extensionButtons(in: $0) } ?? []
        if places != count { didChange() }
    }

    func extensionDidOpenPopup(_ id: String, view: NSView, size: CGSize) {
        guard let (content, place) = anchor(id) else {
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

    func extensionDidOpenSidePanel(_ id: String, name: String, view: NSView) {
        panel = Panel(id: id, name: name, view: view)
        panelChanged()
    }

    func extensionSidePanelDidClose() {
        panel = nil
        panelChanged()
    }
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
        let row = shell.extensions.row(
            places: shell.layout(in: CGSize(width: shell.windowWidth, height: 0)).visibleExtensions)
        // Each button brings half of the gap.
        HStack(spacing: 0) {
            ForEach(row.shown) { button in
                Button {
                    shell.extensions.press(button.id)
                } label: {
                    icon(button).opacity(button.isEnabled ? 1 : 0.4)
                }
                .buttonStyle(PressStyle())
                .hoverLabel(button.tooltip)
                .accessibilityLabel(button.name)
            }
            if !row.rest.isEmpty { more(row.rest) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private func more(_ rest: [ExtensionButton]) -> some View {
        Menu {
            ForEach(rest) { button in
                Button {
                    // The popup hangs on this button, which has to be free of its menu first.
                    DispatchQueue.main.async { shell.extensions.press(button.id) }
                } label: {
                    Label {
                        Text(button.name)
                    } icon: {
                        if let icon = button.icon { Image(nsImage: icon.scaled(to: 16)) }
                    }
                }
                .disabled(!button.isEnabled)
            }
            Divider()
            Button("Extension Settings…") { shell.openSettings(.extensions) }
        } label: {
            Image(systemName: "puzzlepiece.extension").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.quiet)
                .frame(width: ShellLayout.button, height: ShellLayout.button)
                .padding(ShellLayout.buttonReach)
                .contentShape(Rectangle())
        }
        .menuStyle(.button).buttonStyle(PressStyle()).menuIndicator(.hidden)
        .hoverLabel("More extensions").accessibilityLabel("More extensions")
    }

    private func icon(_ button: ExtensionButton) -> some View {
        Group {
            if let icon = button.icon {
                // Drawn by the engine in the size of the button, with its badge.
                Image(nsImage: icon).resizable().interpolation(.high)
            } else {
                Image(systemName: "puzzlepiece.extension")
            }
        }
        .frame(width: ShellLayout.button, height: ShellLayout.button)
        .padding(ShellLayout.buttonReach)
        .contentShape(Rectangle())
    }
}

extension NSImage {
    fileprivate func scaled(to side: CGFloat) -> NSImage {
        let copy = self.copy() as? NSImage ?? self
        copy.size = NSSize(width: side, height: side)
        return copy
    }
}
