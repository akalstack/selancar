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
    @ObservationIgnored var panelChanged: (PanelChange) -> Void = { _ in }
    enum PanelChange {
        /// The person or the extension asked for it.
        case opened
        /// The tab that comes into view has it.
        case cameWithTab
        case closed
    }
    /// The list below the button of all extensions.
    var isListOpen = false
    /// It was just installed, and goes into the button once.
    var arriving: String?
    /// Its popup waits until the list is gone: both hang on the same button.
    @ObservationIgnored private var waiting: String?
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

    /// A row of the list. The popup comes once the list has left.
    func pressInList(_ id: String) {
        waiting = id
        isListOpen = false
    }

    func listDidClose() {
        guard let id = waiting else { return }
        waiting = nil
        press(id)
    }

    func set(_ access: ExtensionAccess, of id: String) { if let window { engine?.setAccess(access, of: id, in: window) } }

    /// Those that can show a page of their own beside this one.
    var withPanel: [ExtensionButton] { buttons.filter { $0.hasPanel || $0.id == panel?.id } }
    func openPanel(_ id: String) { if let window { engine?.openSidePanel(id, in: window) } }
    /// Something else is in its place, and it keeps its page.
    func coverPanel(_ isCovered: Bool) { if let window { engine?.coverSidePanel(isCovered, in: window) } }

    private func closePopup() { popover?.close() }

    /// - Returns: Whether an extension took them.
    func pressKeys(_ event: NSEvent) -> Bool { window.map { engine?.pressKeys(event, in: $0) ?? false } ?? false }

    func closePanel() { if let window { engine?.closeSidePanel(in: window) } }

    /// How many buttons there would be with enough room.
    var places: Int { ExtensionRow.places(for: buttons, kept: all.kept.ids) }
    func row(places: Int) -> ExtensionRow<ExtensionButton> { ExtensionRow(buttons, kept: all.kept.ids, places: places) }
}

extension ExtensionsModel: ExtensionEngineDelegate {
    func extensionButtonsDidChange() {
        let count = places
        buttons = window.flatMap { engine?.extensionButtons(in: $0) } ?? []
        all.found(buttons.map(\.id))
        if buttons.isEmpty { isListOpen = false }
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

    func extensionDidOpenSidePanel(_ id: String, name: String, view: NSView, isByTab: Bool) {
        panel = Panel(id: id, name: name, view: view)
        panelChanged(isByTab ? .cameWithTab : .opened)
    }

    func extensionSidePanelDidClose() {
        panel = nil
        panelChanged(.closed)
    }
}

extension ExtensionsModel: NSPopoverDelegate {
    func popoverDidClose(_ notification: Notification) {
        popover = nil
        if let window { engine?.closeExtensionPopup(in: window) }
    }
}

/// The ones the person keeps outside, and at the end the button with all of them.
struct ExtensionButtons: View {
    let shell: ShellModel
    @State private var held: (id: String, offset: CGFloat)?
    @Environment(MotionSettings.self) private var motion

    private static var step: CGFloat { ShellLayout.button + ShellLayout.buttonReach * 2 }

    var body: some View {
        let _ = WorkCount.built("ExtensionButtons")
        let extensions = shell.extensions
        // Without any, no panel and no other width of the window is of interest.
        let places =
            extensions.buttons.isEmpty ? 0 : shell.layout(in: CGSize(width: shell.windowWidth, height: 0)).visibleExtensions
        let row = extensions.row(places: places)
        // Each button brings half of the gap.
        HStack(spacing: 0) {
            ForEach(row.shown) { button in
                kept(button, in: row.shown)
            }
            if !extensions.buttons.isEmpty { list(row.rest) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private func kept(_ button: ExtensionButton, in row: [ExtensionButton]) -> some View {
        let all = shell.space.extensions, place = row.firstIndex { $0.id == button.id } ?? 0
        return Button {
            shell.extensions.press(button.id)
        } label: {
            ExtensionIcon(button: button, size: ShellLayout.button).opacity(button.isEnabled ? 1 : 0.4)
                .padding(ShellLayout.buttonReach).contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .hoverLabel(button.tooltip)
        .offset(x: held?.id == button.id ? held?.offset ?? 0 : 0)
        .zIndex(held?.id == button.id ? 1 : 0)
        .highPriorityGesture(
            DragGesture(minimumDistance: 6).onChanged { held = (button.id, $0.translation.width) }.onEnded { drag in
                let steps = Int((drag.translation.width / Self.step).rounded())
                withAnimation(motion.move(.neighbors)) {
                    held = nil
                    if steps != 0 { all.move(button.id, by: steps) }
                }
            }
        )
        .contextMenu {
            Button(say("Move Left")) { all.move(button.id, by: -1) }.disabled(place == 0)
            Button(say("Move Right")) { all.move(button.id, by: 1) }.disabled(place == row.count - 1)
            Divider()
            Button(say("Remove from Toolbar")) { all.set(button.id, isKept: false) }
            Button(say("Extension Settings…")) { shell.openSettings(.extensions) }
        }
        .accessibilityLabel(button.name).accessibilityValue(button.badge)
    }

    private func list(_ rest: [ExtensionButton]) -> some View {
        @Bindable var extensions = shell.extensions
        let hasNews = rest.contains { !$0.badge.isEmpty }
        return IconButton(symbol: "puzzlepiece.extension", label: say("Extensions"), iconSize: 13) {
            extensions.isListOpen.toggle()
        }
        .overlay(alignment: .topTrailing) {
            Circle().fill(Theme.accent).frame(width: 6, height: 6).offset(x: -5, y: 5).opacity(hasNews ? 1 : 0)
                .allowsHitTesting(false).accessibilityHidden(true)
        }
        .overlay {
            if let id = extensions.arriving, let button = extensions.buttons.first(where: { $0.id == id }) {
                ArrivingIcon(button: button) { extensions.arriving = nil }
            }
        }
        .accessibilityValue(hasNews ? say("Something new") : "")
        .popover(isPresented: $extensions.isListOpen, arrowEdge: .bottom) {
            ExtensionList(shell: shell).onDisappear { extensions.listDidClose() }
        }
    }
}

/// It keeps its own colors, in every theme. One that brings no icon gets its first letter.
struct ExtensionIcon: View {
    let button: ExtensionButton
    let size: CGFloat

    var body: some View {
        Group {
            if let icon = button.icon {
                Image(nsImage: icon).resizable().interpolation(.high)
            } else {
                Text(button.name.siteLetter).font(.system(size: size * 0.42, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.ink)
                    .frame(width: size * 0.72, height: size * 0.72)
                    .background(Rounded(size * 0.2).fill(Theme.field))
                    .overlay(alignment: .topTrailing) {
                        if !button.badge.isEmpty { Circle().fill(Theme.accent).frame(width: 5, height: 5).offset(x: 2, y: -2) }
                    }
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// From below the button into it.
private struct ArrivingIcon: View {
    let button: ExtensionButton
    let done: () -> Void
    @State private var isThere = false
    @Environment(MotionSettings.self) private var motion

    var body: some View {
        ExtensionIcon(button: button, size: ShellLayout.button)
            .scaleEffect(isThere ? 0.5 : 1).offset(y: isThere || motion.effects == .reduced ? 0 : ShellLayout.button + Corner.gap)
            .opacity(isThere ? 0 : 1).allowsHitTesting(false)
            .onAppear {
                withAnimation(motion.move(.slide)?.delay(0.35)) {
                    isThere = true
                } completion: {
                    done()
                }
            }
    }
}
